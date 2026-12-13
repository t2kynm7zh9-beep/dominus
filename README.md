# DOMINUS

DOMINUS is a privacy-first adult BDSM connection and relationship-tools concept built around CONNECT, Roulette, new-Top guidance, INTELLIGENCE, and DYNAMIC.

## Repository status

**Private-beta candidate in development — not yet ready for real-user testing.** The `staging` branch is connected to a separate EU-region Supabase staging project. Netlify production continues to build from `main`; no release-candidate changes have been merged to staging or deployed to production. Draft PR #22 (`release-candidate/staging-clean-2026-12-13`) is a clean, staging-based review branch. Its current head `8f84f002dfd1da4f2443b7c092efe4038c3c6596` passed frontend syntax, Intelligence Edge Function checks, the full pgTAP suite, private-gallery isolation in two independent authenticated browsers, and a 36-check two-account relationship/task browser flow on 13 December 2026. These tests run against an isolated, freshly migrated CI database; they do not prove the live staging database has the same schema or authorize deployment. Migration-history reconciliation, a native schema-only comparison, staging-specific security configuration, and the remaining product/legal/operational release gates are still open. The current 18+ control is a self-declaration, not independent identity or age verification. Do not use real sensitive user data.

## Product direction

CONNECT is the single account entry point, not a requirement to publish a profile or participate socially. New visitors can read the introductory guide for Tops without an account. Users create one account on CONNECT to use personal features such as shared Roulette; profile visibility, discovery and matching are separate, explicit opt-ins. A user may keep their account private and use relationship tools only with a person they deliberately connect with. No public profile is created automatically.

The onboarding principle is minimum necessary data: account access is separate from profile publication, matching, AI processing and private preferences. Each of those purposes has its own access checks and, where applicable, consent.

## Activity center

The in-app activity center aggregates incoming Connect interest and invitations, counterproposals, role-change approvals, ruleset requests/proposals, and explicitly delivered Roulette tasks. Notifications contain metadata only and are visible only to the recipient. Private/local Roulette results never create notifications. The activity center supports unread counts, mark-read actions, realtime refresh, and navigation to the relevant relationship or chat.

## Files

- `index.html` — app shell
- `styles.css` — presentation
- `app.js` — prototype interactions
- `auth-ui.js` — Supabase email authentication UI
- `connect-ui.js` — gated profile editor, private DOMINUS-ID lookup, likes, matches, blocking and reporting
- `profile-preferences.js` — private owner-only preference settings and revocable consent
- `chat-ui.js` — mutual-match chat invitations, acceptance, private messages and realtime updates
- `notifications-ui.js` — recipient-only activity center for Connect, role, ruleset and explicitly delivered Roulette events
- `dynamic-ui.js` — relationship invitations, optional questionnaire-based rulesets with recipient acceptance, active/paused relationships, consensual task workflow and the Top's private relationship control room
- `roulette-ui.js` — shared Roulette with readiness, separate accept/decline and round history
- `intelligence-ui.js` — separate AI-processing consent and Scenario Creator
- `supabase/functions/intelligence-scenario/index.ts` — server-side AI scenario generation
- `supabase-config.js` — public browser configuration (publishable key only)
- `docs/AUTH_SETUP.md` — authentication setup and security boundaries
- `manifest.webmanifest`, `sw.js` — installable web-app shell

The DYNAMIC schema and workflow are described in [docs/DYNAMIC_RELATIONSHIPS_TASKS.md](docs/DYNAMIC_RELATIONSHIPS_TASKS.md). The activity center is described in [docs/NOTIFICATIONS.md](docs/NOTIFICATIONS.md), and the role-specific permissions roadmap is in [docs/ROLE_PERMISSIONS_ROADMAP.md](docs/ROLE_PERMISSIONS_ROADMAP.md). The shared Roulette flow is described in [docs/ROULETTE.md](docs/ROULETTE.md). The Intelligence workflow is described in [docs/INTELLIGENCE_SCENARIO_CREATOR.md](docs/INTELLIGENCE_SCENARIO_CREATOR.md).

