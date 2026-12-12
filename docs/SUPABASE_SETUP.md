# DOMINUS — Supabase development project setup

This guide describes the non-production development project. It does not create an account or project on the user's behalf.

## Before creating a project

- Use an account controlled by the DOMINUS owner.
- Enable strong account security and MFA.
- Select an EU region available in the Supabase project wizard.
- Use a project name such as `dominus-dev`.
- Generate a unique database password and keep it in a password manager.
- Do not reuse the GitHub password.
- Do not place database passwords, service-role keys, or provider secrets in this GitHub repository or in chat.

## Create the project

1. Open https://supabase.com/ in a browser and sign in or create the owner's account.
2. Create a new organization if the account asks for one.
3. Create a new project named `dominus-dev`.
4. Select an available EU region.
5. Generate and securely save the database password.
6. Wait for project provisioning to finish.
7. Open the project dashboard and locate the project URL and publishable key. These are configuration values for the browser client; the service-role key is not.
8. Do not enable public profile discovery or invite real users yet.

## Browser authentication configuration

The current feature branch includes a Supabase browser client configured with the project's URL and publishable key in `supabase-config.js`. A publishable key is intended for browser use, but it is safe only when Row Level Security and table/function grants are correct. Do not copy any secret key into this repository.

The authentication UI supports email/password registration, login, logout, session persistence and password-reset requests. Before testing, add the exact Netlify origin to Supabase Authentication → URL Configuration. Keep email confirmation enabled. The site is still deployed from its existing branch, so these changes are not live until the branch chain is reviewed and merged.

**Never share**:
- database password;
- service-role / secret key;
- access tokens;
- recovery codes;
- age-assurance provider secrets.

If the dashboard only shows a service-role/secret key, stop and ask before copying anything.

## Do not do these things yet

- Do not run the migration against a production project.
- Do not switch on public signup for strangers.
- Do not create real user profiles or upload personal information.
- Do not add intimate images or videos.
- Do not connect a payment provider or AI provider.

The SQL in this repository is a proposal and must be reviewed and tested in a disposable development project before it is treated as production-ready. It is not yet a deployed backend.

The `supabase/setup_dev.sql` bootstrap now also includes the relationship-specific role guards, DYNAMIC ruleset-request lifecycle, top-only Roulette authorization and structured questionnaire schema from migrations `20261206100000`–`20261206120000`. Keep the bootstrap and migration files in sync when adding future schema changes. The bootstrap is still only for a new empty development database; existing projects must use ordered migrations.


## Authentication development branch

A feature branch adds browser-based Supabase email/password sign-up, sign-in, sign-out and password-reset requests. It uses only the project's publishable key. Before testing, add the exact Netlify origin in Authentication → URL Configuration and retain email confirmation. The branch is not live until reviewed and merged.

## Database security migration

Migrations `202612040007_explicit_api_grants.sql` and `202612040008_harden_function_search_paths.sql` add explicit least-privilege table grants and empty `search_path` settings for reviewed functions. Apply them as migrations to an existing development database, not by rerunning `setup_dev.sql`. The bootstrap file is for a new empty development project only.