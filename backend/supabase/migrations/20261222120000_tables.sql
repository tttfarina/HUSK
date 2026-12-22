-- Migration 1/3 : tables strictement minimales + Row Level Security.
--
-- Principes (voir docs/decisions.md, "Stockage Postgres") :
--  * AUCUNE donnee de contenu : ni texte de conversation, ni titre, ni reponse de l'IA, ni IP, ni e-mail.
--    Seulement des identifiants opaques (uuid Supabase Auth), des dates, des compteurs et des couts.
--  * RLS ACTIVEE sur toutes les tables et AUCUNE politique : les roles `anon` et `authenticated` (donc toute
--    requete venant d'une app avec la cle publique) n'ont aucun acces, ni lecture ni ecriture. Seule la fonction
--    serveur, avec la cle de service (role `service_role`, qui contourne RLS), lit et ecrit, via les fonctions SQL
--    de la migration 2.
--  * Les privileges de table sont en plus REVOQUES pour anon/authenticated (defense en profondeur : Supabase
--    accorde par defaut ALL sur les nouvelles tables du schema public a ces roles).
--  * Les lignes disparaissent avec le compte (ON DELETE CASCADE vers auth.users) : suppression RGPD sans etape de plus.

-- ---------------------------------------------------------------------------------------------------------------
-- Consentements : une ligne par personne et par type, derniere decision seulement.
-- Preuve : date (serveur) et version de la politique presentee. `granted` = revoked_at IS NULL.
-- Octroi : granted_at = maintenant, revoked_at = NULL. Retrait : revoked_at = maintenant (granted_at conserve).
-- Pas d'historique complet : la derniere decision suffit pour decider d'un envoi ; a revoir si un journal d'audit
-- des consentements devient une exigence juridique.
create table public.consents (
  user_id        uuid        not null references auth.users (id) on delete cascade,
  kind           text        not null,
  policy_version text        not null,
  granted_at     timestamptz,
  revoked_at     timestamptz,
  primary key (user_id, kind),
  -- Liste fermee, identique a CONSENT_KEYS (src/http/consent.ts). Une nouvelle valeur = une migration.
  constraint consents_kind_check check (kind in ('server_sync', 'ai_text_processing', 'ai_profile_personalization')),
  -- Meme forme que la validation HTTP (1 a 32 caracteres) : la base refuse aussi ce que l'API refuserait.
  constraint consents_policy_version_check check (policy_version ~ '^[A-Za-z0-9._-]{1,32}$'),
  -- Une ligne existe seulement si une decision a ete prise.
  constraint consents_decision_check check (granted_at is not null or revoked_at is not null)
);
comment on table public.consents is 'Derniere decision de consentement par personne et par type (preuve : date serveur + version de politique). Aucun contenu.';

alter table public.consents enable row level security;
revoke all on table public.consents from public, anon, authenticated;
grant select, insert, update, delete on table public.consents to service_role;

-- ---------------------------------------------------------------------------------------------------------------
-- Consommation par personne et par jour (UTC). Le cout est en MICRO-USD (entier : 1 USD = 1 000 000), pas en
-- flottant, pour que les additions et comparaisons de plafonds soient exactes.
create table public.usage_days (
  user_id        uuid    not null references auth.users (id) on delete cascade,
  day            date    not null,
  calls          integer not null default 0,
  cost_micro_usd bigint  not null default 0,
  primary key (user_id, day),
  constraint usage_days_calls_check check (calls >= 0),
  constraint usage_days_cost_check check (cost_micro_usd >= 0)
);
comment on table public.usage_days is 'Appels IA et cout (micro-USD) par personne et par jour UTC. Aucun contenu. Purge apres 35 jours.';

alter table public.usage_days enable row level security;
revoke all on table public.usage_days from public, anon, authenticated;
grant select, insert, update, delete on table public.usage_days to service_role;

-- Compteur global journalier (plafond de depense de tout le service). Sa ligne sert aussi de verrou : toute
-- reservation la verrouille (FOR UPDATE) pour que la verification des plafonds et l'increment soient atomiques.
create table public.usage_global_days (
  day            date    primary key,
  calls          bigint  not null default 0,
  cost_micro_usd bigint  not null default 0,
  constraint usage_global_days_calls_check check (calls >= 0),
  constraint usage_global_days_cost_check check (cost_micro_usd >= 0)
);
comment on table public.usage_global_days is 'Compteur global journalier (UTC) des appels IA et du cout (micro-USD). Verrou de reservation. Purge apres 35 jours.';

alter table public.usage_global_days enable row level security;
revoke all on table public.usage_global_days from public, anon, authenticated;
grant select, insert, update, delete on table public.usage_global_days to service_role;

-- Pas de table `response_cache` : le cache de reponses contiendrait des textes generes a partir du message de la
-- personne (reponse, titres de taches), donc du contenu. Decision : il reste en memoire, par instance (voir
-- docs/decisions.md). Rien de ce type n'est persiste.
