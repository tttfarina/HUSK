-- Migration 2/3 : fonctions SQL appelees par la fonction serveur (RPC PostgREST, cle de service).
--
-- Toutes les entrees sont des PARAMETRES typés : aucune concatenation de SQL, aucun SQL dynamique (pas d'injection).
-- `set search_path = ''` + noms qualifies : une fonction ne peut pas etre detournee par un objet homonyme.
-- Fonctions SECURITY INVOKER (defaut) : elles s'executent avec les droits de l'appelant (service_role). Elles ne
-- donnent donc a personne d'autre un acces aux tables.
-- Chaque appel RPC est UNE transaction : les verrous de ligne durent jusqu'a la fin de la fonction.

-- ---------------------------------------------------------------------------------------------------------------
-- Consentements
-- Lecture : tableau JSON [{kind, granted, updated_at, policy_version}].
create function public.consents_get(p_user uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select coalesce(
    jsonb_agg(jsonb_build_object(
      'kind', c.kind,
      'granted', c.revoked_at is null,
      -- Date de la derniere decision (retrait si retire, sinon octroi).
      'updated_at', coalesce(c.revoked_at, c.granted_at),
      'policy_version', c.policy_version
    ) order by c.kind),
    '[]'::jsonb)
  from public.consents c
  where c.user_id = p_user;
$$;

-- Ecriture : une decision par type (p_kinds[i] -> p_granted[i]), date fournie par le serveur (jamais par le client).
-- Octroi : granted_at = p_now, revoked_at = NULL. Retrait : revoked_at = p_now, granted_at conserve.
-- Retourne l'etat complet (meme forme que consents_get). Les types doivent etre distincts (sinon erreur).
create function public.consents_set(p_user uuid, p_kinds text[], p_granted boolean[], p_policy text, p_now timestamptz)
returns jsonb
language plpgsql
set search_path = ''
as $$
begin
  if p_kinds is null or p_granted is null
     or coalesce(array_length(p_kinds, 1), 0) = 0
     or array_length(p_kinds, 1) <> coalesce(array_length(p_granted, 1), -1) then
    raise exception 'invalid_argument' using errcode = '22023';
  end if;

  insert into public.consents as c (user_id, kind, policy_version, granted_at, revoked_at)
  select p_user, t.kind, p_policy,
         case when t.granted then p_now end,
         case when not t.granted then p_now end
  from unnest(p_kinds, p_granted) as t(kind, granted)
  on conflict (user_id, kind) do update
    set policy_version = excluded.policy_version,
        granted_at = coalesce(excluded.granted_at, c.granted_at),
        revoked_at = excluded.revoked_at;

  return public.consents_get(p_user);
end;
$$;

-- ---------------------------------------------------------------------------------------------------------------
-- Quotas : reservation ATOMIQUE avant l'appel au modele, reglement au cout reel, remboursement.
--
-- Atomicite sans condition de course : la ligne du compteur global du jour est verrouillee (FOR UPDATE) AVANT de
-- lire les compteurs et de tester les plafonds, et le verrou est garde jusqu'a la fin de la transaction. Deux
-- reservations concurrentes sont donc serialisees : la seconde voit l'increment de la premiere. Ni depassement du
-- plafond par personne, ni depassement du plafond global, meme avec N requetes simultanees.
-- Cout : la serialisation est globale (une seule ligne verrouillee par jour) ; chaque transaction dure quelques
-- millisecondes, ce qui suffit largement a cette echelle. Au-dela, on partitionnerait le compteur global.
--
-- Ordre des refus (identique a la version en memoire) : user_calls, puis user_cost, puis global_cost.
-- Retour : {"ok": true, "calls": <appels du jour apres reservation>} ou {"ok": false, "reason": "..."}.
create function public.quota_reserve(
  p_user uuid,
  p_day date,
  p_cost bigint,            -- cout suppose de l'appel, en micro-USD
  p_max_calls integer,      -- appels par personne et par jour
  p_max_user_cost bigint,   -- cout par personne et par jour, micro-USD
  p_max_global_cost bigint  -- cout global par jour, micro-USD
)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_g_cost  bigint;
  v_u_calls integer;
  v_u_cost  bigint;
begin
  if p_user is null or p_day is null or p_cost is null or p_cost < 0
     or p_max_calls is null or p_max_calls < 0
     or p_max_user_cost is null or p_max_user_cost < 0
     or p_max_global_cost is null or p_max_global_cost < 0 then
    raise exception 'invalid_argument' using errcode = '22023';
  end if;

  -- 1. Verrou : cree la ligne du jour si besoin, puis la verrouille.
  insert into public.usage_global_days (day) values (p_day) on conflict (day) do nothing;
  select g.cost_micro_usd into v_g_cost from public.usage_global_days g where g.day = p_day for update;

  -- 2. Etat de la personne (aucune ligne = zero).
  select u.calls, u.cost_micro_usd into v_u_calls, v_u_cost
  from public.usage_days u where u.user_id = p_user and u.day = p_day;
  v_u_calls := coalesce(v_u_calls, 0);
  v_u_cost  := coalesce(v_u_cost, 0);

  -- 3. Plafonds (le verrou garantit que ces valeurs sont a jour).
  if v_u_calls >= p_max_calls then return jsonb_build_object('ok', false, 'reason', 'user_calls'); end if;
  if v_u_cost + p_cost > p_max_user_cost then return jsonb_build_object('ok', false, 'reason', 'user_cost'); end if;
  if v_g_cost + p_cost > p_max_global_cost then return jsonb_build_object('ok', false, 'reason', 'global_cost'); end if;

  -- 4. Increments (meme transaction : tout ou rien).
  insert into public.usage_days as u (user_id, day, calls, cost_micro_usd)
  values (p_user, p_day, 1, p_cost)
  on conflict (user_id, day) do update
    set calls = u.calls + 1, cost_micro_usd = u.cost_micro_usd + p_cost;
  update public.usage_global_days set calls = calls + 1, cost_micro_usd = cost_micro_usd + p_cost where day = p_day;

  return jsonb_build_object('ok', true, 'calls', v_u_calls + 1);
end;
$$;

-- Reglement : remplace le cout suppose (p_reserved) par le cout reel (p_actual). Le delta peut etre negatif ;
-- les compteurs ne descendent jamais sous zero. Ordre des verrous identique a quota_reserve (global puis personne) :
-- pas d'interblocage. Appel sans effet si la ligne n'existe pas (purgee).
create function public.quota_settle(p_user uuid, p_day date, p_reserved bigint, p_actual bigint)
returns void
language plpgsql
set search_path = ''
as $$
begin
  if p_user is null or p_day is null or p_reserved is null or p_reserved < 0 or p_actual is null or p_actual < 0 then
    raise exception 'invalid_argument' using errcode = '22023';
  end if;
  update public.usage_global_days
    set cost_micro_usd = greatest(0, cost_micro_usd + p_actual - p_reserved) where day = p_day;
  update public.usage_days
    set cost_micro_usd = greatest(0, cost_micro_usd + p_actual - p_reserved) where user_id = p_user and day = p_day;
end;
$$;

-- Remboursement : l'appel n'a finalement pas eu lieu (file pleine, disjoncteur ouvert...). Rend un appel et le cout.
create function public.quota_refund(p_user uuid, p_day date, p_reserved bigint)
returns void
language plpgsql
set search_path = ''
as $$
begin
  if p_user is null or p_day is null or p_reserved is null or p_reserved < 0 then
    raise exception 'invalid_argument' using errcode = '22023';
  end if;
  update public.usage_global_days
    set calls = greatest(0, calls - 1), cost_micro_usd = greatest(0, cost_micro_usd - p_reserved) where day = p_day;
  update public.usage_days
    set calls = greatest(0, calls - 1), cost_micro_usd = greatest(0, cost_micro_usd - p_reserved)
    where user_id = p_user and day = p_day;
end;
$$;

-- Lecture (informatif, sans verrou) : appels du jour pour une personne ; cout global du jour (micro-USD).
create function public.quota_calls_used(p_user uuid, p_day date)
returns integer
language sql
stable
set search_path = ''
as $$
  select coalesce((select u.calls from public.usage_days u where u.user_id = p_user and u.day = p_day), 0);
$$;

create function public.quota_global_cost(p_day date)
returns bigint
language sql
stable
set search_path = ''
as $$
  select coalesce((select g.cost_micro_usd from public.usage_global_days g where g.day = p_day), 0);
$$;

-- ---------------------------------------------------------------------------------------------------------------
-- Droits : par defaut Postgres donne EXECUTE a PUBLIC, et Supabase l'ouvre a anon/authenticated. On retire tout
-- puis on n'accorde qu'a service_role : une app (cle publique) ne peut appeler AUCUNE de ces fonctions.
revoke all on function public.consents_get(uuid) from public, anon, authenticated;
revoke all on function public.consents_set(uuid, text[], boolean[], text, timestamptz) from public, anon, authenticated;
revoke all on function public.quota_reserve(uuid, date, bigint, integer, bigint, bigint) from public, anon, authenticated;
revoke all on function public.quota_settle(uuid, date, bigint, bigint) from public, anon, authenticated;
revoke all on function public.quota_refund(uuid, date, bigint) from public, anon, authenticated;
revoke all on function public.quota_calls_used(uuid, date) from public, anon, authenticated;
revoke all on function public.quota_global_cost(date) from public, anon, authenticated;

grant execute on function public.consents_get(uuid) to service_role;
grant execute on function public.consents_set(uuid, text[], boolean[], text, timestamptz) to service_role;
grant execute on function public.quota_reserve(uuid, date, bigint, integer, bigint, bigint) to service_role;
grant execute on function public.quota_settle(uuid, date, bigint, bigint) to service_role;
grant execute on function public.quota_refund(uuid, date, bigint) to service_role;
grant execute on function public.quota_calls_used(uuid, date) to service_role;
grant execute on function public.quota_global_cost(date) to service_role;
