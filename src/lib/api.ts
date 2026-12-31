import { localDateStr } from './helpers';
import { supabase, SUPABASE_URL, SUPABASE_ANON_KEY, PROXY, AUTH_HEADERS } from './supabase';

// ── Types ─────────────────────────────────────────────────────────────────
export interface LoginResult {
  result: 'first_time' | 'ok';
  student: Student;
  // Proves to the server who is signed in. Absent only if the server could
  // not start a session.
  token?: string;
  // The auth-login function nests its error under `data`; a few paths return a
  // flat `error`. Read both so real messages surface instead of a generic one.
  data?: { error?: string };
  error?: string;
}
export interface Student {
  homebase_id: number;
  name: string;
  role_id: number;
}

export interface HoursType {
  id: number;
  name: string;
}

export interface HourEntry {
  date: string;
  hours: number;
}

export interface DeEntry {
  id: number;
  date: string;
  hours: number;
  module: string;
  percentage: number | null;
  verified: boolean;
}

// 'exam' — Exam Grades tab; 'ws' — WS Grades tab. Both live in `grades`.
export type GradeType = 'exam' | 'ws';

export interface GradeEntry {
  id: number;
  date: string;
  project: string;
  category: string;
  score: number;
  notes: string | null;
  grade_type: GradeType;
}

export interface StudentDashboard {
  totalHrsAll: number;
  hrsToGrad: number;
  percentComplete: number;
  currentMonthHrs: number;
  currentMonthDeHrs: number;
  inPersonHrsList: HourEntry[];
  deHrsList: DeEntry[];
  timeclockHrsList: HourEntry[];
  examGrades: GradeEntry[];
  wsGrades: GradeEntry[];
}

export interface MgmtEmployee {
  homebase_id: number;
  name: string;
  role_id: number;
  role_name: string;
  total_hrs: number;
  hrs_to_graduate: number;
  percent_complete: number;
}

export interface Role {
  id: number;
  role_name: string;
}

export interface SyncRecord {
  synced_at: string;
  date_synced: string;
  inserted: number;
  synced_by: string | null;
}

export interface HomebaseEmployee {
  id: number;
  first_name: string;
  last_name: string;
}

// ── API functions ─────────────────────────────────────────────────────────

export async function homebaseFetch(path: string): Promise<HomebaseEmployee[]> {
  const res = await fetch(`${PROXY}/homebase${path}`, { headers: AUTH_HEADERS });
  if (!res.ok) throw new Error(`Homebase proxy error: ${res.status}`);
  return res.json() as Promise<HomebaseEmployee[]>;
}

export async function fetchStudentDashboard(employeeUserId: number): Promise<StudentDashboard> {
  const [
    { data: profile, error: profileError },
    { data: hoursData, error: hoursError },
    { data: timeclockData, error: timeclockError },
    { data: deHoursData, error: deHoursError },
    { data: gradesData, error: gradesError },
  ] = await Promise.all([
    supabase
      // Not profiles_view: that leaves Test-role accounts out, and they still
      // need their own totals.
      .from('student_totals_view')
      .select(`homebase_id, name, total_hrs, hrs_to_graduate, percent_complete`)
      .eq('homebase_id', employeeUserId)
      .single(),
    supabase
      .from('hours')
      .select('homebase_id, date, hours')
      .eq('homebase_id', employeeUserId)
      .order('date', { ascending: false }),
    supabase
      .from('timeclock_entries')
      .select('homebase_id, date, hours_worked')
      .eq('homebase_id', employeeUserId)
      .order('date', { ascending: false }),
    supabase
      .from('de_hours')
      .select('id, homebase_id, date, hours, module, percentage, verified')
      .eq('homebase_id', employeeUserId)
      .order('date', { ascending: false }),
    supabase
      .from('grades')
      .select('id, date, project, category, score, notes, grade_type')
      .eq('homebase_id', employeeUserId)
      .eq('is_active', true)
      .order('date', { ascending: false }),
  ]);
  
  if (profileError) {
    console.error('Error fetching dashboard summary…', profileError);
    throw new Error('Failed to load dashboard');
  } else if (hoursError) {
    console.error('Error fetching dashboard hours…', hoursError);
    throw new Error('Failed to load dashboard');
  } else if (timeclockError) {
    console.error('Error fetching dashboard timeclock entries…', timeclockError);
    throw new Error('Failed to load dashboard');
  } else if (deHoursError) {
    console.error('Error fetching dashboard DE hours…', deHoursError);
    throw new Error('Failed to load dashboard');
  } else if (gradesError) {
    console.error('Error fetching dashboard grades…', gradesError);
    throw new Error('Failed to load dashboard');
  }
  
  const hoursList = (hoursData as Array<{ hours: number; date: string;}>) ?? [];
  hoursList.map(h => { h.date = h.date.slice(0, 10); return h; });
  const timeclockHrsList = (timeclockData as Array<{ hours_worked: number; date: string;}>) ?? [];

  // Merge both lists, treating entries with the same date and type_id as
  // duplicates. hours_list is applied second so its version wins on any duplicate.
  const byKey = new Map<string, typeof hoursList[number]>();
  for (const h of hoursList) byKey.set(`${h.date}`, h);
  for (const h of timeclockHrsList) byKey.set(`${h.date}`, { date: h.date, hours: h.hours_worked });
  const combinedHrsList = [...byKey.values()];

  const inPersonHrsList: HourEntry[] = combinedHrsList
    .sort((a, b) => new Date(b.date).getTime() - new Date(a.date).getTime())
    .map(({ date, hours: h }) => ({ date, hours: h }));

  const deHrsList: DeEntry[] = deHoursData
    .filter(h => h.hours >= 0)
    .sort((a, b) => new Date(b.date).getTime() - new Date(a.date).getTime())
    .map(({ id, date, hours: h, module, percentage, verified }) => ({ id, date, hours: h, module, percentage, verified }));
  
  // calculate this month's hours and de hours based on date
  const thisMonth = localDateStr().slice(0, 7);
  const thisMonthHrs = inPersonHrsList
    .filter(h => h.date.slice(0, 7) === thisMonth)
    .reduce((sum, h) => sum + h.hours, 0);
  const thisMonthDeHrs = deHrsList
    .filter(h => h.date.slice(0, 7) === thisMonth)
    .reduce((sum, h) => sum + h.hours, 0);

  const grades = (gradesData as GradeEntry[]) ?? [];

  return {
    totalHrsAll: profile?.total_hrs ?? 0,
    hrsToGrad: profile?.hrs_to_graduate ?? 0,
    percentComplete: profile?.percent_complete ?? 0,
    currentMonthHrs: thisMonthHrs,
    currentMonthDeHrs: thisMonthDeHrs,
    inPersonHrsList,
    deHrsList,
    timeclockHrsList: [],
    examGrades: grades.filter(g => g.grade_type !== 'ws'),
    wsGrades: grades.filter(g => g.grade_type === 'ws'),
  };
}

