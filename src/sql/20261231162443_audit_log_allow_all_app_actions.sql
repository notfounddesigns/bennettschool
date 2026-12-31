-- ============================================================================
-- Migration 6: audit_log accepts every action the apps write
-- ============================================================================
-- The web portal and the iOS app write four audit actions the check
-- constraint did not allow, so those rows were rejected while the action
-- itself went through: grade_remove, de_hours_edit, de_hours_remove and
-- timeclock_reviewed. The list now matches AuditAction in src/lib/api.ts.
-- When a new action is added there, add it here too.
--
-- Applied to the live project on 2026-12-31. Safe to re-run.
-- ============================================================================

ALTER TABLE public.audit_log
  DROP CONSTRAINT IF EXISTS audit_log_action_check,
  ADD CONSTRAINT audit_log_action_check CHECK (action = ANY (ARRAY[
    'login', 'logout',
    'grade_update', 'grade_remove',
    'de_hours_edit', 'de_hours_remove',
    'timeclock_add', 'timeclock_edit', 'timeclock_reviewed',
    'role_change',
    'pin_reset', 'password_reset', 'password_clear',
    'student_removed', 'student_reactivated',
    'needs_attention_resolved', 'needs_attention_resolve_all',
    'view_as_student'
  ]));
