-- Migration 3/3 : purge des anciennes lignes de consommation.
--
-- Retention : 35 jours (un mois complet pour regarder les couts, plus une marge). Les compteurs ne servent a decider
-- que pour le jour courant (UTC) ; au-dela, ils n'ont qu'un interet statistique et ne contiennent aucun contenu.
-- Les CONSENTEMENTS ne sont jamais purges par cette fonction : ils sont la preuve du choix de la personne, et
-- disparaissent avec le compte (ON DELETE CASCADE).
--
-- Cette fonction doit etre appelee regulierement (voir supabase/optional/purge-cron.sql pour pg_cron, ou la
-- planification de votre choix). Elle est idempotente : relancee, elle ne supprime rien de plus.
-- Retour : nombre total de lignes supprimees.
create function public.purge_usage(p_retention_days integer default 35)
returns integer
language plpgsql
set search_path = ''
as $$
declare
  v_cutoff date;
  v_users integer;
  v_global integer;
begin
  -- Garde-fou : on ne purge jamais moins de 2 jours (le jour courant et la veille restent toujours intacts).
  if p_retention_days is null or p_retention_days < 2 then
    raise exception 'invalid_argument' using errcode = '22023';
  end if;
  v_cutoff := (now() at time zone 'utc')::date - p_retention_days;
  delete from public.usage_days where day < v_cutoff;
  get diagnostics v_users = row_count;
  delete from public.usage_global_days where day < v_cutoff;
  get diagnostics v_global = row_count;
  return v_users + v_global;
end;
$$;

revoke all on function public.purge_usage(integer) from public, anon, authenticated;
grant execute on function public.purge_usage(integer) to service_role;