type EmployeeRow = {
  homebase_id: number;
  name: string;
  role_id: number;
  role_name: string;
  de_hrs: number;
  total_hrs: number;
  hrs_to_graduate: number;
  percent_complete: number;
  in_person: number | null;
  // legacy_hrs: number | null;
  // is_active?: boolean;
  // hours_list: Array<{ type_id: number; hours: number; date: string; module: string; platform: string; verified: boolean }>;
  // hours: Array<{ id: number; type_id: number; hours: number; date: string; module: string; platform: string; verified: boolean }>;
};

export async function fetchEmployeeTable(): Promise<MgmtEmployee[]> {
  // Single round trip: is_active is read from profiles_view with everything else.
  let rows: EmployeeRow[];
  const { data, error } = await supabase
    .from('profiles_view')
    .select('homebase_id, name, role_id, role_name, total_hrs, hrs_to_graduate, percent_complete')
    .order('name');
    
  if (error) {
    console.error('Error fetching employee table', error);
    throw new Error('Failed to load dashboard');
  }

  rows = (data ?? []) as EmployeeRow[];

  return rows
  .map(emp => {
    return {
      homebase_id: emp.homebase_id,
      name: emp.name,
      role_id: emp.role_id,
      role_name: emp.role_name ?? '',
      total_hrs: emp.total_hrs ?? 0,
      hrs_to_graduate: emp.hrs_to_graduate ?? 0,
      percent_complete: emp.percent_complete ?? 0
    };
  });
}

export async function fetchStudentHours(homebaseId: number): Promise<HourEntry[]> {
  const [{ data: hours, error: hoursError }, { data: timeclockHours, error: timeclockError }] = await Promise.all([
    supabase
      .from('hours')
      .select('homebase_id, date, hours')
      .eq('homebase_id', homebaseId)
      .order('date', { ascending: false }),
    supabase
      .from('timeclock_entries')
      .select('homebase_id, date, hours_worked')
      .eq('homebase_id', homebaseId)
      .order('date', { ascending: false })
  ]);
      
  if (hoursError || timeclockError) throw new Error('Failed to load student hours');
  
  const hoursList = (hours as Array<{ hours: number; date: string;}>) ?? [];
  hoursList.map(h => { h.date = h.date.slice(0, 10); return h; });
  const timeclockHrsList = (timeclockHours as Array<{ hours_worked: number; date: string;}>) ?? [];

  // Merge both lists, treating entries with the same date and type_id as
  // duplicates. hours_list is applied second so its version wins on any duplicate.
  const byKey = new Map<string, typeof hoursList[number]>();
  for (const h of hoursList) byKey.set(`${h.date}`, h);
  for (const h of timeclockHrsList) byKey.set(`${h.date}`, { date: h.date, hours: h.hours_worked });
  const combinedHrsList = [...byKey.values()];

  const inPersonHrsList: HourEntry[] = combinedHrsList
    .sort((a, b) => new Date(b.date).getTime() - new Date(a.date).getTime())
    .map(({ date, hours: h }) => ({ date, hours: h }));
  
  return inPersonHrsList;
}

export async function fetchDeHours(homebaseId: number): Promise<DeEntry[]> {
  const { data, error } = await supabase
    .from('de_hours')
    .select('*')
    .eq('homebase_id', homebaseId)
    .eq('is_active', true)
    .order('date', { ascending: false });
  if (error) throw new Error('Failed to load DE hours');
  return (data ?? []) as DeEntry[];
}

export async function fetchRoles(): Promise<Role[]> {
  const { data, error } = await supabase
    .from('roles')
    .select('id, role_name')
    .order('id');
  if (error) throw new Error('Failed to load roles');
  return (data ?? []) as Role[];
}

export async function updateStudentRole(homebaseId: number, roleId: number): Promise<void> {
  await adminProfile(homebaseId, { role_id: roleId }, 'Failed to update role');
}

export interface TimeclockStatusEntry {
  homebase_id: number;
  name: string;
  date: string;
  clock_in: string;
  clock_out: string | null;
  is_clocked_in: boolean;
  on_break: boolean;
  worked_hours: number | null;
}

