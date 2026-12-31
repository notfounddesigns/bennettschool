# Bennett Cosmetology School — Student Portal

A web app that serves as the student and staff portal for Bennett Cosmetology School (BSC). It authenticates employees via [HomeBase](https://joinhomebase.com/) and surfaces hour-tracking and grade data stored in [Supabase](https://supabase.com/).

## Overview

| Screen | Who sees it | What it does |
|---|---|---|
| Login | Everyone | Sign in with full name + password |
| Set Password | First-time users | Required password setup on first login |
| Student Dashboard | Students | Hours stats, graduation progress, recent DE/in-person logs, grades |
| Management Dashboard | Managers | Full employee table with hours summary, DE entry, grade entry, HomeBase sync |

## Tech Stack

- **Vanilla HTML / CSS / JavaScript** — no build step, no framework, no bundler
- **Supabase JS SDK** (`@supabase/supabase-js@2`, loaded from CDN)
- **Supabase Edge Functions** — custom backend logic (auth, HomeBase proxy, sync)
- **Fonts** — DM Sans + DM Serif Display via Google Fonts

## Project Structure

```
index.html   — All HTML: screens, modals, topbar
styles.css   — All CSS: design tokens, layout, components
app.js       — All JS: auth, data fetching, rendering, helpers
favicon.ico
```

## Backend (Supabase)

### Database Tables

| Table | Description |
|---|---|
| `profiles` | Student profile: name, `homebase_id`, `total_hrs`, `hrs_to_graduate`, `percent_complete` |
| `hours` | Hour entries: `homebase_id`, `type_id` (1=in-person, 2=DE), `hours`, `date`, `module`, `platform`, `verified` |
| `de_log` | DE hours submitted via the management modal |

### Edge Functions

| Function | Method | Description |
|---|---|---|
| `auth-login` | POST | Validates name + password, returns the employee object and a session token |
| `auth-session` | POST | Returns the account behind a session token, or ends the session (`action: "logout"`) |
| `set-password` | POST | Sets your own password, or (manager) adds a student or resets a password |
| `set-pin` / `change-pin` | POST | Sets or changes a timeclock PIN: your own, or anyone's for a manager |
| `admin-profile` | POST | Manager only: rename a student, change their role, remove them, clear their password |
| `verify-pin` | POST | Kiosk: finds the student a 6-digit PIN belongs to. Students removed from the roster are refused |
| `purge-departed-students` | POST | Scheduled: deletes the records of students who left more than `retention_days` ago |
| `check-punch-photo` | POST | Looks for a face in a punch photo and adds a Needs Attention item when there is none. Called by the database, not by the apps. Switched off for now |
| `homebase` | GET | Proxy to HomeBase API (e.g. `?resource=employees`) |
| `sync-hours-by-date` | POST | Pulls timecards from HomeBase for a given date and inserts into `hours` |

### Auth Flow

1. User enters full name + password → `POST /auth-login`
2. If `result === 'first_time'` → redirect to Set Password screen
3. On successful login, the employee object and the session token are stored in `localStorage`
4. On reload, `auth-session` turns the token back into the account and role. The stored employee object is never trusted on its own.
5. Password, PIN and student-account changes send the token (`session_token`), and the function checks who is asking

The source for the functions above is in `supabase/functions/`. They are deployed to Supabase by hand from those files.

Both session migrations are applied to the live project (2026-12-31). `src/sql/20261231170000_session_tokens.sql` added the sessions table and `has_pin`. `src/sql/20261231170100_lock_profile_credentials.sql` made the token mandatory, hid `password_hash` and `pin_hash` from the publishable key, and stopped direct writes to `profiles`; the steps to undo it are at the top of that file.

### Test accounts

An account with the Test role (`roles.role_id = 99`) signs in and punches like a student but is left out of the roster (`profiles_view`), clock status (`timeclock_status`), the monthly export (`monthly_hours_view`), Needs Review and the nightly attendance check. A signed-in student's own totals come from `student_totals_view`, which includes Test accounts, so such an account still sees its own dashboard. The App Review account is one of these.

### Punch photo face check

Each punch that saves a photo can be checked for a face. When none is found,
a **No face in punch photo** item appears under Needs Attention for that
student and day. A photo with a face is left alone.

**It is switched off.** Two samples of existing kiosk photos (60 and 40) were
scored on 2026-12-31 and about three in four had no detectable face. Looking at ten of
them showed why: the tablet's camera points up, so most photos show the
ceiling, a chin, a hand or a covered lens. The detector also missed two
whole faces that were photographed steeply from below. Switched on today it
would flag most punches. Before turning it on, fix what the camera sees
(tilt or raise the tablet, or show students a preview), then score a new
sample.

- Turn on: `UPDATE public.settings SET value = 'on' WHERE key = 'photo_face_check';`
- Turn off: the same with `'off'`. It stops at once; no deploy needed.
- Strictness: `photo_face_min_score` in `settings` (8). Lower flags fewer photos.
- How it works: a database trigger on `timeclock_entries` and
  `timeclock_breaks` sends the photo's path to the `check-punch-photo`
  function after the punch is saved, so a failed check never blocks a punch.
  The function reads the photo from storage and runs a small detector
  (`pico.ts`, model in `public/models/facefinder`) inside the function. No
  photo is sent to another service. Test accounts are never flagged.
- Migration: `src/sql/20270101090000_punch_photo_face_check.sql`.

## Record retention

When a student is removed from the roster, `profiles.deactivated_at` records the date (a trigger keeps it; adding them back clears it). Once they have been gone longer than the retention period, their punch photos, hours, timeclock entries, grades, needs-attention items and account are deleted, and the removal is noted in the activity log.

- **The period** is the `retention_days` row in the `settings` table, currently `90`. To change it: `UPDATE public.settings SET value = '365' WHERE key = 'retention_days';`. Anything that is not a whole number of 30 or more turns removal off. The privacy policy (`public/privacy.html`, marked `RETENTION-DAYS`) states the number too, so change both.
- **The job** is the `purge-departed-students` edge function, which only runs with the key stored in `settings.purge_key`. Send `{"dry_run": true}` to see who is due without deleting anything.
- **The schedule** is `src/sql/20261231180100_schedule_record_retention.sql`. It is **not applied yet**, so nothing is deleted until it is. The first migration and the function are live (applied 2026-12-31).

## Screens & Logic

### Student Dashboard

Fetches from Supabase directly:
- `profiles` — totals and graduation progress
- `hours` — last 7 days of entries, split by `type_id` (1 = in-person, 2 = DE)

Displays:
- Stat cards: in-person hours, DE hours, total hours, hours remaining
- Graduation progress bar (color-coded: red < 65%, orange 65–79%, green ≥ 80%)
- Recent in-person log and DE log (sorted by date)
- Grades table (date, project, category, score/letter grade, notes)

### Management Dashboard

Fetches all `profiles` + nested `hours` from Supabase.

Actions available:
- **Enter DE Hours** — modal to log DE hours for a student (`de_log` table)
- **Enter Grades** — modal (TODO: `submitGrades` not yet implemented)
- **Sync Hours** — picks a date, calls `sync-hours-by-date` to pull HomeBase timecards

## Running Locally

Open `index.html` directly in a browser or use any static file server:

```bash
npx serve .
# or
python -m http.server 8080
```

No environment variables or build steps required — Supabase credentials are embedded in `app.js`.