Migrations 010–032 cover DYNAMIC relationships/tasks and optional rulesets, AI consent/quota, spontaneous shared and private Roulette, CONNECT chat, private profile preferences, measurable Roulette activity criteria, audited report moderation, least-privilege function grants, RLS performance optimization, and relationship-specific Roulette role permissions. They are included in the empty-project bootstrap. For an existing Supabase project, apply each migration incrementally and in order; never rerun the full bootstrap. Migration 014 adds owner-only preferences with separate consent and automatic deletion on withdrawal. Migrations 015–019 add concrete Roulette completion criteria, preserve round history, permit either participant to stop an accepted activity, and prevent overlapping active rounds. Migration 020 adds trusted moderator authorization, audited report decisions and the restricted review panel. Migration 021 allows an age-verified user to send a direct Connect invitation to a profile that has opted into visibility, without requiring mutual likes. Migration 022 adds optional, versioned relationship rulesets. Migration 023 separates Remote and physical rulesets, generates concrete selectable rules, and adds a private physical Roulette mode that requires prior acceptance of the visibility choice. Migrations 024–026 restrict direct execution of internal trigger functions. Migration 027 optimizes `auth.uid()` evaluation in RLS policies without changing their intended access rules.

## Staging validation (10 December 2026)

- Separate Supabase staging project; production remains untouched.
- Staging currently contains 35 public base tables, 61 public RLS policies and 12 tables in the `supabase_realtime` publication. `relationship_tasks` is included in Realtime and remains protected by participant-scoped SELECT policies.
- Latest fully completed CI before the new task browser test: run `48641401362`, all jobs passed (frontend syntax, Intelligence Edge Function checks, generated development bootstrap and full database/browser test workflow).
- Two-account Playwright private-gallery isolation test passes: account A uploads a private image; account B cannot read its metadata or download the Storage object.
- A new two-account task-lifecycle Playwright test now covers task creation, realtime inbox delivery, accept, feedback, completion and decline. Its CI result is pending; do not describe it as passed until the run completes.
- Recent staging migrations include Ubestemt task permissions and Realtime publication for relationship tasks. These changes are staging-only.
- The focused SECURITY DEFINER audit and internal-table privilege review are documented in `docs/SECURITY_CHECKLIST.md`.
- CI success is not a substitute for independent security review, legal/DPIA, age assurance, privacy review, deletion/retention operations, accessibility, moderation operations, backups/restore or full production readiness.


See [docs/FOUNDATION.md](docs/FOUNDATION.md) for the backend/data foundation plan and security constraints.

Never commit credentials, API keys, service-role keys, personal data, or real user content to this repository.


Migration 032 removes the temporary DYNAMIC-ruleset requirement from Roulette. Roulette is a spontaneous activity feature that works without a ruleset. Only the Dominant/top or an undefined relationship role may start shared Roulette; only the Dominant may start private top-only physical Roulette. Sub/Slave participants can still accept, decline and stop activities. These checks are enforced server-side. The empty-project bootstrap includes the corrective migration.


### CONNECT identity and privacy

Profiles are not discoverable through a public directory or arbitrary alias/name search. Every profile receives a permanent random `DOM-<32 hex characters>` identifier, separate from the account UUID and immutable after creation. Users may copy and share this ID privately; CONNECT accepts only an exact ID lookup. Exact-ID lookup still requires both participants to have visible profiles, current age assurance and active profile consent, and enforces mutual-block checks. It returns only the minimum profile details needed to identify the account. Finding an ID does not create a relationship; the recipient must accept a Connect invitation.


### Relationship exit and pause permissions

Either participant can end an active or paused relationship, block the other participant, report them, and withdraw their own profile consent. In a fixed role pairing, only the assigned Top can pause or resume the relationship; while both participants are Ubestemt, either participant can pause or resume. The Help area does not promise that a Sub/Slave can pause a relationship.