export async function fetchCurrentStudents(): Promise<TimeclockStatusEntry[]> {
  const { data, error } = await supabase
    .from('timeclock_status')
    .select(`homebase_id, name, date, clock_in, clock_out, is_clocked_in, on_break, break_start, break_end, worked_hours`)
    .order('clock_in', { ascending: false });

  if (error) throw new Error('Failed to load timeclock entries');

  return (data ?? []) as TimeclockStatusEntry[];
}

export async function fetchLastSync(): Promise<SyncRecord | null> {
  const { data } = await supabase
    .from('sync_log')
    .select('synced_at, date_synced, inserted, synced_by')
    .order('date_synced', { ascending: false })
    .limit(1)
    .maybeSingle();
  return data as SyncRecord | null;
}

export interface OverviewStats {
  yesterday: { hours: number; students: number };
  last7Days: { hours: number; students: number };
  mtd:       { hours: number; students: number };
}

export async function fetchOverviewStats(): Promise<OverviewStats> {
  const now = new Date();

  const yesterday = new Date(now);
  yesterday.setDate(yesterday.getDate() - 1);
  const yesterdayStr = yesterday.toISOString().split('T')[0];

  const sevenDaysAgo = new Date(now);
  sevenDaysAgo.setDate(sevenDaysAgo.getDate() - 7);
  const sevenDaysAgoStr = sevenDaysAgo.toISOString().split('T')[0];

  const mtdStartStr = new Date(now.getFullYear(), now.getMonth(), 1)
    .toISOString().split('T')[0];

  const startDate = mtdStartStr < sevenDaysAgoStr ? mtdStartStr : sevenDaysAgoStr;

  const { data } = await supabase
    .from('timeclock_status')
    .select('worked_hours, date, homebase_id')
    .gte('date', startDate)
    .not('clock_out', 'is', null);

  const rows = (data ?? []) as Array<{ worked_hours: number | null; date: string; homebase_id: number }>;
  rows.forEach(r => { r.date = r.date.split('T')[0]; });
  const yRows  = rows.filter(r => r.date === yesterdayStr);
  const w7Rows = rows.filter(r => r.date >= sevenDaysAgoStr);
  const mRows  = rows.filter(r => r.date >= mtdStartStr);

  const sum  = (a: typeof rows) => a.reduce((s, r) => s + (r.worked_hours ?? 0), 0);
  const uniq = (a: typeof rows) => new Set(a.map(r => r.homebase_id)).size;

  return {
    yesterday: { hours: sum(yRows),  students: uniq(yRows)  },
    last7Days: { hours: sum(w7Rows), students: uniq(w7Rows) },
    mtd:       { hours: sum(mRows),  students: uniq(mRows)  },
  };
}

export async function loadStudents(): Promise<HomebaseEmployee[]> {
  const params = new URLSearchParams({ resource: 'employees' });
  return homebaseFetch(`?${params}`);
}

export async function syncHoursByDate(
  date: string,
  synced_by: string,
): Promise<{ inserted: number }> {
  const res = await fetch(`${PROXY}/sync-hours-by-date`, {
    method: 'POST',
    headers: AUTH_HEADERS,
    body: JSON.stringify({ date }),
  });
  const resp = await res.json() as { result: string; inserted?: number; error?: string };
  if (!res.ok || resp.result !== 'ok') {
    throw new Error(resp.error ?? 'Sync failed');
  }

  // Log the sync
  await fetch(`${SUPABASE_URL}/rest/v1/sync_log`, {
    method: 'POST',
    headers: { ...AUTH_HEADERS, apikey: SUPABASE_ANON_KEY, Prefer: 'return=minimal' },
    body: JSON.stringify({
      date_synced: date,
      inserted: resp.inserted ?? 0,
      synced_by,
    }),
  }).catch(() => {});

  return { inserted: resp.inserted ?? 0 };
}

// Shared status handling for the hours/de_hours inserts below.
function throwOnHoursInsertError(res: Response): void {
  // handle these response statuses: 403, 422, 429, 500 and 501 with specific messages
  if (res.status === 403) {
    throw new Error('You do not have permission to submit hours. Please contact your administrator.');
  }
  if (res.status === 409) {
    throw new Error('A matching hours entry for this student and date already exists.');
  }
  if (res.status === 422) {
    throw new Error('Invalid data. Please check your inputs and try again.');
  }
  if (res.status === 429) {
    throw new Error('Too many requests. Please wait a moment and try again.');
  }
  if (res.status >= 500) {
    throw new Error('Server error. Please try again later.');
  }
  if (!res.ok) throw new Error('Save failed');
}

// In-person hours only (`hours.type_id` 1 and 3). DE hours live in their own
// `de_hours` table — use submitDeHours for those.
export async function submitHours(payload: {
  homebase_id: number;
  type_id: number;
  date: string;
  hours: string;
  module: string;
  platform: string;
  verified: boolean;
}): Promise<void> {
  const res = await fetch(`${SUPABASE_URL}/rest/v1/hours`, {
    method: 'POST',
    headers: { ...AUTH_HEADERS, apikey: SUPABASE_ANON_KEY, Prefer: 'return=minimal' },
    body: JSON.stringify({ ...payload}),
  });
  throwOnHoursInsertError(res);
}

// DE hours are their own table, so there is no type_id on the payload.
// `platform` is legacy and no longer written; `percentage` replaced it.
export async function submitDeHours(payload: {
  homebase_id: number;
  date: string;
  hours: string;
  module: string;
  percentage?: number | null;
  verified: boolean;
}): Promise<void> {
  const res = await fetch(`${SUPABASE_URL}/rest/v1/de_hours`, {
    method: 'POST',
    headers: { ...AUTH_HEADERS, apikey: SUPABASE_ANON_KEY, Prefer: 'return=minimal' },
    body: JSON.stringify({ ...payload }),
  });
  throwOnHoursInsertError(res);
}

