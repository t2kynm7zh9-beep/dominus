# DOMINUS — Supabase development project setup

This guide is for creating a **non-production development project**. It does not create an account or project on the user's behalf.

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

## What to share back

For the next implementation step, share only:
- the project URL (it normally ends in `.supabase.co`);
- the publishable key (or legacy anon key, if that is what the dashboard displays).

These values are designed to be exposed in a browser when database Row Level Security is correctly configured. Still, keep them out of public chat and preferably enter them directly into the deployment provider's environment settings when we reach that step.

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
