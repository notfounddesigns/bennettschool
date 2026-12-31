import { createClient, type SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2'

// Removes the records of students who left more than settings.retention_days
// ago: their punch photos here, then everything else in one transaction
// through remove_student_records (see src/sql/20261231180000_record_retention.sql).
//
// Run nightly by pg_cron, which sends settings.purge_key in x-purge-key. With
// { "dry_run": true } it reports who is due and how many photos they have,
// and deletes nothing.

const BUCKET = 'punch-photos'
const PAGE = 100

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { 'Content-Type': 'application/json' } })
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  const supabase = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  )

  const { data: key } = await supabase.from('settings').select('value').eq('key', 'purge_key').maybeSingle()
  const given = req.headers.get('x-purge-key') ?? ''
  if (!key?.value || given.length !== key.value.length || !sameText(given, key.value)) {
    return json({ error: 'Not allowed' }, 401)
  }

  let dryRun = false
  try {
    dryRun = (await req.json())?.dry_run === true
  } catch {
    // No body: a real run.
  }

  const { data: due, error: dueError } = await supabase.rpc('students_due_for_removal')
  if (dueError) {
    console.error('[purge] could not list students:', dueError.message)
    return json({ error: 'Could not list students due for removal.' }, 500)
  }

  const removed: unknown[] = []
  const failed: unknown[] = []

  for (const student of (due ?? []) as Array<{ homebase_id: number; name: string; deactivated_at: string }>) {
    try {
      // Photos first: if they cannot all be deleted, the rows stay and the
      // student is tried again tomorrow.
      const photos = await photoPaths(supabase, student.homebase_id)

      if (dryRun) {
        removed.push({ ...student, photos: photos.length, dry_run: true })
        continue
      }

      for (let i = 0; i < photos.length; i += PAGE) {
        const { error } = await supabase.storage.from(BUCKET).remove(photos.slice(i, i + PAGE))
        if (error) throw new Error(`photos: ${error.message}`)
      }

      const { data: rows, error } = await supabase.rpc('remove_student_records', { p_homebase_id: student.homebase_id })
      if (error) throw new Error(`records: ${error.message}`)

      removed.push({ ...student, photos: photos.length, rows })
    } catch (e) {
      const message = e instanceof Error ? e.message : String(e)
      console.error(`[purge] ${student.homebase_id}: ${message}`)
      failed.push({ homebase_id: student.homebase_id, error: message })
    }
  }

  return json({ dry_run: dryRun, due: (due ?? []).length, removed, failed }, failed.length ? 500 : 200)
})

// Every file in the student's folder. Punch photos are stored as
// "<homebase_id>/<timestamp>.jpg".
async function photoPaths(supabase: SupabaseClient, homebaseId: number): Promise<string[]> {
  const folder = String(homebaseId)
  const paths: string[] = []
  for (let offset = 0; ; offset += PAGE) {
    const { data, error } = await supabase.storage.from(BUCKET).list(folder, { limit: PAGE, offset })
    if (error) throw new Error(`listing photos: ${error.message}`)
    for (const file of data ?? []) paths.push(`${folder}/${file.name}`)
    if (!data || data.length < PAGE) return paths
  }
}

// Compares without stopping at the first difference.
function sameText(a: string, b: string): boolean {
  let diff = 0
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return diff === 0
}
