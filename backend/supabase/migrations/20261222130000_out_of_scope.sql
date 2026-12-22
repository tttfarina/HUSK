-- Migration 4 : compteur de demandes HORS PERIMETRE par personne et par jour (docs/specs/assistant-perimetre.md).
--
-- Au-dela de N demandes hors perimetre par jour (defaut 5, configurable cote serveur), l'assistant en ligne est mis en
-- pause jusqu'au lendemain pour cette installation. Le seuil N n'est PAS en base : la base ne fait que compter.
--
-- Cette migration est ADDITIVE : elle ne modifie aucune migration deja appliquee (ni leurs tables, ni leurs fonctions).
-- Aucune donnee de contenu : un simple compteur entier, comme `calls`. Meme purge (35 jours) et meme cascade a la
-- suppression du compte que `usage_days`. RLS et privileges inchanges (la table est deja protegee) ; les nouvelles
-- fonctions sont reservees a `service_role`, comme les autres.

alter table public.usage_days add column out_of_scope_calls integer not null default 0;
alter table public.usage_days add constraint usage_days_out_of_scope_check check (out_of_scope_calls >= 0);
comment on column public.usage_days.out_of_scope_calls is 'Demandes hors perimetre du jour (compteur seulement, aucun contenu).';

-- Lecture (informatif, sans verrou) : demandes hors perimetre du jour pour une personne.
create function public.quota_oos_count(p_user uuid, p_day date)
returns integer
language sql
stable
set search_path = ''
as $$
  select coalesce((select u.out_of_scope_calls from public.usage_days u where u.user_id = p_user and u.day = p_day), 0);
$$;

-- Ecriture : +1, atomique (un upsert verrouille la ligne de la personne et du jour). Cree la ligne si besoin (sans
-- appel ni cout : seuls la reservation et le reglement touchent a ces compteurs). Retourne le total du jour.
create function public.quota_oos_record(p_user uuid, p_day date)
returns integer
language plpgsql
set search_path = ''
as $$
declare
  v_total integer;
begin
  if p_user is null or p_day is null then
    raise exception 'invalid_argument' using errcode = '22023';
  end if;
  insert into public.usage_days as u (user_id, day, calls, cost_micro_usd, out_of_scope_calls)
  values (p_user, p_day, 0, 0, 1)
  on conflict (user_id, day) do update set out_of_scope_calls = u.out_of_scope_calls + 1
  returning u.out_of_scope_calls into v_total;
  return v_total;
end;
$$;

revoke all on function public.quota_oos_count(uuid, date) from public, anon, authenticated;
revoke all on function public.quota_oos_record(uuid, date) from public, anon, authenticated;
grant execute on function public.quota_oos_count(uuid, date) to service_role;
grant execute on function public.quota_oos_record(uuid, date) to service_role;
