-- OPTIONNEL : planifier la purge avec pg_cron (a executer a la main dans l'editeur SQL Supabase, une seule fois).
-- Ce fichier n'est PAS une migration (il depend d'une extension a activer dans le tableau de bord).
--
-- 1. Tableau de bord Supabase > Database > Extensions : activer `pg_cron`.
-- 2. Executer :
select cron.schedule(
  'purge-usage',            -- nom de la tache
  '17 3 * * *',             -- tous les jours a 03:17 UTC
  $$select public.purge_usage(35)$$
);
-- Verifier : select * from cron.job;   Supprimer : select cron.unschedule('purge-usage');
