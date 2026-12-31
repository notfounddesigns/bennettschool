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

// Manager-only changes to someone's profile: name, role, removing or
// restoring them, and clearing their password so they set a new one.
Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response(null, { headers: CORS })
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  const supabase = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  )

  let body: {
    session_token?: string
    homebase_id?: string | number
    name?: string
    role_id?: number
    is_active?: boolean
    clear_password?: boolean
  }
  try {
    body = await req.json()
  } catch {
    return json({ error: 'Invalid JSON body' }, 400)
  }

  const caller = await sessionCaller(supabase, body.session_token)
  if (!caller) return json({ error: SIGN_IN_AGAIN }, 401)
  if (caller.role_id !== MANAGER_ROLE) {
    return json({ error: 'Only a manager can change student accounts.' }, 403)
  }

  const { homebase_id } = body
  if (!homebase_id) return json({ error: 'homebase_id is required' }, 400)

  const changes: Record<string, unknown> = {}

  if (body.name !== undefined) {
    if (typeof body.name !== 'string' || !body.name.trim()) {
      return json({ error: 'Name cannot be empty.' }, 400)
    }
    changes.name = body.name.trim()
  }

  if (body.role_id !== undefined) {
    if (!Number.isInteger(body.role_id)) return json({ error: 'Unknown role.' }, 400)
    // The clients send roles.id; profiles_view joins on roles.role_id. The two
    // differ for one row, so either is accepted, as it was before this check.
    const { data: roles } = await supabase
      .from('roles')
      .select('id')
      .or(`id.eq.${body.role_id},role_id.eq.${body.role_id}`)
      .limit(1)
    if (!roles || roles.length === 0) return json({ error: 'Unknown role.' }, 400)
    changes.role_id = body.role_id
  }

  if (body.is_active !== undefined) {
    if (typeof body.is_active !== 'boolean') return json({ error: 'is_active must be true or false' }, 400)
    changes.is_active = body.is_active
  }

  if (body.clear_password === true) changes.password_hash = null

  if (Object.keys(changes).length === 0) return json({ error: 'Nothing to change.' }, 400)

  const { data: updated, error } = await supabase
    .from('profiles')
    .update(changes)
    .eq('homebase_id', homebase_id)
    .select('homebase_id')

  if (error) {
    console.error('[admin-profile] update error:', error.message)
    return json({ error: 'Could not save. Please try again.' }, 500)
  }
  if (!updated || updated.length === 0) return json({ error: 'No student found.' }, 404)

  // A removed student, or one whose password was cleared, is signed out.
  if (changes.is_active === false || body.clear_password === true) {
    await supabase.from('app_sessions').delete().eq('homebase_id', homebase_id)
  }

  return json({ result: 'ok' })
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