export async function submitGradeEntry(payload: {
  homebase_id: number;
  date: string;
  project: string;
  category: string;
  score: number;
  notes: string | null;
  grade_type: GradeType;
}): Promise<void> {
  const res = await fetch(`${SUPABASE_URL}/rest/v1/grades`, {
    method: 'POST',
    headers: { ...AUTH_HEADERS, apikey: SUPABASE_ANON_KEY, Prefer: 'return=minimal' },
    body: JSON.stringify(payload),
  });
  if (!res.ok) throw new Error('Save failed');
}

// Targeted by primary key, so exactly one row is touched — a student who
// retook a test has several rows sharing date/project/category, and column
// matching would hit all of them. The is_active guard keeps a stale panel from
// editing a row somebody else already deleted.
export async function updateGradeEntry(
  id: number,
  updates: Partial<{ project: string; category: string; score: number }>
): Promise<void> {
  const { error } = await supabase
    .from('grades')
    .update(updates)
    .eq('id', id)
    .eq('is_active', true);
  if (error) throw new Error('Failed to update grade entry');
}

// "Deleting" a grade is a soft delete: the row stays put and is_active flips to
// false, which drops it out of every read path.
export async function removeGradeEntry(id: number): Promise<void> {
  const { error } = await supabase
    .from('grades')
    .update({ is_active: false })
    .eq('id', id);
  if (error) throw new Error('Failed to delete grade entry');
}

// A DE hours entry is a row in the `de_hours` table, targeted by its primary key
// so only that exact record is touched — duplicate entries that share the same
// date/module/percentage are unaffected.
export async function updateDeHoursEntry(
  id: number,
  updates: Partial<{ hours: number; module: string; percentage: number | null; verified: boolean, is_active: boolean }>
): Promise<void> {
  const { error } = await supabase.from('de_hours').update(updates).eq('id', id);
  if (error) throw new Error('Failed to update DE hours entry');
}

// ── Session ───────────────────────────────────────────────────────────────
// auth-login returns a token that the account functions (passwords, PINs,
// student changes) require, so the server decides who is asking.
const SESSION_TOKEN_KEY = 'session_token';

export function sessionToken(): string | null {
  return localStorage.getItem(SESSION_TOKEN_KEY);
}

export function saveSessionToken(token: string | undefined): void {
  if (token) localStorage.setItem(SESSION_TOKEN_KEY, token);
  else localStorage.removeItem(SESSION_TOKEN_KEY);
}

// The account behind the saved token, straight from the server, or null when
// the token is missing, expired or belongs to a removed account.
export async function fetchSessionStudent(): Promise<Student | null> {
  const token = sessionToken();
  if (!token) return null;
  const res = await fetch(`${PROXY}/auth-session`, {
    method: 'POST',
    headers: AUTH_HEADERS,
    body: JSON.stringify({ session_token: token }),
  });
  if (res.status === 401) return null;
  if (!res.ok) throw new Error('Could not check your session.');
  const data = await res.json() as { student?: Student };
  return data.student ?? null;
}

// Ends the portal's session on the server. The saved token is cleared either way.
export async function endSession(): Promise<void> {
  const token = sessionToken();
  saveSessionToken(undefined);
  await discardSession(token);
}

// Ends a session without touching the portal's saved token. The kiosk uses
// this: it signs a manager in only to check them, and never keeps the session.
export async function discardSession(token: string | null | undefined): Promise<void> {
  if (!token) return;
  await fetch(`${PROXY}/auth-session`, {
    method: 'POST',
    headers: AUTH_HEADERS,
    body: JSON.stringify({ session_token: token, action: 'logout' }),
  });
}

// Manager-only profile changes, checked on the server against the session.
async function adminProfile(
  homebaseId: number,
  changes: { name?: string; role_id?: number; is_active?: boolean; clear_password?: boolean },
  fallback: string,
): Promise<void> {
  const res = await fetch(`${PROXY}/admin-profile`, {
    method: 'POST',
    headers: AUTH_HEADERS,
    body: JSON.stringify({ session_token: sessionToken(), homebase_id: homebaseId, ...changes }),
  });
  if (res.ok) return;
  const data = await res.json().catch(() => null) as { error?: string } | null;
  // Session and permission problems carry a message worth showing.
  throw new Error(res.status === 401 || res.status === 403 ? data?.error ?? fallback : fallback);
}

export async function loginEmployee(
  first: string,
  last: string,
  password: string,
): Promise<{ result: 'first_time' | 'ok'; student: Student; token?: string }> {
  const res = await fetch(`${PROXY}/auth-login`, {
    method: 'POST',
    headers: AUTH_HEADERS,
    body: JSON.stringify({
      first_name: first.toLowerCase(),
      last_name: last.toLowerCase(),
      password,
    }),
  });
  const result = await res.json() as LoginResult;
  if (!res.ok) throw new Error(result.data?.error ?? result.error ?? 'Login failed. Please try again.');
  return result;
}

export async function setEmployeePassword(
  homebaseId: number,
  fullName: string,
  password: string,
): Promise<void> {
  const res = await fetch(`${PROXY}/set-password`, {
    method: 'POST',
    headers: AUTH_HEADERS,
    body: JSON.stringify({
      homebase_id: String(homebaseId),
      password,
      name: fullName,
      session_token: sessionToken(),
    }),
  });
  const data = await res.json() as { error?: string };
  if (!res.ok) throw new Error(data.error ?? 'Could not save password. Please try again.');
}

