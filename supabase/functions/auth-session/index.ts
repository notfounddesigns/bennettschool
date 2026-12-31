import { createClient, type SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { crypto } from "jsr:@std/crypto";

const CORS = {
  'Access-Control-Allow-Origin':  '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...CORS, 'Content-Type': 'application/json' },
  })
}

// Answers "who is this token?" so a client restoring a saved sign-in gets the
// account and role from the server. With action "logout" it ends the session.
Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response(null, { headers: CORS })
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  const supabase = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  )

  let body: { session_token?: string; action?: string }
  try {
    body = await req.json()
  } catch {
    return json({ error: 'Invalid JSON body' }, 400)
  }

  const { session_token, action } = body

  if (action === 'logout') {
    if (typeof session_token === 'string' && session_token.length >= 20) {
      await supabase.from('app_sessions').delete().eq('token_hash', await sha256Hex(session_token))
    }
    return json({ result: 'ok' })
  }

  const caller = await sessionCaller(supabase, session_token)
  if (!caller) return json({ error: SIGN_IN_AGAIN }, 401)

  return json({ result: 'ok', student: caller })
})

// ── Sessions ────────────────────────────────────────────────────────────────
// auth-login hands each signed-in user a random token and stores its SHA-256
// in app_sessions. Functions that change an account take that token and look
// the caller up here, so who is asking is decided by the server and not by
// what the client says. Keep this block the same in every function.

type Caller = { homebase_id: number; name: string; role_id: number }

const MANAGER_ROLE = 3
const SIGN_IN_AGAIN = 'Your session has expired. Please sign in again.'

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return Array.from(new Uint8Array(digest)).map(b => b.toString(16).padStart(2, '0')).join('')
}

// The signed-in, still-active profile behind a token, or null.
async function sessionCaller(supabase: SupabaseClient, token: unknown): Promise<Caller | null> {
  if (typeof token !== 'string' || token.length < 20) return null

  const { data: session } = await supabase
    .from('app_sessions')
    .select('homebase_id, expires_at')
    .eq('token_hash', await sha256Hex(token))
    .maybeSingle()
  if (!session || new Date(session.expires_at).getTime() <= Date.now()) return null

  const { data: profile } = await supabase
    .from('profiles')
    .select('homebase_id, name, role_id, is_active')
    .eq('homebase_id', session.homebase_id)
    .maybeSingle()
  if (!profile || !profile.is_active) return null

  return { homebase_id: profile.homebase_id, name: profile.name, role_id: profile.role_id }
}

// While settings.require_session is 'false', callers without a token are
// still served the old way so clients released before sessions keep working.
// If the setting cannot be read, a session is required.
async function sessionRequired(supabase: SupabaseClient): Promise<boolean> {
  const { data, error } = await supabase
    .from('settings')
    .select('value')
    .eq('key', 'require_session')
    .maybeSingle()
  if (error) return true
  return data?.value === 'true'
}

function sameId(a: unknown, b: unknown): boolean {
  return String(a) === String(b)
}
