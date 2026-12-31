-- ============================================================================
-- Migration 9: record retention for students who have left
-- ============================================================================
-- Nothing removed a student's records after they left. This adds the parts
-- that do, short of the schedule (migration 10):
--
--   profiles.deactivated_at  when the student was removed from the roster. A
--                            trigger keeps it: set when is_active turns false,
--                            cleared when it turns true again. Students who
--                            were already inactive get today's date, so their
--                            clock starts now.
--   settings.retention_days  how many days after deactivated_at the records
--                            are kept. TO CHANGE IT:
--                              UPDATE public.settings SET value = '365'
--                              WHERE key = 'retention_days';
--                            Anything that is not a whole number of 30 or more
--                            turns removal off, so a typo cannot wipe everyone
--                            who is inactive. The privacy policy page
--                            (public/privacy.html) states the period too.
--   students_due_for_removal()   who is past the period right now.
--   remove_student_records(id)   deletes one such student's hours, timeclock
--                            entries, grades, needs-attention items and
--                            account, and notes it in the activity log. It
--                            refuses anyone who is not due.
--
-- Punch photos are files, not rows; the purge-departed-students function
-- deletes those and then calls remove_student_records.
--
-- Nothing is deleted by applying this migration. Safe to re-run.
-- Applied to the live project on 2026-12-31.
-- ============================================================================

ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS deactivated_at timestamptz;

UPDATE public.profiles
SET deactivated_at = now()
WHERE is_active IS NOT TRUE AND deactivated_at IS NULL;

CREATE OR REPLACE FUNCTION public.stamp_profile_deactivation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.is_active IS TRUE THEN
    NEW.deactivated_at := NULL;
  ELSIF TG_OP = 'INSERT' OR OLD.is_active IS TRUE THEN
    NEW.deactivated_at := COALESCE(NEW.deactivated_at, now());
  END IF;
  -- Already inactive: the date is left alone, so it can be corrected by hand.
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_profiles_deactivation ON public.profiles;
CREATE TRIGGER trg_profiles_deactivation
  BEFORE INSERT OR UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.stamp_profile_deactivation();

INSERT INTO public.settings (key, value)
VALUES ('retention_days', '90')
ON CONFLICT (key) DO NOTHING;

-- Only the schedule knows this key; the purge function refuses callers
-- without it. It is generated here and never leaves the database.
INSERT INTO public.settings (key, value)
VALUES ('purge_key', encode(extensions.gen_random_bytes(32), 'hex'))
ON CONFLICT (key) DO NOTHING;

-- The retention period in days, or NULL when removal is off.
CREATE OR REPLACE FUNCTION public.retention_days()
RETURNS integer
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT CASE WHEN value ~ '^\d{1,5}$' AND value::integer >= 30 THEN value::integer END
  FROM public.settings
  WHERE key = 'retention_days';
$$;

CREATE OR REPLACE FUNCTION public.students_due_for_removal()
RETURNS TABLE (homebase_id numeric, name text, deactivated_at timestamptz)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT p.homebase_id, p.name, p.deactivated_at
  FROM public.profiles p
  WHERE p.is_active IS NOT TRUE
    AND p.deactivated_at IS NOT NULL
    AND public.retention_days() IS NOT NULL
    AND p.deactivated_at < now() - make_interval(days => public.retention_days())
  ORDER BY p.deactivated_at;
$$;

CREATE OR REPLACE FUNCTION public.remove_student_records(p_homebase_id numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_name text;
  v_left timestamptz;
  v_counts jsonb := '{}'::jsonb;
  v_n integer;
BEGIN
  SELECT d.name, d.deactivated_at INTO v_name, v_left
  FROM public.students_due_for_removal() d
  WHERE d.homebase_id = p_homebase_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Student % is not due for removal', p_homebase_id;
  END IF;

  DELETE FROM public.grades WHERE homebase_id = p_homebase_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('grades', v_n);

  DELETE FROM public.de_hours WHERE homebase_id = p_homebase_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('de_hours', v_n);

  -- timeclock_breaks rows go with their entry.
  DELETE FROM public.timeclock_entries WHERE homebase_id = p_homebase_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('timeclock_entries', v_n);

  DELETE FROM public.hours WHERE homebase_id = p_homebase_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('hours', v_n);

  DELETE FROM public.hours_new WHERE homebase_id = p_homebase_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('hours_new', v_n);

  DELETE FROM public.hours_bkup WHERE homebase_id = p_homebase_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('hours_bkup', v_n);

  DELETE FROM public.legacy_hours WHERE homebase_id = p_homebase_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('legacy_hours', v_n);

  DELETE FROM public.needs_attention_items WHERE homebase_id = p_homebase_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('needs_attention_items', v_n);

  DELETE FROM public."NewStudents" WHERE homebase_id = p_homebase_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('new_students', v_n);

  -- The account itself; its sign-in sessions go with it.
  DELETE FROM public.profiles WHERE homebase_id = p_homebase_id;

  INSERT INTO public.audit_log (actor_name, action, target_id, target_name, description, metadata)
  VALUES (
    'Record retention', 'student_purged', p_homebase_id::text, v_name,
    format('Removed the records of %s, who left on %s', v_name, to_char(v_left, 'YYYY-MM-DD')),
    jsonb_build_object('rows_deleted', v_counts, 'retention_days', public.retention_days())
  );

  RETURN v_counts;
END;
$$;

-- These run with the owner's rights, so only the edge functions may call them.
REVOKE ALL ON FUNCTION public.retention_days() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.students_due_for_removal() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.remove_student_records(numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.retention_days() TO service_role;
GRANT EXECUTE ON FUNCTION public.students_due_for_removal() TO service_role;
GRANT EXECUTE ON FUNCTION public.remove_student_records(numeric) TO service_role;

-- The activity log gains one action. Keep this list the same as AuditAction
-- in src/lib/api.ts. student_purged is written only by the database.
ALTER TABLE public.audit_log
  DROP CONSTRAINT IF EXISTS audit_log_action_check,
  ADD CONSTRAINT audit_log_action_check CHECK (action = ANY (ARRAY[
    'login', 'logout',
    'grade_update', 'grade_remove',
    'de_hours_edit', 'de_hours_remove',
    'timeclock_add', 'timeclock_edit', 'timeclock_reviewed',
    'role_change',
    'pin_reset', 'password_reset', 'password_clear',
    'student_removed', 'student_reactivated', 'student_purged',
    'needs_attention_resolved', 'needs_attention_resolve_all',
    'view_as_student'
  ]));