export async function clearStudentPassword(homebaseId: number): Promise<void> {
  await adminProfile(homebaseId, { clear_password: true }, 'Failed to reset password');
}

export async function exportStudents(month: number, year: number): Promise<Blob> {
  const res = await fetch(`${PROXY}/export-hours?month=${month}&year=${year}`, { headers: AUTH_HEADERS });
  if (!res.ok) throw new Error('Export failed');
  return res.blob();
}

export async function validateCachedEmployee(employeeId: number): Promise<boolean> {
  const { data } = await supabase
    .from('profiles')
    .select('homebase_id')
    .eq('homebase_id', employeeId)
    .single();
  return !!data;
}

// ── Timeclock types ───────────────────────────────────────────────────────────

export interface TimeclockStudent {
  homebase_id: number;
  name: string;
}

export interface ActiveBreak {
  id: string;
  break_start: string;
}

export interface ActiveSession {
  id: string;
  clock_in: string;
  activeBreak: ActiveBreak | null;
}

// ── Timeclock API ─────────────────────────────────────────────────────────────

export async function getStudentByPin(pin: string): Promise<TimeclockStudent | null> {
  const res = await fetch(`${PROXY}/verify-pin`, {
    method: 'POST',
    headers: AUTH_HEADERS,
    body: JSON.stringify({ pin }),
  });
  if (!res.ok) return null;
  const data = await res.json() as { student: TimeclockStudent | null };
  return data.student;
}

export async function getActiveSession(homebaseId: number): Promise<ActiveSession | null> {
  const { data, error } = await supabase
    .from('timeclock_entries')
    .select('id, clock_in, timeclock_breaks(id, break_start, break_end)')
    .eq('homebase_id', homebaseId)
    .is('clock_out', null)
    .order('clock_in', { ascending: false })
    .limit(1)
    .maybeSingle();

  if (error) throw new Error('Failed to fetch session');
  if (!data) return null;

  const entry = data as {
    id: string;
    clock_in: string;
    timeclock_breaks: Array<{ id: string; break_start: string; break_end: string | null }>;
  };

  const openBreak = entry.timeclock_breaks.find(b => !b.break_end) ?? null;

  return {
    id: entry.id,
    clock_in: entry.clock_in,
    activeBreak: openBreak ? { id: openBreak.id, break_start: openBreak.break_start } : null,
  };
}

const PUNCH_PHOTOS_BUCKET = 'punch-photos';

export async function uploadPunchPhoto(homebaseId: number, photo: Blob): Promise<string | null> {
  const path = `${homebaseId}/${Date.now()}.jpg`;
  const { error } = await supabase.storage
    .from(PUNCH_PHOTOS_BUCKET)
    .upload(path, photo, { contentType: 'image/jpeg' });
  if (error) return null;
  return path;
}

export interface PunchPhotos {
  clock_in_photo_path: string | null;
  clock_out_photo_path: string | null;
  timeclock_breaks: Array<{ break_start_photo_path: string | null; break_end_photo_path: string | null }>;
}

export async function fetchPunchPhotos(homebaseId: number, clockIn: string): Promise<PunchPhotos | null> {
  const { data, error } = await supabase
    .from('timeclock_entries')
    .select('clock_in_photo_path, clock_out_photo_path, timeclock_breaks(break_start_photo_path, break_end_photo_path)')
    .eq('homebase_id', homebaseId)
    .eq('clock_in', clockIn)
    .maybeSingle();
  if (error || !data) return null;
  return data as unknown as PunchPhotos;
}

export async function getPunchPhotoUrl(path: string): Promise<string | null> {
  const { data, error } = await supabase.storage
    .from(PUNCH_PHOTOS_BUCKET)
    .createSignedUrl(path, 3600);
  if (error) return null;
  return data?.signedUrl ?? null;
}

export async function clockIn(homebaseId: number, photoPath: string | null): Promise<void> {
  const { error } = await supabase
    .from('timeclock_entries')
    .insert({ homebase_id: homebaseId, clock_in_photo_path: photoPath });
  if (error) throw new Error('Failed to clock in');
}

export async function clockOut(entryId: string, photoPath: string | null): Promise<void> {
  const { error } = await supabase
    .from('timeclock_entries')
    .update({ clock_out: new Date().toISOString(), clock_out_photo_path: photoPath })
    .eq('id', entryId);
  if (error) throw new Error('Failed to clock out');
}

export async function startBreak(entryId: string, photoPath: string | null): Promise<void> {
  const { error } = await supabase
    .from('timeclock_breaks')
    .insert({ entry_id: entryId, break_start_photo_path: photoPath });
  if (error) throw new Error('Failed to start break');
}

export async function endBreak(breakId: string, photoPath: string | null): Promise<void> {
  const { error } = await supabase
    .from('timeclock_breaks')
    .update({ break_end: new Date().toISOString(), break_end_photo_path: photoPath })
    .eq('id', breakId);
  if (error) throw new Error('Failed to end break');
}

export async function setStudentPin(homebaseId: number, pin: string): Promise<void> {
  const res = await fetch(`${PROXY}/set-pin`, {
    method: 'POST',
    headers: AUTH_HEADERS,
    body: JSON.stringify({ homebase_id: homebaseId, pin, session_token: sessionToken() }),
  });
  const data = await res.json() as { error?: string };
  if (!res.ok) throw new Error(data.error ?? 'Failed to set PIN');
}

export async function studentHasPin(homebaseId: number): Promise<boolean> {
  const { data } = await supabase
    .from('profiles')
    .select('has_pin')
    .eq('homebase_id', homebaseId)
    .maybeSingle();
  return !!(data as { has_pin: boolean | null } | null)?.has_pin;
}

