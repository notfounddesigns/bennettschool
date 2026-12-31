-- ============================================================================
-- Migration 8: lock profile credentials
-- ============================================================================
-- Applied to the live project on 2026-12-31, after the web portal that sends
-- session tokens was deployed (see migration 7). Clients older than that can
-- no longer set passwords or PINs, or edit, add and remove students.
--
--   1. The password and PIN functions refuse callers without a valid session.
--   2. The public key can no longer read password_hash or pin_hash.
--   3. The public key can no longer insert, update or delete profiles. Those
--      changes go through set-password, set-pin, change-pin and admin-profile,
--      which check who is asking.
--
-- Reading names, roles and has_pin stays open: sign-in screens, the kiosk and
-- the roster need it. The other tables are not changed by this migration.
--
-- To undo: set require_session back to 'false', GRANT ALL ON public.profiles
-- TO anon, authenticated, and re-create the three policies dropped below.
-- Safe to re-run.
-- ============================================================================

UPDATE public.settings SET value = 'true' WHERE key = 'require_session';

DROP POLICY IF EXISTS "Allow anon insert" ON public.profiles;
DROP POLICY IF EXISTS "anon can update hours" ON public.profiles;
DROP POLICY IF EXISTS "profiles: anon update pin" ON public.profiles;
DROP POLICY IF EXISTS "Users update own profile" ON public.profiles;

REVOKE ALL ON public.profiles FROM anon, authenticated;
GRANT SELECT (id, homebase_id, name, role_id, is_active, has_pin)
  ON public.profiles TO anon, authenticated;
