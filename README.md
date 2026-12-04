# DOMINUS

DOMINUS is an AI-first adult BDSM connection and relationship-tools concept built around CONNECT, INTELLIGENCE, and DYNAMIC.

## Repository status

**Development prototype — not a live service.** The web app remains a static HTML/CSS/JavaScript frontend. A first Supabase email-authentication flow is implemented on a feature branch, but no production backend, age verification, profile discovery, chat, AI connection, or payment processing is live.

## Files

- `index.html` — app shell
- `styles.css` — presentation
- `app.js` — prototype interactions
- `auth-ui.js` — Supabase email authentication UI
- `supabase-config.js` — public browser configuration (publishable key only)
- `docs/AUTH_SETUP.md` — authentication setup and security boundaries
- `manifest.webmanifest`, `sw.js` — installable web-app shell

## Development notes

See [docs/FOUNDATION.md](docs/FOUNDATION.md) for the backend/data foundation plan and security constraints.

Never commit credentials, API keys, service-role keys, personal data, or real user content to this repository.