export async function changeStudentPin(homebaseId: number, currentPin: string, newPin: string): Promise<void> {
  const res = await fetch(`${PROXY}/change-pin`, {
    method: 'POST',
    headers: AUTH_HEADERS,
    body: JSON.stringify({
      homebase_id: homebaseId,
      current_pin: currentPin,
      new_pin: newPin,
      session_token: sessionToken(),
    }),
  });
  const data = await res.json() as { error?: string };
  if (!res.ok) throw new Error(data.error ?? 'Failed to change PIN');
}

export async function updateStudentName(homebaseId: number, name: string): Promise<void> {
  await adminProfile(homebaseId, { name }, 'Failed to update name');
}

export async function removeStudent(homebaseId: number): Promise<void> {
  await adminProfile(homebaseId, { is_active: false }, 'Failed to remove student');
}

export async function updateTimeclockEntry(
  homebaseId: number,
  originalClockIn: string,
  updates: { clock_in?: string; clock_out?: string | null }
): Promise<void> {
  const { error } = await supabase
    .from('timeclock_entries')
    .update(updates)
    .eq('homebase_id', homebaseId)
    .eq('clock_in', originalClockIn);
  if (error) throw new Error('Failed to update timeclock entry');
}

export interface TimeclockEntryDetail {
  id: string;
  clock_in: string;
  clock_out: string | null;
  break_id: string | null;
  break_start: string | null;
  break_end: string | null;
}

export async function fetchTimeclockEntryDetail(
  homebaseId: number,
  clockIn: string
): Promise<TimeclockEntryDetail | null> {
  const { data, error } = await supabase
    .from('timeclock_entries')
    .select('id, clock_in, clock_out, timeclock_breaks(id, break_start, break_end)')
    .eq('homebase_id', homebaseId)
    .eq('clock_in', clockIn)
    .order('clock_in', { ascending: false })
    .limit(1)
    .maybeSingle();
  if (error || !data) return null;
  const entry = data as {
    id: string;
    clock_in: string;
    clock_out: string | null;
    timeclock_breaks: Array<{ id: string; break_start: string; break_end: string | null }>;
  };
  const brk = [...entry.timeclock_breaks].sort((a, b) => a.break_start.localeCompare(b.break_start))[0] ?? null;
  return {
    id: entry.id,
    clock_in: entry.clock_in,
    clock_out: entry.clock_out,
    break_id: brk?.id ?? null,
    break_start: brk?.break_start ?? null,
    break_end: brk?.break_end ?? null,
  };
}

export async function updateTimeclockEntryById(
  entryId: string,
  updates: { clock_in?: string; clock_out?: string | null }
): Promise<void> {
  const { error } = await supabase
    .from('timeclock_entries')
    .update(updates)
    .eq('id', entryId);
  if (error) throw new Error('Failed to update timeclock entry');
}

// Create or update the break for an entry. Clearing a break (empty values) is
// not supported — the breaks table has no delete policy and break_start is NOT NULL.
export async function upsertTimeclockBreak(
  entryId: string,
  breakId: string | null,
  breakStart: string | null,
  breakEnd: string | null
): Promise<void> {
  if (!breakStart || !breakEnd) return;
  if (breakId) {
    const { error } = await supabase
      .from('timeclock_breaks')
      .update({ break_start: breakStart, break_end: breakEnd })
      .eq('id', breakId);
    if (error) throw new Error('Failed to update break');
  } else {
    const { error } = await supabase
      .from('timeclock_breaks')
      .insert({ entry_id: entryId, break_start: breakStart, break_end: breakEnd });
    if (error) throw new Error('Failed to add break');
  }
}

export async function addTimeclockEntry(params: {
  homebase_id: number;
  date: string;
  clock_in: string;
  clock_out: string;
  break_start?: string | null;
  break_end?: string | null;
}): Promise<void> {
  const { data, error } = await supabase
    .from('timeclock_entries')
    .insert({
      homebase_id: params.homebase_id,
      date: params.date,
      clock_in: params.clock_in,
      clock_out: params.clock_out,
    })
    .select('id')
    .single();
  if (error || !data) throw new Error('Failed to add timeclock entry');

  if (params.break_start && params.break_end) {
    const { error: breakError } = await supabase
      .from('timeclock_breaks')
      .insert({
        entry_id: (data as { id: string }).id,
        break_start: params.break_start,
        break_end: params.break_end,
      });
    if (breakError) throw new Error('Failed to add break');
  }
}

export async function fetchAllGrades(): Promise<Record<number, GradeEntry[]>> {
  const { data, error } = await supabase
    .from('grades')
    .select('id, homebase_id, date, project, category, score, notes, grade_type')
    .eq('is_active', true)
    .order('date', { ascending: false });
  if (error) throw new Error('Failed to load grades');
  const result: Record<number, GradeEntry[]> = {};
  for (const row of (data ?? []) as Array<{ homebase_id: number } & GradeEntry>) {
    if (!result[row.homebase_id]) result[row.homebase_id] = [];
    result[row.homebase_id].push({ id: row.id, date: row.date, project: row.project, category: row.category, score: row.score, notes: row.notes, grade_type: row.grade_type });
  }
  return result;
}

// ── Compare view ──────────────────────────────────────────────────────────────

export interface CompareRow {
  homebase_id: number;
  name: string;
  date: string;
  internal_hours: number;
  external_hours: number;
  diff: number;
}

