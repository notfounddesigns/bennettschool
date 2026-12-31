# TODO

## New Features

- [ ] Click outside to close modals

- [ ] Rebuild the BSC website (https://www.bscdecatur.com/) in this repo. Plan: `website/PLAN.md`
  - [ ] Inventory: copy text and images into the repo; get form settings and past enrollment-fee orders from Squarespace
  - [ ] Confirm DNS access for `bscdecatur.com` with Brittanie
  - [ ] Design: two or three directions for the Home page, Brittanie picks one
  - [ ] Build the pages on a preview address
  - [ ] Website tab in the portal so Brittanie can edit prices, hours, FAQs, staff, testimonials and an announcement
  - [ ] Enrollment fee payment with Stripe, behind a replaceable provider module
  - [ ] Inquiry form that emails the school (needs an email service)
  - [ ] Review, launch on `www.bscdecatur.com`, then cancel Squarespace

- [ ] Punch photo face check: built but switched off (see "Punch photo face check" in `README.md`)
  - [ ] Fix what the kiosk camera sees. About three in four existing photos show the ceiling, a chin, a hand or a covered lens instead of a face. Tilt or raise the tablet, or show a camera preview on the kiosk before the punch
  - [ ] The kiosk squeezes the camera image into 320x240 whatever its shape (`_capturePunchPhoto` in `src/components/timeclock.ts`), which distorts faces. Crop to 4:3 instead
  - [ ] Score a new sample of photos, then switch the check on
  - [ ] The detector misses faces photographed steeply from below. If that is still a problem once the camera is fixed, use a stronger detector
  - [ ] Future: face recognition, to check the photo matches the student

- [ ] Create TODO items for system cutover (Homebase -> Internal Timeclock System)
  - [ ] Shooting for July 1 "system cutover"
  - [ ] All students will ONLY clock in/out & start/end break with internal timeclock system
  - [ ] Remove any/all API calls to Homebase and any functions/triggers that pull in hours from the Homebase API
  - [ ] Decide how to store / reference existing Homebase hours along with new / ongoing hours calculated by internal Timeclock system

---

## UI / UI

---

## Incomplete Features

- [ ] Refuse trivial PINs
  - [ ] Setting or changing a PIN should refuse ones like `000000`, `123456` or six of the same digit (set-pin and change-pin edge functions, Web & iOS messages)
  - [ ] Find the students whose current PIN is that weak and ask them to change it. At least one active student uses `000000`

- [ ] Need some protection logic around time punches
  - [ ] Need a lower limit and upper limit for time punches, i.e. if a user attempts to record a time punch before 7a or after 7p it is flagged for "Needs Attention". For now, the time punch is still allowed

- [ ] Record retention (see "Record retention" in `README.md`)
  - [ ] Confirm the retention period with Brittanie (set to 90 days for now) and that deleting a former student's hours after it is allowed
  - [ ] Apply `src/sql/20261231180100_schedule_record_retention.sql` to turn the nightly removal on. Until then nothing is deleted

- [ ] Lock down the rest of the data to signed-in users: hours, grades, timeclock entries, punch photos, the activity log and the exports are still open to the public key (on hold)

---

## Bugs

The four below were recorded on the `vue-only` branch against the current web portal and have not been re-checked.

- [ ] **Edit Timepunch DE field always opens empty** — The per-day DE lookup that should prefill it (`deHours` in `createMgmtStore`) is never populated, so `deTotal` is always 0. Any value typed is saved as a brand-new DE row for the full amount instead of an adjustment, so editing a punch on a day that already has DE hours double-counts them. (`src/components/mgmt.ts` — `deHours`, `submitEditTimepunch`)

- [ ] **Student dashboard counts soft-deleted DE hours** — `fetchStudentDashboard` reads `de_hours` without `.eq('is_active', true)`, so DE entries an admin removed still appear in the student's Hours table and This Month DE total. The admin views do filter on `is_active`. (`src/lib/api.ts` — `fetchStudentDashboard`)

- [ ] **Timeclock history silently capped at 1,000 rows** — `fetchCurrentStudents` selects all of `timeclock_status` with no date bound or paging, and PostgREST returns at most 1,000 rows. As history grows, older punches drop out of the student drawer's Timeclock tab, and eventually today's entries could too, which would break the status pills and Prev Day Hrs. Bound by date or page the query. (`src/lib/api.ts` — `fetchCurrentStudents`)

- [ ] **Saving any entry closes the student drawer** — Every add/edit dialog calls `mgmt.load()` on success, and `load()` resets `selectedStudent` to null, so the admin is kicked out of the student they were working in after each save. Refresh in place instead, as the DE/grade deletes already do. (`src/components/mgmt.ts` — `load`, `addEntryModalData`)

---

## Refactor / Code Quality

- [ ] Finish the web Vue refactor (branch `vue-only`, plan in its `REFACTOR.md`)
  - [ ] Bring the branch up to date with `main`: it is 38 commits behind and has none of the sign-in session changes, so account changes made from it are refused by the live backend
  - [ ] Is the current test suite solid enough that once the code refactor is finished a successful test pass should mean everything is working? Not yet: see the notes below
    - 113 tests pass (dashboard 83, timeclock 30). They cover the stores, API helpers, router guards, the login view, the Needs Review tab and the PIN pad
    - Dashboard line coverage is about 41%. Every add/edit dialog, the student drawer, the activity log tab and the manager view are at or near 0% of functions
    - All network calls are mocked, so nothing checks the app against the real database or edge functions, and nothing runs in a real browser
    - [ ] Add component tests for the dialogs and the student drawer
    - [ ] Add a small browser (end-to-end) suite for the main paths: sign in, set password, student dashboard, add/edit a punch, grades, export, kiosk punch

- [ ] Find areas in the codebase that can be refactored for code quality, maintainability, or performance related reasons
  - [ ] Can `index.html` be split into smaller components?
  - [ ] Can any of the `component` or `lib` `*.ts` files be split into smaller modules?
  - [ ] Analyze `api.ts`, do any of the API calls to the DB need to be refactore for performance or maintainability?

---

## DB Changes

- [ ] Replace usage of "homebase_id" with "student_id"
