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

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response(null, { headers: CORS })
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  // Use service role key so we can upsert without RLS restrictions
  const supabase = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  )

  let body: { homebase_id?: string; password?: string; name?: string; session_token?: string }
  try {
    body = await req.json()
  } catch {
    return json({ error: 'Invalid JSON body' }, 400)
  }

  const { homebase_id, password, name, session_token } = body

  if (!homebase_id || !password) {
    return json({ error: 'homebase_id and password are required' }, 400)
  }

  let userName = "";
  if (!name) userName = "Invalid Name";
  else userName = name;

  if (password.length < 8) {
    return json({ error: 'Password must be at least 8 characters.' }, 400)
  }

  // Who is asking: people set their own password, a manager sets anyone's.
  const caller = await sessionCaller(supabase, session_token)
  const isSelf = !!caller && sameId(caller.homebase_id, homebase_id)
  if (caller) {
    if (!isSelf && caller.role_id !== MANAGER_ROLE) {
      return json({ error: 'You can only change your own password.' }, 403)
    }
  } else if (await sessionRequired(supabase)) {
    return json({ error: SIGN_IN_AGAIN }, 401)
  }

  // hash password to store in db
  const storedPw = await hashPassword(password)

  if (isSelf) {
    // Your own password: nothing else on the profile changes.
    const { error } = await supabase
      .from('profiles')
      .update({ password_hash: storedPw })
      .eq('homebase_id', homebase_id)

    if (error) {
      console.error('[auth-set-password] update error:', error.message)
      return json({ error: 'Could not save password. Please try again.' }, 500)
    }
  } else {
    // A manager adding a student or resetting a password — creates the row
    // if it does not exist yet
    const { error } = await supabase
      .from('profiles')
      .upsert({ homebase_id, password_hash: storedPw, name: userName }, { onConflict: 'homebase_id' })

    if (error) {
      console.error('[auth-set-password] upsert error:', error.message)
      return json({ error: 'Could not save password. Please try again.' }, 500)
    }
  }

  // A new password signs the account out everywhere except where it was set.
  let stale = supabase.from('app_sessions').delete().eq('homebase_id', homebase_id)
  if (isSelf) stale = stale.neq('token_hash', await sha256Hex(session_token!))
  await stale

  return json({ result: 'ok' })
})

function arrayBufferToBase64(buffer: ArrayBuffer): string {
  return btoa(String.fromCharCode(...new Uint8Array(buffer)))
}

async function hashPassword(password: string): Promise<string> {
  const salt = crypto.getRandomValues(new Uint8Array(16))
  const encoder = new TextEncoder()

  const passwordKey = await crypto.subtle.importKey(
    "raw",
    encoder.encode(password),
    { name: "PBKDF2" },
    false,
    ["deriveBits"]
  )

  const hashBuffer = await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt, iterations: 100000, hash: "SHA-256" },
    passwordKey,
    256
  )

  // Store as "salt:hash" so you can retrieve both later
  return `${arrayBufferToBase64(salt.buffer)}:${arrayBufferToBase64(hashBuffer)}`
}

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
