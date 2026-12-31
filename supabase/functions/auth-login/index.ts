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

const SESSION_DAYS = 30

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response(null, { headers: CORS })
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  const supabase = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  )

  let body: { first_name?: string; last_name?: string; password?: string }
  try {
    body = await req.json()
  } catch {
    return json({ data: {error: 'Invalid JSON body' }}, 400)
  }

  const { first_name, last_name, password } = body
  if (!first_name || !last_name || !password) {
    return json({ data: { error: 'first_name, last_name, and password are required' }}, 400)
  }

  // Kiosk keyboards (iOS smart punctuation) substitute curly apostrophes for
  // straight ones, so "O'Neal" typed on a tablet won't match a name stored
  // with an ASCII apostrophe. Normalize curly quotes back to ASCII.
  const normalize = (s: string) => s.replace(/[‘’]/g, "'").trim()

  const full_name = normalize(first_name) + ' ' + normalize(last_name)

  // ── 1. Check if user exists in DB
  const { data: id } = await supabase
  .from('profiles')
  .select('homebase_id')
  .ilike('name', full_name)
  .single()

  if (!id) { return json({ data: {error: 'No student found.' }}, 500) }

  const student_id = id.homebase_id

  // ── 2. Fetch first-time password from settings ────────────────────────────
  const { data: setting, error: settingErr } = await supabase
    .from('settings')
    .select('value')
    .eq('key', 'first_time_password')
    .single()

  if (settingErr || !setting) {
    console.error('[auth-login] Could not fetch first_time_password:', settingErr?.message)
    return json({ data: {error: 'Server configuration error.' }}, 500)
  }

  const firstTimePassword = setting.value

  // ── 3. Fetch this student's profile (if exists) ──────────────────────────
  const { data: student } = await supabase
    .from('profiles')
    .select('homebase_id, name, role_id, password_hash, is_active')
    .eq('homebase_id', student_id)
    .single()

  // ── 4. Check if student is active
  if (!student?.is_active) { return json({ data: {error: 'Your account has been disabled. Please contact your Administrator.' }}, 401) }

  // ── 5. Check password ─────────────────────────────────────────────────────
  const hasPersonalPassword = !!student?.password_hash
  let result: 'ok' | 'first_time'

  if (hasPersonalPassword) {
    // Verify against their stored hash
    const match  = await verifyPassword(password, student!.password_hash!)
    if (!match) {
      return json({ data: {error: 'Incorrect password.' }}, 401)
    }
    result = 'ok'
  } else {
    // No personal password set yet — check against first-time password
    if (password !== firstTimePassword) {
      return json({ data: {error: 'Incorrect password.' }}, 401)
    }
    // Correct first-time password — the client prompts for a new one
    result = 'first_time'
  }

  // ── 6. Start a session ────────────────────────────────────────────────────
  // The password hash never leaves the server.
  const signedIn = {
    homebase_id: student.homebase_id,
    name: student.name,
    role_id: student.role_id,
    is_active: student.is_active,
  }
  const token = await startSession(supabase, student.homebase_id)

  return json(token ? { result, student: signedIn, token } : { result, student: signedIn })
})

// Stores the SHA-256 of a new random token and returns the token itself. A
// failure here is logged and sign-in still succeeds without a token, so a
// sessions problem cannot lock everyone out.
async function startSession(supabase: SupabaseClient, homebaseId: number): Promise<string | null> {
  try {
    const bytes = crypto.getRandomValues(new Uint8Array(32))
    const token = btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
    const now = Date.now()

    await supabase.from('app_sessions').delete().lt('expires_at', new Date(now).toISOString())

    const { error } = await supabase.from('app_sessions').insert({
      token_hash: await sha256Hex(token),
      homebase_id: homebaseId,
      expires_at: new Date(now + SESSION_DAYS * 24 * 60 * 60 * 1000).toISOString(),
    })
    if (error) {
      console.error('[auth-login] could not start session:', error.message)
      return null
    }
    return token
  } catch (e) {
    console.error('[auth-login] could not start session:', e instanceof Error ? e.message : e)
    return null
  }
}

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return Array.from(new Uint8Array(digest)).map(b => b.toString(16).padStart(2, '0')).join('')
}

function base64ToUint8Array(base64: string): Uint8Array {
  return new Uint8Array(atob(base64).split("").map(c => c.charCodeAt(0)))
}

async function verifyPassword(password: string, storedHash: string): Promise<boolean> {
  const [saltBase64, hashBase64] = storedHash.split(":")
  const salt = base64ToUint8Array(saltBase64)
  const storedHashBytes = base64ToUint8Array(hashBase64)

  const encoder = new TextEncoder()
  const passwordKey = await crypto.subtle.importKey(
    "raw",
    encoder.encode(password),
    { name: "PBKDF2" },
    false,
    ["deriveBits"]
  )

  const newHashBuffer = await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt, iterations: 100000, hash: "SHA-256" },
    passwordKey,
    256
  )

  const newHashBytes = new Uint8Array(newHashBuffer)

  // Constant-time comparison — prevents timing attacks
  if (storedHashBytes.length !== newHashBytes.length) return false
  let diff = 0
  for (let i = 0; i < storedHashBytes.length; i++) {
    diff |= storedHashBytes[i] ^ newHashBytes[i]
  }

  return diff === 0
}
