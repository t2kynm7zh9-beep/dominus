# DOMINUS

DOMINUS is an AI-first adult BDSM connection and relationship-tools concept built around CONNECT, INTELLIGENCE, and DYNAMIC.

## Repository status

**Development prototype — not a live service.** Supabase email authentication and a gated CONNECT client are implemented on feature branches. The live Netlify site still uses the default branch. Trusted age verification is not integrated, so profile creation and discovery remain locked. Chat, AI connection and payment processing are not live.

## Files

- `index.html` — app shell
- `styles.css` — presentation
- `app.js` — prototype interactions
- `auth-ui.js` — Supabase email authentication UI
- `connect-ui.js` — gated profile editor, CONNECT discovery, likes, matches, blocking and reporting
- `dynamic-ui.js` — relationship invitations, active/paused relationships and consensual task workflow
- `supabase-config.js` — public browser configuration (publishable key only)
- `docs/AUTH_SETUP.md` — authentication setup and security boundaries
- `manifest.webmanifest`, `sw.js` — installable web-app shell

The DYNAMIC schema and workflow are described in [docs/DYNAMIC_RELATIONSHIPS_TASKS.md](docs/DYNAMIC_RELATIONSHIPS_TASKS.md). The DYNAMIC migration is included in the empty-project bootstrap, but must be applied incrementally to an existing project.

## Development notes

See [docs/FOUNDATION.md](docs/FOUNDATION.md) for the backend/data foundation plan and security constraints.

Never commit credentials, API keys, service-role keys, personal data, or real user content to this repository.
