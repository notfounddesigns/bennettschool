# Bennett School — iOS app

Native SwiftUI app for iPhone and iPad. It talks to the same Supabase project
as the web portal and has no third-party dependencies.

## What is in it

| Area | Who uses it | Status |
|---|---|---|
| Sign in, first-time password, optional Face ID / Touch ID sign-in | Everyone | Built |
| Student dashboard: total hours, graduation progress and projected finish, this month, hours list, exam grades, WS grades, change PIN | Students | Built |
| Timeclock kiosk: manager unlock, PIN pad, clock in/out, breaks, punch photo (saved for managers, never shown to the student) | Shared iPad | Built |
| Management dashboard: roster with clock status, filters, sorting and absence flags; student detail (timeclock, DE hours, grades) beside the roster on iPad; Needs Review with mark-reviewed; activity log; view as student, set PIN, reset password | Managers | Built |
| Management dashboard: add and edit timeclock entries, add/edit/delete DE hours and grades, punch photos for each shift | Managers | Built |
| Management dashboard: add a student, edit a student's name and role, remove a student from the roster; monthly attendance export; needs-attention items with resolve and resolve all | Managers | Built |
| Management dashboard: live updates to clock status, hours and Needs Review while the app is open | Managers | Built |
| Management dashboard: compare view | Managers | Not planned |

The installation and user guide for students and staff is `public/guide.html`,
served at `https://dashboard.bscdecatur.com/guide.html`. Update it when a
screen or a label changes.

## Running it

1. Open `BennettSchool.xcodeproj` in Xcode 26 or later.
2. The signing team and bundle identifier (`com.bscdecatur.portal`) are already set in the project.
3. Run on a simulator or device. The simulator has no camera, so punches are saved without a photo there.

Minimum OS is iOS / iPadOS 17.

## Layout

```
BennettSchool/
  App/        entry point, session state, theme (colours, motion, chips), toasts
  Core/       config, models, Supabase client, API calls, Keychain, formatting
  Features/
    Auth/     sign in, set password
    Student/  dashboard, hours and grades lists, change PIN
    Kiosk/    kiosk state machine, views, camera
    Management/ roster, student detail, needs review, activity log
```

`Core/API.swift` mirrors the web app's `src/lib/api.ts` function for function.
When a query or edge function changes on the web, change it here too.

## Kiosk setup

Tap **Use this device as the timeclock kiosk** on the sign-in screen (or
**Start Timeclock Kiosk** in the manager's account menu). The device stays in kiosk
mode across launches until a manager locks it and taps **Exit kiosk mode**.

Once a manager has unlocked the kiosk, **Lock kiosk** and **Exit kiosk mode**
each ask for a manager's name and password. Any manager's will do, and the
check needs a network connection. On a device no manager has ever unlocked,
**Exit kiosk mode** needs no password, so someone who opened the kiosk by
mistake can back out.

To stop students leaving the app, turn on Guided Access on the iPad
(Settings → Accessibility → Guided Access), or use Single App Mode if the iPad
is managed.

## Screenshots in CI

The `iOS build` workflow builds the app on every pull request and on `main`.
Screenshots are off by default. To capture every screen on an iPhone and an
iPad simulator, run **iOS build** from the Actions tab and tick **Capture
screenshots**; they are uploaded as the `ios-screenshots` artifact
(`scripts/screenshots.sh`). Screens are shown with made-up sample data from
`Core/PreviewSupport.swift`; that mode is debug-only and makes no network calls.

## TestFlight

The `iOS TestFlight` workflow (`.github/workflows/ios-testflight.yml`) archives
the app on a macOS runner, signs it and uploads it to App Store Connect. Run it
by hand from the repository's **Actions** tab. No Mac is needed.

One-time setup:

1. Register the bundle identifier `com.bscdecatur.portal` in the Apple developer
   portal and create an app record for it in App Store Connect.
2. In App Store Connect, under **Users and Access → Integrations → App Store
   Connect API**, create a Team key with the Admin role and download its `.p8` file.
3. Add three repository secrets under **Settings → Secrets and variables → Actions**:
   `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_PRIVATE_KEY` (the full contents of the
   `.p8` file).

Each run uses the workflow run number as the build number. Raise
`MARKETING_VERSION` in the project when you start a new version.

## What is left

**Not yet checked on a real device**

- Saving, editing and deleting records
- Adding, editing and removing a student
- Exporting a month and sharing or saving the file
- Needs-attention items: loading, filtering, resolving one and resolving all
- Live updates: the roster changing when someone punches on the kiosk, and reconnecting after the app has been in the background
- Punch photos loading for a shift
- The Face ID / Touch ID prompt and sign-in
- Roster tile filtering, the sort menu and swipe actions
- Kiosk sound and haptic
- Locking and exiting the kiosk with a manager's password

**Backend**

- The account lock-down is applied (2026-12-31). Password, PIN and student
  changes need the server session the app gets at sign-in, and the
  publishable key can no longer read password or PIN hashes or write to
  `profiles`. Manager actions (add, rename, change role, remove, reset
  password) have not been tried against the live backend with a real manager
  sign-in since.
- Hours, grades, timeclock entries, punch photos, the activity log and the
  export are still open to anyone holding the publishable key. See "Before
  release".

## Before release

- App Store submission: the listing text, privacy answers, review notes and
  screenshot plan are in `AppStore.md`. The privacy policy, support page and
  user guide are live, and the review account exists. What is left is
  entering it all in App Store Connect and asking for unlisted distribution.
- Screenshots: `scripts/screenshots.sh` captures every screen on an iPhone,
  a 13-inch iPad and the iPhone Duo's outer display. The Duo's inner display
  cannot be captured from the command line and nobody has looked at the app
  on it yet. Apple requires Duo screenshots from April 2027.
- Both workflows build with Xcode 27 and the iOS 27 SDK, which Apple requires
  from April 2027.
- The app icon is the school's 1024×1024 monogram artwork, with no
  transparency, as the App Store requires.
- Sign-in now issues a server session, and passwords, PINs and student
  accounts are changed only through functions that check it. The data tables
  (hours, grades, timeclock, needs-attention, activity log) are still read
  and written with the publishable key alone, and which screens a user sees
  is still decided in the app. Putting those tables behind per-user rules is
  the main backend change left before public distribution.
