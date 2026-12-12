# DOMINUS database security tests

## Explicit privileges

Migration `202612040007_explicit_api_grants.sql` separates SQL privileges from row-level security:

- RLS determines which rows a signed-in user can access.
- SQL grants determine which operations a browser role can attempt.
- The browser cannot read, insert or update age-assurance records.
- Reports are insert/read only for the submitting user; the client cannot change moderation status.
- Trigger internals and age/consent helper functions are not directly executable by browser users.
- New tables and functions require deliberate grants rather than inheriting API-role privileges by default for the migration owner.

Migration `202612040008_harden_function_search_paths.sql` sets reviewed helper and trigger functions to an empty search path. All object references in those functions are schema-qualified.

## pgTAP suite

`supabase/tests/database/security_grants_test.sql` checks RLS flags, least-privilege grants, helper-function privileges and function search paths.

Run in a local Supabase CLI environment after applying migrations:

```sh
supabase start
supabase test db
```

The pgTAP suite is executed by the GitHub Actions workflow `.github/workflows/database-tests.yml` using a fresh local Supabase stack and `supabase test db`. The staging development branch's latest verified workflow run completed successfully on 2026-12-07 (frontend syntax, Intelligence type/tests and database tests all green).

This is repeatable automated evidence against an ephemeral local database, not a direct test of the hosted staging project and not a full security audit. The repository now includes behavioral database coverage for CONNECT matches and blocks, chat invitations/messages/relationship lifecycle, task and ruleset behavior, Roulette lifecycle, consent/age/eligibility and moderation access. Continue extending the matrix for any uncovered transitions and verify the hosted staging configuration separately. Application-level end-to-end tests through independent Supabase Auth clients and an independent security review remain release requirements.
