# DOMINUS

DOMINUS is a privacy-first adult BDSM connection and relationship-tools concept built around CONNECT, Roulette, new-Top guidance, INTELLIGENCE, and DYNAMIC.

## Repository status

**Development prototype — not a live service.** Supabase email authentication and a gated CONNECT client are implemented on feature branches. The live Netlify site still uses the default branch. Trusted age verification is not integrated, so CONNECT discovery remains locked. Chat UI, private preferences and discovery filters are implemented on the development branch; AI provider integration and payment processing are not live.

## Product direction

CONNECT is the single account entry point, not a requirement to publish a profile or participate socially. New visitors can read the introductory guide for Tops without an account. Users create one account on CONNECT to use personal features such as shared Roulette; profile visibility, discovery and matching are separate, explicit opt-ins. A user may keep their account private and use relationship tools only with a person they deliberately connect with. No public profile is created automatically.

The onboarding principle is minimum necessary data: account access is separate from profile publication, matching, AI processing and private preferences. Each of those purposes has its own access checks and, where applicable, consent.

## Files

- `index.html` — app shell
- `styles.css` — presentation
- `app.js` — prototype interactions
- `auth-ui.js` — Supabase email authentication UI
- `connect-ui.js` — gated profile editor, CONNECT search/role/city filters, likes, matches, blocking and reporting
- `profile-preferences.js` — private owner-only preference settings and revocable consent
- `chat-ui.js` — mutual-match chat invitations, acceptance, private messages and realtime updates
- `dynamic-ui.js` — relationship invitations, optional questionnaire-based rulesets with recipient acceptance, active/paused relationships and consensual task workflow
- `roulette-ui.js` — shared Roulette with readiness, separate accept/decline and round history
- `intelligence-ui.js` — separate AI-processing consent and Scenario Creator
- `supabase/functions/intelligence-scenario/index.ts` — server-side AI scenario generation
- `supabase-config.js` — public browser configuration (publishable key only)
- `docs/AUTH_SETUP.md` — authentication setup and security boundaries
- `manifest.webmanifest`, `sw.js` — installable web-app shell

The DYNAMIC schema and workflow are described in [docs/DYNAMIC_RELATIONSHIPS_TASKS.md](docs/DYNAMIC_RELATIONSHIPS_TASKS.md). The shared Roulette flow is described in [docs/ROULETTE.md](docs/ROULETTE.md). The Intelligence workflow is described in [docs/INTELLIGENCE_SCENARIO_CREATOR.md](docs/INTELLIGENCE_SCENARIO_CREATOR.md).

Migrations 010–023 cover DYNAMIC relationships/tasks, AI consent/quota, shared and context-aware Roulette, CONNECT chat, private profile preferences, measurable Roulette activity criteria and audited report moderation. They are included in the empty-project bootstrap. For the existing Supabase project, apply each migration incrementally and in order; never rerun the full bootstrap. Migration 014 adds owner-only preferences with separate consent and automatic deletion on withdrawal. Migrations 015–016 add concrete completion criteria to the Roulette activity pool and preserve the activity snapshot if a round is cancelled. Migrations 017–018 let either participant stop an accepted activity and preserve its history. Migration 019 prevents overlapping rounds while an accepted activity remains active. Migration 020 adds trusted moderator authorization, audited report decisions and the restricted review panel. Migration 021 allows an age-verified user to send a direct Connect invitation to a profile that has opted into visibility, without requiring mutual likes. Migration 022 adds optional, versioned relationship rulesets. Migration 023 separates Remote and physical rulesets, generates concrete selectable rules, and adds a private physical Roulette mode that requires prior acceptance of the visibility choice.

## Development notes

See [docs/FOUNDATION.md](docs/FOUNDATION.md) for the backend/data foundation plan and security constraints.

Never commit credentials, API keys, service-role keys, personal data, or real user content to this repository.
