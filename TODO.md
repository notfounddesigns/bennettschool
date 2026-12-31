# TODO

## New Features

- [ ] Click outside to close modals

- [ ] Create a plan to redo the BSC website (https://www.bscdecatur.com/) from scratch
  - It is currently built with a site builder and hosted there (which one is not known yet)
  - Goal: build it from scratch in this repo and host it from here, so everything runs from this repo
  - The site accepts payments, so the plan has to cover how those are handled
  - [ ] Find out which site builder and payment provider it uses, and what the site contains (pages, forms, payments)

- [ ] Punch photos: face check, and no photo icon where there is no photo
  - [ ] Do not show the icon to view a punch photo when no photo exists for that time punch (Web & iOS)
  - [ ] Submit each captured time punch photo to an Edge function that runs a face detection algorithm on it
    - Face detected: do nothing for now. Future: run facial recognition to ensure the user matches
    - Face not detected: insert a "Needs Review" item saying a time punch photo was captured with no face detected

- [ ] Create TODO items for system cutover (Homebase -> Internal Timeclock System)
  - [ ] Shooting for July 1 "system cutover"
  - [ ] All students will ONLY clock in/out & start/end break with internal timeclock system
  - [ ] Remove any/all API calls to Homebase and any functions/triggers that pull in hours from the Homebase API
  - [ ] Decide how to store / reference existing Homebase hours along with new / ongoing hours calculated by internal Timeclock system

---

## UI / UI

---

## Incomplete Features

- [ ] Need some protection logic around time punches
  - [ ] Need a lower limit and upper limit for time punches, i.e. if a user attempts to record a time punch before 7a or after 7p it is flagged for "Needs Attention". For now, the time punch is still allowed

- [ ] Record retention (see "Record retention" in `README.md`)
  - [ ] Confirm the retention period with Brittanie (set to 90 days for now) and that deleting a former student's hours after it is allowed
  - [ ] Apply `src/sql/20261231180100_schedule_record_retention.sql` to turn the nightly removal on. Until then nothing is deleted

- [ ] Lock down the rest of the data to signed-in users: hours, grades, timeclock entries, punch photos, the activity log and the exports are still open to the public key (on hold)

---

## Bugs

- [ ] Non-unique "match" update — `updateTimeclockEntry` in `src/lib/api.ts` matches on (homebase_id, clock_in), which is not a unique key. Nothing calls it any more (edits go through `updateTimeclockEntryById`), so delete it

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
