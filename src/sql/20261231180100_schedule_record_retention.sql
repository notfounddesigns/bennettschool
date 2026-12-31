-- ============================================================================
-- Migration 10: run record retention every night
-- ============================================================================
-- NOT APPLIED YET. Until it is, nothing is ever removed, whatever
-- retention_days says. Once applied, every night at 07:20 UTC the
-- purge-departed-students function deletes the punch photos, hours, timeclock
-- entries, grades and account of each student who was removed from the roster
-- more than retention_days ago. This cannot be undone.
--
-- To stop it again:  SELECT cron.unschedule('purge-departed-students');
-- Safe to re-run: cron.schedule replaces a job of the same name.
-- ============================================================================

SELECT cron.schedule(
  'purge-departed-students',
  '20 7 * * *',
  $$
  SELECT net.http_post(
    url := 'https://wivquwyesxwcysjgtuji.supabase.co/functions/v1/purge-departed-students',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-purge-key', (SELECT value FROM public.settings WHERE key = 'purge_key')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 120000
  );
  $$
);
