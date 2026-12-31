-- ============================================================================
-- Migration 7: sign-in sessions
-- ============================================================================
-- Until now the server took the client's word for who was signed in: any
-- caller holding the public key could set anyone's password or PIN. This adds
-- what the edge functions need to check the caller themselves.
--
--   app_sessions    one row per sign-in. auth-login creates it and gives the
--                   client a random token; only the token's SHA-256 is stored.
--                   Readable and writable by the service role alone.
--   has_pin         lets clients ask "does this student have a PIN?" without
--                   reading pin_hash, so pin_hash can be made private.
--   require_session 'false' keeps serving callers that send no token, so
--                   clients released before sessions keep working. Migration 8
--                   turns it on.
--
-- Everything here is additive: no existing client or function is affected.
-- Safe to re-run.
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.app_sessions (
  token_hash  text PRIMARY KEY,
  homebase_id numeric NOT NULL
    REFERENCES public.profiles (homebase_id) ON UPDATE CASCADE ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  expires_at  timestamptz NOT NULL
);

CREATE INDEX IF NOT EXISTS app_sessions_homebase_id_idx
  ON public.app_sessions (homebase_id);

-- No policies on purpose: with RLS on and the grants gone, only the service
-- role (the edge functions) can touch this table.
ALTER TABLE public.app_sessions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.app_sessions FROM anon, authenticated;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS has_pin boolean
  GENERATED ALWAYS AS (pin_hash IS NOT NULL) STORED;

INSERT INTO public.settings (key, value)
VALUES ('require_session', 'false')
ON CONFLICT (key) DO NOTHING;
