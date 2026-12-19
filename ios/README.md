# Bennett School — iOS app

Native SwiftUI app for iPhone and iPad. It talks to the same Supabase project
as the web portal and has no third-party dependencies.

## What is in it

| Area | Who uses it | Status |
|---|---|---|
| Sign in, first-time password | Everyone | Built |
| Student dashboard: total hours, graduation progress, this month, hours list, exam grades, WS grades, change PIN | Students | Built |
| Timeclock kiosk: manager unlock, PIN pad, clock in/out, breaks, punch photo | Shared iPad | Built |
| Management dashboard: roster with live clock status, student detail (timeclock, DE hours, grades), Needs Review with mark-reviewed, activity log, view as student, set PIN, reset password | Managers | Built |
| Management dashboard: add/edit/delete timeclock, DE and grade entries, punch photos, edit or remove a student, add a student, monthly export, live updates | Managers | Not built — use the web portal |

## Running it

1. Open `BennettSchool.xcodeproj` in Xcode 16 or later.
2. Select the `BennettSchool` target, open **Signing & Capabilities**, and pick your team.
3. Change the bundle identifier (`com.bscdecatur.portal`) if you want a different one.
4. Run on a simulator or device. The simulator has no camera, so punches are saved without a photo there.

Minimum OS is iOS / iPadOS 17.

## Layout

```
BennettSchool/
  App/        entry point, session state, theme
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
mode across launches until someone locks it and taps **Exit kiosk mode**.

To stop students leaving the app, turn on Guided Access on the iPad
(Settings → Accessibility → Guided Access), or use Single App Mode if the iPad
is managed.

## Screenshots in CI

The `iOS build` workflow builds the app and captures every screen on an iPhone
and an iPad simulator (`scripts/screenshots.sh`), uploading them as the
`ios-screenshots` artifact. Screens are shown with made-up sample data from
`Core/PreviewSupport.swift`; that mode is debug-only and makes no network calls.

## Before release

- Add a 1024×1024 app icon to `Assets.xcassets/AppIcon`.
- The app uses the same publishable key and client-side role check as the web
  portal. Moving both to per-user sessions with row-level security is the main
  backend change to make before public distribution.
