import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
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

  let body: { pin?: string }
  try {
    body = await req.json()
  } catch {
    return json({ error: 'Invalid JSON body' }, 400)
  }

  const { pin } = body
  if (!pin || !/^\d{6}$/.test(pin)) return json({ student: null })

  // Fetch everyone on the roster who has a hashed PIN set. A student who has
  // been removed keeps their PIN (so it comes back if they are reactivated)
  // but cannot punch with it.
  const { data, error } = await supabase
    .from('profiles')
    .select('homebase_id, name, pin_hash')
    .not('pin_hash', 'is', null)
    .eq('is_active', true)

  if (error || !data) return json({ student: null })

  for (const row of data as Array<{ homebase_id: number; name: string; pin_hash: string }>) {
    // Hashed PIN — verify with PBKDF2
    if (await verifyPin(pin, row.pin_hash)) {
      return json({ student: { homebase_id: row.homebase_id, name: row.name } })
    }
  }

  return json({ student: null })
})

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

function arrayBufferToBase64(buffer: ArrayBuffer): string {
  return btoa(String.fromCharCode(...new Uint8Array(buffer)))
}
