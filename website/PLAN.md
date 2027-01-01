# Plan: rebuild bscdecatur.com in this repository

The school's public site (https://www.bscdecatur.com/) is on Squarespace. The
goal is to rebuild it here, redesigned, hosted with the portal, so the whole
system runs from this repository.

Decisions made (2026-12-31):

- **Payments:** Stripe for now, built so another provider can replace it.
- **Design:** a redesign, not a copy of the current look.
- **Content:** a small editing screen where Brittanie can change set pieces of
  content herself. Anything else goes through the developer.
- **DNS:** Brittanie controls `bscdecatur.com`. Access to be confirmed.

## What the current site is

Surveyed 2026-12-31 from the public pages.

| Page | What is on it |
|---|---|
| Home | Pitch, why Bennett, how enrollment works (3 steps), testimonials, the two programs, inquiry form |
| About | Approach, what makes the school different, six staff profiles |
| Programs | Cosmetology (1,500 hours) and Educator (1,500/650 hours), full-time and part-time schedules, tuition, how to enroll, enrollment questions |
| Services | Student salon services, with booking |
| FAQs | Twelve questions |
| Contact | Phone, address, hours, inquiry form |
| Enroll | One product: the $500 enrollment fee, with a schedule choice |

- About 3,500 words and 60 images in all.
- `/summer` is unfinished template text. Do not carry it over.
- **Payments:** only the enrollment fee is sold online, through Squarespace's
  checkout. Tuition ($600 a month part-time, $950 full-time) and the $1,200
  kit fee are listed but not sold online.
- **Outside services, which stay as they are:** Calendly (tours), Fresha
  (salon bookings), Facebook, Instagram, TikTok.
- **Forms:** inquiry forms on Home and Contact, handled by Squarespace. Their
  fields and where submissions go are not visible from outside.
- No analytics or advertising trackers were found.

## What gets built

### The site

- A static site under `website/`, built with the same Vite and Tailwind setup
  as the portal, deployed as its own Vercel project.
- Pages: Home, About, Programs, Services, FAQs, Contact, Enroll, plus the
  privacy and support pages that already exist for the app.
- Tours and salon bookings keep linking to Calendly and Fresha.
- Old addresses keep working: the same paths, and a redirect from
  `/enroll/p/enrollment-fee` to the new Enroll page.

### Content Brittanie can edit

- A **Website** tab in the manager portal, where she already signs in.
- It edits a fixed list of things, not page layout:
  - tuition, kit fee and enrollment fee amounts
  - schedules and opening hours
  - phone, email and address
  - FAQs (add, edit, reorder, remove)
  - staff profiles (name, role, bio, photo)
  - testimonials
  - an optional announcement banner (for example the next class start date)
- Stored in Supabase. Saving goes through an edge function that checks the
  manager's session, the same way student changes do.
- Saving triggers a rebuild of the site, so pages stay plain HTML (fast, and
  readable by search engines) and show the change within a minute or two.
- Every edit is written to the activity log.

### Enrollment fee payment

- The Enroll page collects name, contact details and schedule, then sends the
  visitor to a checkout page hosted by the payment provider. No card details
  touch this site or Supabase.
- Two edge functions: `create-checkout` starts a payment, `payment-webhook`
  records the result in a new `enrollment_payments` table and emails the
  school.
- **Replaceable provider:** both functions call a small provider module with
  three operations (start a checkout, verify a webhook, read the payment).
  Stripe is the first module. Another provider means writing one more module
  and changing a setting; the page, the table and the emails stay the same.
- Paid enrollments appear in the portal for staff.

### Inquiry form

- One form, used on Home and Contact, sent to an edge function that stores
  the inquiry and emails the school.
- Spam protection (a hidden field and a rate limit to start with).

## Phases

1. **Inventory.** Copy all text and images into the repository. The public
   pages and images are in `website/inventory/`; the Squarespace admin items
   below are still to do. From the
   Squarespace admin: form fields and where submissions go, past
   enrollment-fee orders, and any settings worth keeping (page titles and
   descriptions).
2. **Design.** Two or three design directions for the Home page as clickable
   mockups. Brittanie picks one; then the remaining pages in that style.
   Three directions are drawn, each a full Home page using the school's own
   words and photos: **A · Editorial** (cream, serif headlines, sage buttons),
   **B · Studio** (black, large uppercase headlines, tan accent) and
   **C · Soft** (blush and sage, rounded cards, the portal's colours). They
   are on a design canvas that is private until shared:
   <https://claude.ai/artifact/2qSyvpDzm4xdVn2do3WNtj>. Waiting on a pick.
   For viewing on a phone or tablet they are also served, unlisted and marked
   `noindex`, from the portal at `https://dashboard.bscdecatur.com/preview/`
   (`/preview/editorial/`, `/preview/studio/`, `/preview/soft/`). To remove
   them, delete `public/preview/` and merge to `main`.
3. **Build the pages** with content from the inventory, on a preview address.
4. **Content editing:** the Website tab, its tables and the rebuild on save.
5. **Payments:** the school opens a Stripe account; build and test the
   enrollment fee end to end in Stripe's test mode.
6. **Inquiry form** and the email to the school.
7. **Review:** Brittanie checks every page, phone layout, accessibility,
   search-engine details and redirects.
8. **Launch:** point `www.bscdecatur.com` at the new site, watch for a week,
   then cancel Squarespace after exporting anything still needed.

## Needed from the school

- Squarespace admin access, or exports of the form settings and past orders.
- Confirmation of who can change DNS for `bscdecatur.com`.
- A Stripe account in the school's name (they own the money and the payouts).
- An email service for the form and payment emails. None is set up in this
  project yet; this needs choosing.
- Original photos and the logo files, if better copies exist than the ones on
  the site.
- Legal text the site should carry (refund policy for the enrollment fee,
  any required disclosures for a licensed school).

## Open questions

- Should tuition or the kit fee be payable online later? The payment design
  allows it, but it is not in scope now.
- Does the school want visitor statistics? None are collected today.
- Does the privacy policy need a section for website visitors and payments?
  The current one covers only the portal and app.