export async function fetchCompareData(): Promise<CompareRow[]> {
  const [{ data: tcData, error: tcError }, { data: hrData, error: hrError }, { data: profileData }] = await Promise.all([
    supabase
      .from('timeclock_status')
      .select('homebase_id, name, date, worked_hours'),
    supabase
      .from('hours')
      .select('homebase_id, date, hours')
      .eq('type_id', 1),
    supabase
      .from('profiles_view')
      .select('homebase_id, name')
      .eq('role_id', 1),
  ]);

  if (tcError) throw new Error('Failed to load timeclock data');
  if (hrError) throw new Error('Failed to load hours data');

  type TcRow = { homebase_id: number; name: string; date: string; worked_hours: number | null };
  type HrRow = { homebase_id: number; date: string; hours: number };

  const nameMap = new Map<number, string>();
  for (const p of (profileData ?? []) as Array<{ homebase_id: number; name: string }>) {
    nameMap.set(p.homebase_id, p.name);
  }
  for (const row of (tcData ?? []) as TcRow[]) {
    if (!nameMap.has(row.homebase_id)) nameMap.set(row.homebase_id, row.name);
  }

  const tcMap = new Map<string, number>();
  for (const row of (tcData ?? []) as TcRow[]) {
    const key = `${row.homebase_id}|${row.date}`;
    tcMap.set(key, (tcMap.get(key) ?? 0) + (row.worked_hours ?? 0));
  }

  const hrMap = new Map<string, number>();
  const hrIds = new Set<string>();
  for (const row of (hrData ?? []) as HrRow[]) {
    const key = `${row.homebase_id}|${row.date.split('T')[0]}`;
    hrMap.set(key, (hrMap.get(key) ?? 0) + (row.hours ?? 0));
    hrIds.add(key);
  }

  const today = new Date().toISOString().split('T')[0];
  const allKeys = new Set([...tcMap.keys(), ...hrIds]);
  const rows: CompareRow[] = [];

  for (const key of allKeys) {
    const [id_str, date] = key.split('|');
    if (date === today) continue;
    const internal = tcMap.get(key) ?? 0;
    if (internal === 0) continue;
    const homebase_id = parseInt(id_str);
    const external = hrMap.get(key) ?? 0;
    const name = nameMap.get(homebase_id) ?? `Employee ${homebase_id}`;
    rows.push({
      homebase_id,
      name,
      date,
      internal_hours: Math.round(internal * 100) / 100,
      external_hours: Math.round(external * 100) / 100,
      diff: Math.round((internal - external) * 100) / 100,
    });
  }

  return rows.sort((a, b) => a.name.localeCompare(b.name) || a.date.localeCompare(b.date));
}

// ── Needs Review (auto-closed timeclock entries) ──────────────────────────

export interface NeedsReviewBreak {
  id: string;
  break_start: string;
  break_end: string | null;
  auto_closed: boolean;
}

export interface NeedsReviewEntry {
  id: string;
  homebase_id: number;
  student_name: string;
  date: string;
  clock_in: string;
  clock_out: string | null;
  hours_worked: number | null;
  // The shift itself was auto-closed (student never clocked out).
  auto_closed: boolean;
  breaks: NeedsReviewBreak[];
}

type NeedsReviewRow = {
  id: string;
  homebase_id: number;
  date: string;
  clock_in: string;
  clock_out: string | null;
  hours_worked: number | null;
  auto_closed: boolean;
  timeclock_breaks: NeedsReviewBreak[] | null;
};

const NEEDS_REVIEW_SELECT =
  'id, homebase_id, date, clock_in, clock_out, hours_worked, auto_closed, timeclock_breaks(id, break_start, break_end, auto_closed)';

// Entries a nightly job had to fix up. Two independent things get flagged:
// the shift (no clock out) and the break (no break end), so an entry lands
// here when either its own auto_closed is set or one of its breaks' is.
export async function fetchNeedsReviewEntries(): Promise<NeedsReviewEntry[]> {
  const { data: flaggedBreaks, error: flaggedBreakError } = await supabase
    .from('timeclock_breaks')
    .select('entry_id')
    .eq('auto_closed', true);
  if (flaggedBreakError) throw new Error('Failed to load entries needing review');

  const breakEntryIds = [
    ...new Set(((flaggedBreaks ?? []) as Array<{ entry_id: string }>).map(b => b.entry_id)),
  ];

  const [{ data: autoClosedRows, error: entryError }, { data: breakParentRows, error: parentError }] =
    await Promise.all([
      supabase.from('timeclock_entries').select(NEEDS_REVIEW_SELECT).eq('auto_closed', true),
      breakEntryIds.length > 0
        ? supabase.from('timeclock_entries').select(NEEDS_REVIEW_SELECT).in('id', breakEntryIds)
        : Promise.resolve({ data: [] as unknown[], error: null }),
    ]);
  if (entryError || parentError) throw new Error('Failed to load entries needing review');

  // An entry flagged on both counts comes back from both queries — key by id.
  const rows = new Map<string, NeedsReviewRow>();
  for (const row of [
    ...((autoClosedRows ?? []) as unknown as NeedsReviewRow[]),
    ...((breakParentRows ?? []) as unknown as NeedsReviewRow[]),
  ]) {
    rows.set(row.id, row);
  }
  if (rows.size === 0) return [];

  const names = new Map<number, string>();
  const { data: profileRows } = await supabase
    .from('profiles_view')
    .select('homebase_id, name')
    .in('homebase_id', [...new Set([...rows.values()].map(r => r.homebase_id))]);
  for (const p of (profileRows ?? []) as Array<{ homebase_id: number; name: string }>) {
    names.set(p.homebase_id, p.name);
  }

  return [...rows.values()]
    .map(row => ({
      id: row.id,
      homebase_id: row.homebase_id,
      student_name: names.get(row.homebase_id) ?? `Student ${row.homebase_id}`,
      date: String(row.date).slice(0, 10),
      clock_in: row.clock_in,
      clock_out: row.clock_out,
      hours_worked: row.hours_worked,
      auto_closed: row.auto_closed,
      breaks: [...(row.timeclock_breaks ?? [])].sort((a, b) =>
        a.break_start.localeCompare(b.break_start)
      ),
    }))
    .sort((a, b) => b.date.localeCompare(a.date) || a.student_name.localeCompare(b.student_name));
}

