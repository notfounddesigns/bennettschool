import { createClient, type SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2'
import jpeg from 'npm:jpeg-js@0.4.4'
import { detectFaces, scaleWidth, toGray, unpackCascade } from './pico.ts'

// Looks for a face in a punch photo. When there is none, it adds a Needs
// Attention item so staff can look at the photo. A photo with a face is left
// alone (matching the face to the student is a later step).
//
// Called by the database each time a punch saves a photo (see
// src/sql/20270101090000_punch_photo_face_check.sql), which sends
// settings.photo_check_key in x-check-key. The photo is read from storage and
// examined here; it is not sent anywhere else.
//
// { "dry_run": true, "paths": [...] } scores photos and changes nothing.

const PHOTOS = 'punch-photos'
// The face model (public/models/facefinder in this repository). A function
// cannot bundle a binary file, so the first run fetches it, checks it against
// the hash below and keeps a copy in a private bucket; later runs read that.
const MODEL_BUCKET = 'models'
const MODEL_PATH = 'facefinder'
const MODEL_SHA256 = 'd8014993e7298c7b1865d1f8b855d6dbf4ec5c808bf879e2091ab6837abf90cd'
const MODEL_SOURCES = [
  'https://dashboard.bscdecatur.com/models/facefinder',
  'https://raw.githubusercontent.com/nenadmarkus/pico/c2e81f9d23cc11d1a612fd21e4f9de0921a5d0d9/rnt/cascades/facefinder',
]
const DEFAULT_MIN_SCORE = 5
// The kiosk squeezes whatever shape the camera gives it into a 4:3 photo, so
// a tablet held upright saves faces stretched sideways, which the detector
// does not recognise. Each photo is therefore also tried at the widths that
// undo the common cases: 1 as saved, 0.5625 for a 3:4 camera, 0.42 for 9:16,
// 0.75 and 1.3333 for cameras wider or narrower than 4:3.
const WIDTHS = [1, 0.5625, 0.42, 0.75, 1.3333]
const TYPE = 'no_face_in_photo'

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { 'Content-Type': 'application/json' } })
}

function sameText(a: string, b: string): boolean {
  let diff = 0
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return diff === 0
}

let classifier: ReturnType<typeof unpackCascade> | null = null

async function isModel(bytes: Uint8Array): Promise<boolean> {
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes))
  return Array.from(digest, b => b.toString(16).padStart(2, '0')).join('') === MODEL_SHA256
}

async function loadClassifier(supabase: SupabaseClient) {
  if (classifier) return classifier

  const { data: stored } = await supabase.storage.from(MODEL_BUCKET).download(MODEL_PATH)
  let bytes = stored ? new Uint8Array(await stored.arrayBuffer()) : null
  if (bytes && !(await isModel(bytes))) bytes = null

  if (!bytes) {
    for (const url of MODEL_SOURCES) {
      try {
        const res = await fetch(url)
        if (!res.ok) continue
        const fetched = new Uint8Array(await res.arrayBuffer())
        if (!(await isModel(fetched))) continue
        bytes = fetched
        break
      } catch {
        // Try the next source.
      }
    }
    if (!bytes) throw new Error('face model not available')
    const { error } = await supabase.storage
      .from(MODEL_BUCKET)
      .upload(MODEL_PATH, bytes, { contentType: 'application/octet-stream', upsert: true })
    if (error) console.error('[check-punch-photo] could not keep the face model:', error.message)
  }

  classifier = unpackCascade(bytes)
  return classifier
}

interface PhotoScores {
  width: number
  height: number
  /** The strongest face score at each of WIDTHS; 0 when nothing face-like is found. */
  scores: number[]
}

