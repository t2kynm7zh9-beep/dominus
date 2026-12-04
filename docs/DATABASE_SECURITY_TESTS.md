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

The test file has been authored but has **not** been executed in this environment. A passing grant/structure test is not a full RLS behavior test or security audit. Before release, add two-user behavioral tests for profile visibility, blocks, likes, consent withdrawal and report isolation, and run application-level tests through Supabase Auth clients.
