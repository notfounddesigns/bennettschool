# App Store submission

Everything needed to fill in App Store Connect for the first release, and
what is still missing. The text here is a draft to edit, not final copy.

## Decisions

**Unlisted.** The app will be distributed unlisted: it goes through normal
review and installs from an App Store link, but does not appear in search or
charts. Apple grants this on request once the app record exists and the build
is ready for review; the request form is linked from Apple's "Unlisted app
distribution" support page.

**What the reviewer signs in with.** Not decided. App Review needs a working
sign-in, and there is no way to create an account in the app. See "Review
account" below.

## URLs for App Store Connect

| Field | URL |
|---|---|
| Privacy policy | https://dashboard.bscdecatur.com/privacy.html |
| Support | https://dashboard.bscdecatur.com/support.html |
| Marketing (optional) | https://www.bscdecatur.com/ |

The two pages are `public/privacy.html` and `public/support.html` and go live
when this is merged. The policy is a plain-language draft and should be read
by someone at the school first. It says records are deleted 90 days after a
student leaves; see "Record retention" in `../README.md` for how that works
and how to change the number.

## App Review contact and copyright

| Field | Value |
|---|---|
| Contact name | Brittanie O'Neal |
| Contact phone | 256-762-1452 |
| Contact email | bennettcosmetology@gmail.com |
| Copyright | 2027 Bennett Cosmetology School |

## Still needed from the school

- Confirmation of the retention period, and that deleting a former student's
  hours after it is allowed by the state board and any accreditor.

## Listing

| Field | Draft |
|---|---|
| Name (30 characters max) | Bennett School Portal |
| Subtitle (30 max) | Hours, grades and timeclock |
| Primary category | Education |
| Secondary category | Productivity |
| Price | Free |
| Availability | United States |
| Bundle ID | `com.bscdecatur.portal` |
| Version | 1.0 |

**Promotional text** (170 max)

> Check your hours and grades, see how close you are to graduating, and clock
> in at school.

**Description**

> The Bennett School Portal is for students and staff of Bennett Cosmetology
> School.
>
> Students
> - See total hours, hours this month and progress toward graduation
> - Review in-person and distance-education hours day by day
> - Check exam and worksheet grades
> - Set or change the PIN used at the school timeclock
> - Sign in with Face ID or Touch ID
>
> Timeclock
> - Turn a shared iPad into the school timeclock
> - Clock in and out and take breaks with a PIN
>
> Staff
> - See who is clocked in, with live updates
> - Review and correct timeclock entries, hours and grades
> - Add students and manage their accounts
> - Export monthly attendance
>
> An account from Bennett Cosmetology School is required. Accounts are
> created by the school and cannot be created in the app.

**Keywords** (100 characters max, comma separated)

`cosmetology,beauty school,student portal,hours,timeclock,attendance,grades,clock in`

## App privacy answers

These match `BennettSchool/PrivacyInfo.xcprivacy`. The app has no ads, no
analytics and no third-party SDKs, and does not track.

| Data type | Collected | Linked to the user | Used for tracking | Purpose |
|---|---|---|---|---|
| Name | Yes | Yes | No | App functionality |
| User ID | Yes | Yes | No | App functionality |
| Photos or videos | Yes | Yes | No | App functionality |
| Other user content | Yes | Yes | No | App functionality |

- **Photos** are the timeclock punch photos: one per clock in, clock out and
  break, taken on the kiosk and visible only to managers.
- **Other user content** is the hours and grades staff enter.
- The saved sign-in, and the name and password kept for Face ID, stay in the
  device Keychain and are not collected.

Whether "other user content" is the right label for hours and grades is a
judgement call. Check it against the privacy policy before submitting.

## Other App Store Connect answers

- **Export compliance:** the app uses only the encryption built into iOS
  (HTTPS). `ITSAppUsesNonExemptEncryption` is already set to `NO`, so no
  question is asked on upload.
- **Age rating:** answer "None" to every content question. No web browsing,
  no user-to-user messaging, no purchases.
- **Content rights:** no third-party content.
- **Advertising identifier:** not used.
- **Account deletion:** Apple requires in-app account deletion when an app
  lets people create accounts. This app does not, since the school creates
  them, so no deletion flow is built. Say so in the review notes.

## Review notes (draft)

> This app is for students and staff of Bennett Cosmetology School. Accounts
> are created by the school; there is no sign-up in the app.
>
> Sign in with: [first and last name] / [password]
>
> Timeclock kiosk: tap "Use this device as the timeclock kiosk" on the sign-in
> screen and unlock it with the same account. A student clocks in with the PIN
> [PIN]. The camera is used only on this screen, to take a photo with each
> punch.
>
> Face ID is optional and only replaces typing the password.

## Review account

Created on the live project on 2026-12-31: **Review Student** (first name
`Review`, last name `Student`), role Test, with a password and a 6-digit
kiosk PIN. The password and PIN are not kept in this repository; enter them
in App Store Connect under App Review Information, and put the PIN in the
review notes.

- It is an ordinary non-staff account, so the reviewer sees the student
  screens and the kiosk and nothing about anyone else. The staff screens are
  explained in the review notes; Apple may ask a follow-up about them.
- Sample data: 17 days of punches (30 Nov to 22 Dec 2026, no photos), three
  distance-education entries and seven grades.
- Accounts with the Test role are left out of the staff roster, the clock
  status and overview totals, the monthly export, Needs Review and the
  nightly attendance check
  (`../src/sql/20261231190000_hide_test_role.sql`). The account still sees
  its own hours and grades when signed in. Its sign-ins do appear in the
  activity log.
- Because it is not in the roster, staff cannot open, edit or remove it in
  the app. Its password and PIN can be changed by signing in as it; anything
  else is done in the database.
- Punches the reviewer makes on the kiosk are real entries on this account.

## Screenshots

Apple requires at least one iPhone screenshot (Dynamic Island, medium
display) and, because the app runs on iPad, one for the 13-inch iPad. Up to
10 per size.

The **iOS build** workflow produces them: run it from the Actions tab with
"Capture screenshots" ticked and download the `ios-screenshots` artifact. The
screens show sample data, not real students.

| Files | Device | App Store slot |
|---|---|---|
| `iphone-*.png` | iPhone 17 | iPhone 6.3" |
| `ipad-*.png` | iPad Pro 13-inch | iPad 13" |
| `duo-*.png` | iPhone Duo | iPhone Duo (required from April 2027 for builds made with the iOS 27.1 SDK or later) |

The Duo set is the outer display only (1398×2034). The inner display
(2007×2853) is off while the simulator is folded and cannot be unfolded from
the command line, so those have to be taken by hand in Xcode's Device Hub.
A full run takes close to an hour on a hosted runner.

Suggested set, in order:

1. `dashboard` — hours and graduation progress
2. `hours` — day-by-day hours
3. `examGrades` — grades
4. `kioskPin` — the timeclock
5. `manager` — the roster with clock status
6. `managerStudent` — one student's records
7. `managerAttention` — needs-attention items

Leave out the sign-in and password screens. The files are raw captures with
no device frame or caption, which App Store Connect accepts as they are.

## Steps

1. In App Store Connect, create the app record with the bundle ID above.
2. Run the **iOS TestFlight** workflow to upload a build.
3. Test that build on a device (see "What is left" in `README.md`).
4. Fill in the listing, privacy answers and review notes from this file.
5. Upload the screenshots.
6. Request unlisted distribution from Apple before releasing.
7. Submit for review.
