-- ============================================================================
-- Migration 12: punch photo indicator and face check
-- ============================================================================
-- 1. timeclock_status gains has_photo, so the portal and the app can leave out
--    the "view photos" button on a shift that has no photo. The column is
--    added at the end; clients that do not ask for it are unaffected.
--
-- 2. Every punch that saves a photo sends its path to the check-punch-photo
--    function, which looks for a face. No face: a Needs Attention item of the
--    new type no_face_in_photo. A face: nothing.
--
--    The request is queued by pg_net and sent after the punch has been saved,
--    so a slow or failing check can never hold up or undo a punch.
--
--    APPLIED 2026-12-31 WITH THE CHECK SWITCHED OFF. A sample of existing
--    kiosk photos showed that about three in four have no whole face in them
--    (the tablet looks up at the ceiling, a chin or a hand), so switching it
--    on now would flag most punches. See "Punch photo face check" in
--    README.md before turning it on.
--
-- Settings (public.settings):
--   photo_face_check      'on' or 'off' (starts 'off'). To turn it on:
--                           UPDATE public.settings SET value = 'on' WHERE key = 'photo_face_check';
--   photo_face_min_score  how sure the detector must be that there is a face
--                         (starts at 8). Lower it if good photos are flagged,
--                         raise it if photos with no face get through.
--   photo_check_key       shared secret between the database and the function.
--
-- Safe to re-run.
-- ============================================================================

-- ── 1. has_photo ────────────────────────────────────────────────────────────

CREATE OR REPLACE VIEW public.timeclock_status AS
 SELECT p.name,
    e.homebase_id,
    e.date,
    e.clock_in,
    e.clock_out,
    e.clock_out IS NULL AS is_clocked_in,
    COALESCE(br.on_break, false) AS on_break,
    br.break_start,
    br.break_end,
    round((EXTRACT(epoch FROM COALESCE(e.clock_out, now()) - e.clock_in) - COALESCE(br.break_seconds, 0::numeric)) / 3600.0, 2) AS worked_hours,
    br.break_count,
    (NULLIF(e.clock_in_photo_path, '') IS NOT NULL
      OR NULLIF(e.clock_out_photo_path, '') IS NOT NULL
      OR COALESCE(br.has_photo, false)) AS has_photo
   FROM timeclock_entries e
     JOIN profiles p ON p.homebase_id = e.homebase_id::numeric
     LEFT JOIN LATERAL ( SELECT bool_or(b.break_end IS NULL) AS on_break,
            sum(EXTRACT(epoch FROM COALESCE(b.break_end, now()) - b.break_start)) AS break_seconds,
            count(*) AS break_count,
            max(b.break_start) AS break_start,
            (array_agg(b.break_end ORDER BY b.break_start DESC))[1] AS break_end,
            bool_or(NULLIF(b.break_start_photo_path, '') IS NOT NULL
                 OR NULLIF(b.break_end_photo_path, '') IS NOT NULL) AS has_photo
           FROM timeclock_breaks b
          WHERE b.entry_id = e.id) br ON true
  WHERE p.is_active AND p.role_id <> 3 AND p.role_id <> 99 AND p.name <> 'Test Student'::text
  ORDER BY p.name, e.date DESC;

-- ── 2. Face check ───────────────────────────────────────────────────────────

ALTER TABLE public.needs_attention_items
  DROP CONSTRAINT IF EXISTS needs_attention_items_type_check;
ALTER TABLE public.needs_attention_items
  ADD CONSTRAINT needs_attention_items_type_check CHECK (type = ANY (ARRAY[
    'no_clock_in', 'no_clock_out', 'no_break_end',
    'no_timepunch_image', 'timepunch_image_mismatch', 'no_face_in_photo'
  ]));

INSERT INTO public.settings (key, value) VALUES
  ('photo_face_check', 'off'),
  ('photo_face_min_score', '8'),
  ('photo_check_key', encode(extensions.gen_random_bytes(32), 'hex'))
ON CONFLICT (key) DO NOTHING;

