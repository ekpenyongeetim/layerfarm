# LayerFarm backend implementation plan

## Selected stack

- PostgreSQL database hosted by Supabase.
- Supabase Auth for individual staff accounts.
- Supabase Row Level Security (RLS) for role and house-level permissions.
- Private Supabase Storage bucket for incident photos, audio notes and vaccination evidence.
- Supabase Realtime for supervisor/owner dashboards.
- Existing HTML/CSS/JavaScript frontend retained initially; a Node/Express API is not required for the first deployment because Supabase provides the authenticated data API.

## What the schema supports

- Multiple farms, houses and concurrent flocks.
- Owner, supervisor and attendant roles.
- Individual user profiles and house assignments.
- Daily, weekly, one-time and flock-age-based task templates.
- Per-attendant task completions with date, timestamp, notes and review fields. A task is completed for a particular staff member and date; it becomes due again on the next scheduled day without deleting the previous completion.
- Farm records with house/flock/staff attribution and review status.
- Planned vaccination/treatment/events, lead-time reminders and a separate administration record for actual completion.
- Egg sales, feed inventory and help requests.
- Audit-log foundation and private evidence storage.

## Setup

1. Create a Supabase project and keep its database password private.
2. Open the Supabase SQL Editor and run `supabase/schema.sql`.
3. In Authentication settings, enable the sign-in method you intend to use. For staff PINs, do not implement a shared PIN-only system as the security boundary; use individual accounts and optionally add a short PIN unlock on a trusted device.
4. Copy `js/supabase-config.example.js` to `js/supabase-config.js` and enter the project URL and publishable/anon key.
5. Add `js/supabase-config.js` to `.gitignore` if the project is placed in a public Git repository. The anon key is not a secret, but project-specific config should still be managed carefully. Never expose the service-role key.
6. Create the farm with the authenticated owner's account using `select public.create_farm('Farm name');` in an authenticated client session. Add the first house, flock and staff memberships through the owner management workflow.

## Important implementation boundary

This release includes the database schema and connection configuration template, not a live connected deployment. The existing prototype still reads and writes local browser storage until its screens are wired to authenticated Supabase queries and mutations. Do not enter real farm records or rely on cross-device reporting until that integration and its permission tests are completed.

## Required frontend integration before production

- Replace demo role switching with sign-in, sign-out and profile loading.
- Load current user's farm memberships and assigned houses after sign-in.
- Route all records, task completions, events, sales and inventory to Supabase.
- Subscribe supervisor/owner views to permitted Realtime changes.
- Upload media to the private evidence bucket and store object paths, not public URLs.
- Add admin screens for staff invitations, role assignment, house assignment and flock setup.
- Add task-completion review and help-request triage.
- Add event administration form (vaccine/product, batch, expiry, birds treated, administrator, timestamp, evidence).
- Implement offline queue with retry/idempotency and conflict handling; local storage alone is not a multi-device sync mechanism.
- Add scheduled push/email/SMS notification service if background reminders are required. In-app reminders alone only run when the app is opened.
- Test RLS using separate owner, supervisor, assigned attendant and unassigned attendant accounts before entering real data.

## Security note

The SQL uses RLS policies so that attendants can read their own submissions and assigned-house data, while supervisors/owners can review permitted farm data. Review and test policies in a non-production project before deployment. The browser must only use the publishable/anon key. Never use a service-role key in the browser.
