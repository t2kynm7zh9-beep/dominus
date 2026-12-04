# DOMINUS — data foundation

## Current state

The repository is a front-end concept prototype. It is not a live service and does not yet have real accounts, messaging, AI, payments, or server-side storage.

This branch adds an initial Supabase/Postgres schema proposal. It does not connect or deploy a Supabase project.

## First backend scope

The first backend milestone is deliberately limited to:
- age-assurance result records (written only by trusted server-side code);
- explicit consent records for sensitive profile data;
- pseudonymous profiles with coarse city only;
- blocking and user reports;
- likes.

No exact location, date of birth, government ID, intimate images, chat content, payment data, or detailed BDSM preference answers are stored in this first migration.

## Privacy and safety rules

- DOMINUS is intended for adults only. A date-of-birth field or a self-declared checkbox is not age verification. A vetted age-assurance provider and server-side verification flow must be selected before account/profile access is enabled.
- BDSM role and profile information can reveal highly sensitive information. Obtain explicit, versioned consent before making a profile visible. Consent withdrawal must promptly hide the profile and stop further processing where required.
- Use aliases. Do not require a public civil identity. Do not expose exact location.
- Age-assurance provider results are stored as a minimal status reference; do not store identity documents or biometric material in this database.
- Blocking is mutual for profile discovery: either person blocking the other prevents profile visibility and new likes.
- Reports are private to the reporter in the client. Moderation staff access must be built as a separate, audited server-side workflow.
- Do not put Supabase service-role keys, provider secrets, or other credentials in browser code, Netlify public files, or this repository.
- The SQL helper functions use a fixed search path and SECURITY DEFINER so RLS can check private records without granting users direct access to age-assurance data. Review these functions with a database/security specialist before production.

## Before connecting a real Supabase project

1. Select the legal entity, hosting region, processor agreements, and a suitable age-assurance provider.
2. Obtain legal review of GDPR Article 9 processing, explicit consent wording, DPIA, retention/deletion, international transfers, and user rights.
3. Create a non-production Supabase project in an EU region and restrict dashboard/team access.
4. Apply the migration only after review. Test every RLS policy with at least two unrelated test accounts, including blocked-user, withdrawn-consent, unverified-user, and unauthenticated cases.
5. Implement server-side signup and age-assurance callbacks. Never trust a client-supplied "verified" flag.
6. Add rate limits, abuse monitoring, moderation workflow, backups, audit logging, and incident response before inviting real users.

## Not in this milestone

Messaging, image/video uploads, AI preference analysis, scenario history, remote tasks, Findom, subscriptions, affiliate links, and payments are intentionally excluded. They need separate access-control and data-retention designs; payment functionality also requires written approval from the chosen provider for the full business model.

## Branch workflow

This work is on `foundation/supabase-data-foundation`, based on `foundation/separate-assets`. It must be reviewed and tested before any merge to `main`.