-- Holds the face model the function reads. Private: no policies, so only the
-- service role can read it.
INSERT INTO storage.buckets (id, name, public)
VALUES ('models', 'models', false)
ON CONFLICT (id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.queue_punch_photo_check()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_key      text;
  v_homebase bigint;
  v_date     date;
  v_checks   jsonb := '[]'::jsonb;
  v_check    jsonb;
BEGIN
  IF COALESCE((SELECT value FROM settings WHERE key = 'photo_face_check'), 'off') <> 'on' THEN
    RETURN NULL;
  END IF;
  SELECT value INTO v_key FROM settings WHERE key = 'photo_check_key';
  IF v_key IS NULL THEN
    RETURN NULL;
  END IF;

  IF TG_TABLE_NAME = 'timeclock_entries' THEN
    v_homebase := NEW.homebase_id;
    v_date := NEW.date;
    IF NULLIF(NEW.clock_in_photo_path, '') IS NOT NULL
       AND (TG_OP = 'INSERT' OR NEW.clock_in_photo_path IS DISTINCT FROM OLD.clock_in_photo_path) THEN
      v_checks := v_checks || jsonb_build_object('path', NEW.clock_in_photo_path, 'punch', 'Clock In', 'at', NEW.clock_in);
    END IF;
    IF NULLIF(NEW.clock_out_photo_path, '') IS NOT NULL
       AND (TG_OP = 'INSERT' OR NEW.clock_out_photo_path IS DISTINCT FROM OLD.clock_out_photo_path) THEN
      v_checks := v_checks || jsonb_build_object('path', NEW.clock_out_photo_path, 'punch', 'Clock Out', 'at', NEW.clock_out);
    END IF;
  ELSE
    SELECT e.homebase_id, e.date INTO v_homebase, v_date FROM timeclock_entries e WHERE e.id = NEW.entry_id;
    IF NULLIF(NEW.break_start_photo_path, '') IS NOT NULL
       AND (TG_OP = 'INSERT' OR NEW.break_start_photo_path IS DISTINCT FROM OLD.break_start_photo_path) THEN
      v_checks := v_checks || jsonb_build_object('path', NEW.break_start_photo_path, 'punch', 'Break Start', 'at', NEW.break_start);
    END IF;
    IF NULLIF(NEW.break_end_photo_path, '') IS NOT NULL
       AND (TG_OP = 'INSERT' OR NEW.break_end_photo_path IS DISTINCT FROM OLD.break_end_photo_path) THEN
      v_checks := v_checks || jsonb_build_object('path', NEW.break_end_photo_path, 'punch', 'Break End', 'at', NEW.break_end);
    END IF;
  END IF;

  IF v_homebase IS NULL OR v_date IS NULL THEN
    RETURN NULL;
  END IF;

  FOR v_check IN SELECT * FROM jsonb_array_elements(v_checks) LOOP
    PERFORM net.http_post(
      url := 'https://wivquwyesxwcysjgtuji.supabase.co/functions/v1/check-punch-photo',
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-check-key', v_key),
      body := v_check || jsonb_build_object('homebase_id', v_homebase, 'date', v_date),
      timeout_milliseconds := 30000
    );
  END LOOP;
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  -- The check is a convenience. It must never stop a punch from saving.
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.queue_punch_photo_check() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_timeclock_entries_photo_check ON public.timeclock_entries;
CREATE TRIGGER trg_timeclock_entries_photo_check
  AFTER INSERT OR UPDATE OF clock_in_photo_path, clock_out_photo_path ON public.timeclock_entries
  FOR EACH ROW EXECUTE FUNCTION public.queue_punch_photo_check();

DROP TRIGGER IF EXISTS trg_timeclock_breaks_photo_check ON public.timeclock_breaks;
CREATE TRIGGER trg_timeclock_breaks_photo_check
  AFTER INSERT OR UPDATE OF break_start_photo_path, break_end_photo_path ON public.timeclock_breaks
  FOR EACH ROW EXECUTE FUNCTION public.queue_punch_photo_check();
