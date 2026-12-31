-- ============================================================================
-- Migration 11: keep Test-role accounts out of everything but their own view
-- ============================================================================
-- An account with the Test role (roles.role_id = 99, e.g. the App Review
-- account) signs in and punches like a student, but must not appear in the
-- roster, the monthly export or any staff total.
--
--   student_totals_view   new: what profiles_view used to be. A signed-in
--                         student's own dashboard reads its totals here, so a
--                         Test account still sees its own hours.
--   profiles_view         now student_totals_view without Test accounts. The
--                         roster and every staff list read this.
--   timeclock_status      no Test accounts (clock status, staff overview).
--   monthly_hours_view    no Test accounts (the monthly export).
--   detect_needs_attention()      skips Test accounts.
--   auto_close_open_timeclock()   still closes a Test account's open punch,
--                         but does not flag it for Needs Review.
--
-- The three existing views and two functions are rewritten from their current
-- definitions, so nothing else about them changes. Each step checks that the
-- text it expects is there and stops if it is not. Safe to re-run.
-- Applied to the live project on 2026-12-31.
-- ============================================================================

DO $$
DECLARE
  def text;
  changed text;
BEGIN
  -- 1. student_totals_view takes over the current definition of profiles_view.
  IF to_regclass('public.student_totals_view') IS NULL THEN
    EXECUTE 'CREATE VIEW public.student_totals_view AS ' || pg_get_viewdef('public.profiles_view'::regclass, true);
  END IF;
  GRANT SELECT ON public.student_totals_view TO anon, authenticated, service_role;

  CREATE OR REPLACE VIEW public.profiles_view AS
    SELECT * FROM public.student_totals_view WHERE role_id IS DISTINCT FROM 99;

  -- 2. timeclock_status and monthly_hours_view already leave staff out with
  --    "role_id <> 3"; leave Test accounts out the same way.
  FOR def IN SELECT unnest(ARRAY['timeclock_status', 'monthly_hours_view']) LOOP
    changed := pg_get_viewdef(('public.' || def)::regclass, false);
    IF position('(p.role_id <> 99)' IN changed) = 0 THEN
      IF (length(changed) - length(replace(changed, '(p.role_id <> 3)', ''))) / length('(p.role_id <> 3)') <> 1 THEN
        RAISE EXCEPTION 'Unexpected definition of %', def;
      END IF;
      EXECUTE format('CREATE OR REPLACE VIEW public.%I AS %s', def,
        replace(changed, '(p.role_id <> 3)', '(p.role_id <> 3) AND (p.role_id <> 99)'));
    END IF;
  END LOOP;

  -- 3. The nightly attendance check: its three punch checks apply to anyone
  --    with a punch that day, so name the Test role there. (The "did not
  --    clock in" check already looks at students only.)
  def := pg_get_functiondef('public.detect_needs_attention()'::regprocedure);
  IF position('IS DISTINCT FROM 99' IN def) = 0 THEN
    changed := replace(def, 'WHERE p.is_active AND e.date = target_date',
                            'WHERE p.is_active AND p.role_id IS DISTINCT FROM 99 AND e.date = target_date');
    IF (length(changed) - length(def)) <> 3 * length(' AND p.role_id IS DISTINCT FROM 99') THEN
      RAISE EXCEPTION 'Unexpected definition of detect_needs_attention';
    END IF;
    EXECUTE changed;
  END IF;

  -- 4. The nightly auto clock-out: flag the entry for review unless it
  --    belongs to a Test account.
  def := pg_get_functiondef('public.auto_close_open_timeclock()'::regprocedure);
  IF position('tp.role_id = 99' IN def) = 0 THEN
    changed := replace(def, 'auto_closed = true',
      'auto_closed = NOT EXISTS (SELECT 1 FROM profiles tp WHERE tp.homebase_id = e.homebase_id AND tp.role_id = 99)');
    IF (length(changed) - length(def)) <> 2 * (length('NOT EXISTS (SELECT 1 FROM profiles tp WHERE tp.homebase_id = e.homebase_id AND tp.role_id = 99)') - length('true')) THEN
      RAISE EXCEPTION 'Unexpected definition of auto_close_open_timeclock';
    END IF;
    EXECUTE changed;
  END IF;
END $$;