async function scorePhoto(supabase: SupabaseClient, path: string): Promise<PhotoScores> {
  const classify = await loadClassifier(supabase)
  const { data, error } = await supabase.storage.from(PHOTOS).download(path)
  if (error || !data) throw new Error(`photo not available: ${error?.message ?? 'empty'}`)
  const image = jpeg.decode(new Uint8Array(await data.arrayBuffer()), { useTArray: true, maxMemoryUsageInMB: 64 })
  const gray = toGray(image.data, image.width, image.height)
  const scores = WIDTHS.map(w => {
    const best = detectFaces(w === 1 ? gray : scaleWidth(gray, w), classify)[0]?.score ?? 0
    return Math.round(best * 10) / 10
  })
  return { width: image.width, height: image.height, scores }
}

function punchTime(at: unknown): string {
  const date = typeof at === 'string' ? new Date(at) : null
  if (!date || Number.isNaN(date.getTime())) return ''
  return ' at ' + date.toLocaleTimeString('en-US', { timeZone: 'America/Chicago', hour: 'numeric', minute: '2-digit' })
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  const supabase = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  )

  const { data: settings } = await supabase
    .from('settings')
    .select('key, value')
    .in('key', ['photo_check_key', 'photo_face_min_score'])
  const setting = (name: string) => settings?.find(s => s.key === name)?.value as string | undefined
  const key = setting('photo_check_key')
  const given = req.headers.get('x-check-key') ?? ''
  if (!key || given.length !== key.length || !sameText(given, key)) {
    return json({ error: 'Not allowed' }, 401)
  }
  const parsed = Number(setting('photo_face_min_score'))
  const minScore = Number.isFinite(parsed) && parsed > 0 ? parsed : DEFAULT_MIN_SCORE

  let body: Record<string, unknown>
  try {
    body = await req.json()
  } catch {
    return json({ error: 'Invalid request' }, 400)
  }

  if (body.dry_run === true) {
    const paths = Array.isArray(body.paths) ? body.paths.filter(p => typeof p === 'string').slice(0, 12) : []
    const results: Array<{ path: string; error?: string } & Partial<PhotoScores>> = []
    for (const path of paths as string[]) {
      try {
        results.push({ path, ...(await scorePhoto(supabase, path)) })
      } catch (err) {
        results.push({ path, error: err instanceof Error ? err.message : 'failed' })
      }
    }
    return json({ dry_run: true, min_score: minScore, widths: WIDTHS, results })
  }

  const path = typeof body.path === 'string' ? body.path : ''
  const homebaseId = Number(body.homebase_id)
  const date = typeof body.date === 'string' ? body.date : ''
  const punch = typeof body.punch === 'string' && body.punch ? body.punch : 'punch'
  if (!path || !Number.isFinite(homebaseId) || !/^\d{4}-\d{2}-\d{2}$/.test(date)) {
    return json({ error: 'Invalid request' }, 400)
  }

  let score: number
  try {
    score = Math.max(...(await scorePhoto(supabase, path)).scores)
  } catch (err) {
    // A photo that cannot be read is not evidence of anything; leave it.
    console.error('[check-punch-photo] could not check', path, err instanceof Error ? err.message : err)
    return json({ error: 'Could not check the photo.' }, 500)
  }
  if (score >= minScore) return json({ face: true, score })

  const { data: profile } = await supabase
    .from('profiles')
    .select('name, role_id, is_active')
    .eq('homebase_id', homebaseId)
    .maybeSingle()
  // Test accounts stay out of every staff view.
  if (!profile || profile.role_id === 99) return json({ face: false, score, flagged: false })

  const { error } = await supabase.from('needs_attention_items').upsert(
    {
      homebase_id: homebaseId,
      student_name: profile.name,
      date,
      type: TYPE,
      description: `No face found in the ${punch} photo${punchTime(body.at)}.`,
    },
    { onConflict: 'homebase_id,date,type', ignoreDuplicates: true },
  )
  if (error) {
    console.error('[check-punch-photo] could not add the item:', error.message)
    return json({ error: 'Could not record the result.' }, 500)
  }
  return json({ face: false, score, flagged: true })
})