// Clearing the flags is what "reviewed" means — the entry and its breaks drop
// out of the Needs Review tab. Only auto_closed is touched, so the
// hours-recalculation triggers (which watch clock_in / clock_out) stay quiet.
export async function clearAutoClosedFlags(entryId: string): Promise<void> {
  const { error } = await supabase
    .from('timeclock_entries')
    .update({ auto_closed: false })
    .eq('id', entryId);
  if (error) throw new Error('Failed to clear the auto-fixed flag');

  const { error: breakError } = await supabase
    .from('timeclock_breaks')
    .update({ auto_closed: false })
    .eq('entry_id', entryId)
    .eq('auto_closed', true);
  if (breakError) throw new Error('Failed to clear the auto-fixed flag');
}

export function subscribeToTimeclock(onChanged: () => void) {
  return supabase
    .channel('timeclock-watch')
    .on('postgres_changes', { event: '*', schema: 'public', table: 'timeclock_entries' }, onChanged)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'timeclock_breaks' }, onChanged)
    .subscribe();
}

// ── Needs Attention items ─────────────────────────────────────────────────

export type NeedsAttentionType =
  | 'no_clock_in'
  | 'no_clock_out'
  | 'no_break_end'
  | 'no_timepunch_image'
  | 'timepunch_image_mismatch';

export interface NeedsAttentionRecord {
  id: string;
  homebase_id: number;
  student_name: string;
  date: string;
  type: NeedsAttentionType;
  is_resolved: boolean;
  description: string | null;
  created_at: string;
  resolved_at: string | null;
}

export async function fetchNeedsAttentionItems(): Promise<NeedsAttentionRecord[]> {
  const { data, error } = await supabase
    .from('needs_attention_items')
    .select('id, homebase_id, student_name, date, type, is_resolved, description, created_at, resolved_at')
    .order('date', { ascending: false });
  if (error) throw new Error('Failed to load needs attention items');
  return (data ?? []) as NeedsAttentionRecord[];
}

export async function createNeedsAttentionItem(payload: {
  homebase_id: number;
  student_name: string;
  date: string;
  type: NeedsAttentionType;
  description?: string | null;
}): Promise<void> {
  const { error } = await supabase
    .from('needs_attention_items')
    .insert({ ...payload, description: payload.description ?? null });
  if (error) throw new Error('Failed to create needs attention item');
}

export async function updateNeedsAttentionItem(
  id: string,
  updates: Partial<{ type: NeedsAttentionType; description: string | null; is_resolved: boolean }>
): Promise<void> {
  const body: typeof updates & { resolved_at?: string | null } = { ...updates };
  if ('is_resolved' in updates) {
    body.resolved_at = updates.is_resolved ? new Date().toISOString() : null;
  }
  const { error } = await supabase
    .from('needs_attention_items')
    .update(body)
    .eq('id', id);
  if (error) throw new Error('Failed to update needs attention item');
}

export async function deleteNeedsAttentionItem(id: string): Promise<void> {
  const { error } = await supabase
    .from('needs_attention_items')
    .delete()
    .eq('id', id);
  if (error) throw new Error('Failed to delete needs attention item');
}

export type AuditAction =
  | 'login' | 'logout'
  | 'grade_update'
  | 'grade_remove'
  | 'de_hours_edit'
  | 'de_hours_remove'
  | 'timeclock_edit'
  | 'timeclock_add'
  | 'timeclock_reviewed'
  | 'role_change'
  | 'pin_reset' | 'password_reset' | 'password_clear'
  | 'student_removed' | 'student_reactivated' | 'student_purged'
  | 'needs_attention_resolved' | 'needs_attention_resolve_all'
  | 'view_as_student';

export interface AuditLogRecord {
  id: string;
  actor_id: number | null;
  actor_name: string | null;
  action: AuditAction;
  target_id: string | null;
  target_name: string | null;
  description: string | null;
  metadata: Record<string, unknown> | null;
  created_at: string;
}

export async function fetchAuditLog(limit = 200): Promise<AuditLogRecord[]> {
  const { data, error } = await supabase
    .from('audit_log')
    .select('id, actor_id, actor_name, action, target_id, target_name, description, metadata, created_at')
    .order('created_at', { ascending: false })
    .limit(limit);
  if (error) throw new Error('Failed to load audit log');
  return (data ?? []) as AuditLogRecord[];
}

export async function logAuditEvent(entry: {
  actor_id: number | null;
  actor_name: string | null;
  action: AuditAction;
  target_id?: string | number | null;
  target_name?: string | null;
  description?: string | null;
  metadata?: Record<string, unknown> | null;
}): Promise<void> {
  const { error } = await supabase.from('audit_log').insert({
    actor_id: entry.actor_id,
    actor_name: entry.actor_name,
    action: entry.action,
    target_id: entry.target_id != null ? String(entry.target_id) : null,
    target_name: entry.target_name ?? null,
    description: entry.description ?? null,
    metadata: entry.metadata ?? null,
  });
  if (error) throw new Error('Failed to write audit log entry');
}
