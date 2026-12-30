# LayerFarm V3 — Supabase-connected farm operations

A mobile-first HTML/CSS/JavaScript app for Golden Yolk and other layer farms. Uses your existing Supabase Auth, PostgreSQL and private Storage. No framework or bundler is required. This version is a staged upgrade, not a new database.

## Upgrade your CURRENT project (Golden Yolk)

1. Back up the existing Supabase database first and keep your previous app ZIP.
2. In the **same** Supabase project, open **SQL Editor → New query**.
3. Open `supabase/migrations/003_account_management.sql` from this ZIP. Copy the entire script into the SQL Editor and click Run. Do **not** rerun `supabase/schema.sql`; that creates the original schema and is for empty projects only. Do not drop tables or recreate the Auth account. The migration is transactional, so an error will roll back its database changes. Run once; if the result is an error, stop and share the exact message before retrying.
4. Once it succeeds, extract this ZIP into a new app folder. Your existing project URL and browser-safe publishable key are already in `js/supabase-config.js`; no secret or service role key is needed.
5. From the extracted folder run `python -m http.server 8000` (or use VS Code Live Server), then open `http://localhost:8000` or your existing HTTPS deployment. Do not open the HTML with `file://`.
6. If the old interface persists, hard-refresh (Ctrl+Shift+R). If necessary, in Chrome DevTools → Application → Service Workers, unregister the old LayerFarm service worker and clear **only** the old LayerFarm cache, then reload. Do not clear unrelated sites' data.
7. Use your **existing email and password**. Golden Yolk and its current records should remain present. Look for the avatar (top right) for My account; Manage includes Staff, Houses & flocks, Checklists, Farm settings, and Audit history.

For a new project only: first execute `supabase/schema.sql`, then the V3 migration, then configure the URL and publishable key.

## Authentication configuration

In Supabase → Authentication → URL Configuration, set Site URL to your real hosting URL (HTTPS recommended). Add the exact callback URLs used by the deployed app to Redirect URLs, including the password recovery URL with `?mode=recovery`. For local testing, allow your current localhost path; invite URLs include `?invite=...`. Configure allowed redirect patterns narrowly for your deployment. Configure email delivery as needed; it is required for password recovery and email confirmation. Invitations are issued inside LayerFarm and shared manually; Supabase Auth sends the email verification and password-reset emails, not the custom invitation itself.

## Features

- **Attendant:** home with six icon tiles, next task, daily progress, pens/flock selector, individual task list, simple structured forms and Read aloud. No finance or staff management. Own reports only.
- **Account:** name, phone, photo, email change request, password change with current password, email recovery, opt-in authenticator MFA, reminder preferences. Pidgin is limited to a basic read-aloud greeting; it is not complete interface translation.
- **Owner:** create time-limited one-use invitations bound to an email, manage staff roles/activation, assign houses, edit farm details, configure crate size/price and mortality threshold, view last 100 audit changes.
- **Supervisor:** manage assigned people/house access, checklists, flocks, reports, schedule, sales and inventory. Owner-only controls are protected by database authorization, not merely hidden by the interface.
- **Reports:** separate submissions by staff/date and review notes, record evidence, task reviews, help requests, summary metrics and 7-day egg trend. Historical templates/completions are kept. Database dates use the farm timezone.
- **Tasks:** daily/weekly/one-time/age-based, assigned staff/house/flock, effective dates, due time, instructions, optional required record. Daily progress is per worker/house/flock; staff must choose their context. All-house templates repeat for selected contexts, so assign explicitly when a task should happen only once. Old completions lacking a house/flock remain reportable, but aren't counted against the new scoped checklist.
- **Record categories:** eggs (clean, dirty, cracked, broken; floor eggs already included), feed, water, health, litter, environment, weight, hygiene, incidents. Counts represent new work since the last entry, not repeated daily totals. Health loss records atomically decrease live flock size; review entries before using totals for business decisions. A sick/dead bird or egg quality problem should be filed as an incident for photo/voice evidence. Basic health counting remains separate.
- **Evidence:** incident photo required, typed description or voice recording required. Private storage, signed temporary view links. Reads JPEG EXIF capture time/camera/GPS when available, file selection time, file modification time, SHA-256, optional current phone GPS (permission required), server submission timestamp and employee identity. Device metadata can be missing, stripped, or edited; it does not conclusively establish where or when a photo was originally taken. Do not use it alone for discipline. Maximum photo/audio upload 10 MB, voice recording up to 60 seconds; profile/branding photos max 3 MB. Failed submissions after completed uploads can leave orphan files; clean them up via authorized admin maintenance only.
- **Vaccinations/events:** date/time, advance reminder, assigned worker and scope, product/batch/expiry, treated count, observations and withdrawal date, manager confirmation. No automatic vaccine prescription or dosing. Follow veterinary advice and check withdrawal restrictions before sale.
- **Stock/sales:** manager-only recorded feed receipts/issues, feed balance, egg sales, amounts paid and outstanding. This is not full accounting, cost-of-production or profit-and-loss software.
- **Alerts:** open incidents/help requests, due and overdue events, review feedback, mortality threshold, previous-day recorded output/feed deviations against configured flock targets. Alerts are based on recorded data, which may be incomplete; not diagnostic or guaranteed real-time. No SMS, email, WhatsApp or background push reminders in V3.

## What to test after upgrade

1. Sign in with existing owner account; verify the correct farm and previous records.
2. Set a profile name and verify it persists after reload; request password change only when ready.
3. Create a house, then a test flock if needed. Create a daily task assigned to a house and attendant, with an optional required record.
4. Invite an attendant through Manage → Staff. Copy the link and open on a second device or private window. Create an account with the exact invited email, confirm the email, accept the code. A localhost URL works only on that device; share the code separately or use an HTTPS deployment.
5. In attendant account, verify only assigned houses and own records are visible. Log test eggs (not real operational counts), complete a task, submit a photo incident with note, and check a planned event.
6. In owner/supervisor account, open Reports and select the attendant by name; confirm the task and incident appear and evidence is accessible. Verify a different attendant cannot access them. Try editing a task template and ensure tomorrow's tasks reset.
7. Check archive and transfer with test flock; verify history stays. Check owner-only restrictions. Try password reset and MFA with a spare test account first.
8. Avoid using test entries in live flock records because a health loss entry updates the live bird count. Test in a separate test farm or project if available.

## Project layout

```
index.html                     Main connected interface
css/cloud.css                  Responsive UI, Poppins / Lato
js/cloud-app.js                Auth, views, Supabase integration
js/modules/model.js            Scheduling and production calculations
js/modules/ui.js               Reusable UI builders
js/modules/exif.js             Best-effort JPEG EXIF and hash
js/supabase-config.js          Existing project configuration
supabase/schema.sql            Original baseline (new projects only)
supabase/migrations/003_account_management.sql   Existing project upgrade
tests/                         Local calculation/render tests and browser fixture
prototype-local.html           Preserved earlier prototype (not connected)
```

## Verification and limitations

`npm test` runs nine local Node tests, including date/scheduling, counts, missing EXIF, and initial rendering for three roles with a mocked DOM and backend. The included Python Playwright smoke test requires a healthy Chromium installation; it was not successfully executed here because the local Chromium binary was missing. The actual migration and live Auth, RLS, media, MFA and email flows have NOT been exercised in your Supabase account. Back up, test, and validate before production use.

The connected app requires a network connection for confirmed database writes. The original service worker has been retired to avoid stale or private cached pages. It does not yet queue submissions offline, does not send background push or SMS/WhatsApp, and does not provide full language localization. No farm data has been modified during development.
