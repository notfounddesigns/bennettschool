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

  const supabase = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  )

  let body: { homebase_id?: string | number; current_pin?: string; new_pin?: string; session_token?: string }
  try {
    body = await req.json()
  } catch {
    return json({ error: 'Invalid JSON body' }, 400)
  }

  const { homebase_id, current_pin, new_pin, session_token } = body

  if (!homebase_id || !current_pin || !new_pin) {
    return json({ error: 'homebase_id, current_pin, and new_pin are required' }, 400)
  }

  if (!/^\d{6}$/.test(current_pin) || !/^\d{6}$/.test(new_pin)) {
    return json({ error: 'PINs must be exactly 6 digits' }, 400)
  }

  // Who is asking: people change their own PIN, a manager changes anyone's.
  const caller = await sessionCaller(supabase, session_token)
  if (caller) {
    if (!sameId(caller.homebase_id, homebase_id) && caller.role_id !== MANAGER_ROLE) {
      return json({ error: 'You can only change your own PIN.' }, 403)
    }
  } else if (await sessionRequired(supabase)) {
    return json({ error: SIGN_IN_AGAIN }, 401)
  }

  // Verify the current PIN against this student's stored hash
  const { data: profile, error: fetchError } = await supabase
    .from('profiles')
    .select('pin_hash')
    .eq('homebase_id', homebase_id)
    .maybeSingle()

  if (fetchError || !profile) {
    console.error('[change-pin] profile lookup error:', fetchError?.message)
    return json({ error: 'Could not verify your current PIN. Please try again.' }, 500)
  }

  const row = profile as { pin_hash: string | null }
  const currentMatches = row.pin_hash
    ? await verifyPin(current_pin, row.pin_hash)
    : false

  if (!currentMatches) {
    return json({ error: 'Current PIN is incorrect.' }, 401)
  }

  // Check for collision — fetch all other students' hashed PINs
  const { data: existing, error: collisionError } = await supabase
    .from('profiles')
    .select('pin_hash')
    .neq('homebase_id', homebase_id)
    .not('pin_hash', 'is', null)

  if (collisionError) {
    console.error('[change-pin] collision check error:', collisionError.message)
    return json({ error: 'Could not verify PIN uniqueness. Please try again.' }, 500)
  }

  if (existing) {
    for (const other of existing as Array<{ pin_hash: string }>) {
      if (await verifyPin(new_pin, other.pin_hash)) {
        return json({ error: 'PIN already in use. Please choose a different one.' }, 409)
      }
    }
  }

  const pinHash = await hashPin(new_pin)

  const { error } = await supabase
    .from('profiles')
    .update({ pin_hash: pinHash })
    .eq('homebase_id', homebase_id)

  if (error) {
    console.error('[change-pin] update error:', error.message)
    return json({ error: 'Could not save PIN. Please try again.' }, 500)
  }

  return json({ result: 'ok' })
})

function arrayBufferToBase64(buffer: ArrayBuffer): string {
  return btoa(String.fromCharCode(...new Uint8Array(buffer)))
}

function base64ToUint8Array(base64: string): Uint8Array {
  return new Uint8Array(atob(base64).split("").map(c => c.charCodeAt(0)))
}

async function verifyPin(pin: string, stored: string): Promise<boolean> {
  const [saltB64, hashB64] = stored.split(':')
  if (!saltB64 || !hashB64) return false

  const salt = base64ToUint8Array(saltB64)
  const encoder = new TextEncoder()

  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(pin),
    { name: "PBKDF2" },
    false,
    ["deriveBits"]
  )

  const hashBuffer = await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt, iterations: 100000, hash: "SHA-256" },
    key,
    256
  )

  return arrayBufferToBase64(hashBuffer) === hashB64
}

async function hashPin(pin: string): Promise<string> {
  const salt = crypto.getRandomValues(new Uint8Array(16))
  const encoder = new TextEncoder()

  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(pin),
    { name: "PBKDF2" },
    false,
    ["deriveBits"]
  )

  const hashBuffer = await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt, iterations: 100000, hash: "SHA-256" },
    key,
    256
  )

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
