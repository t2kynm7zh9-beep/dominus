# DOMINUS — backend architecture and contracts

## Product boundary

DOMINUS has three product pillars:
- **CONNECT** — adult profiles, discovery, likes, matching, chat and safety.
- **INTELLIGENCE** — AI suggestions and preference insights, only from information a user deliberately shares.
- **DYNAMIC** — agreed activities, scenario creator, roulette and remote task workflows.

The first backend milestone is intentionally narrower than the product vision. A browser-side Supabase Auth flow now supports email/password identity only. It establishes identity before any intimate or interactive content is stored; trusted age assurance, explicit sensitive-data consent and profile publication remain separate release gates.

## Proposed system shape

```mermaid
flowchart TD
  U[Adult user] --> WEB[DOMINUS web app]
  WEB --> AUTH[Supabase Auth]
  WEB --> API[Trusted server functions]
  API --> AGE[Age assurance provider]
  API --> DB[(Postgres with RLS)]
  DB --> P[Profiles and consent]
  DB --> S[Safety: blocks and reports]
  DB --> L[Likes]
  MOD[Restricted moderation tools] --> API
```

The browser is untrusted. It may hold a Supabase publishable/anon key, but never a service-role key, age-provider secret, AI secret, or payment secret. All privileged writes and provider callbacks happen in trusted server-side code.

## Trust boundaries and rules

1. **Authentication is not age verification.** A signed-in account is not permitted into adult discovery until a trusted server callback records a current verified age-assurance result.
2. **Consent is separate from age verification.** A verified adult must explicitly consent to the processing and visibility of sensitive profile information. Store the consent text version and timestamp.
3. **Consent withdrawal takes effect immediately.** Discovery checks must stop returning the profile even if a stale visibility flag remains true. A separate asynchronous job may later set the flag false.
4. **No exact location.** The first profile model only permits an optional city. Do not collect GPS coordinates or publish a street-level location.
5. **Pseudonymous by default.** Handle and display name are public-facing identifiers. Do not require a legal name on the public profile.
6. **Blocking is mutual for discovery.** Either party blocking the other prevents both profile discovery and new likes in either direction.
7. **Moderation data is private.** Reporters can see their own submitted reports; only a separate audited moderation service can change review status or view reports across users.
8. **No inferred consent.** A like, match, previous activity, profile interest, or AI suggestion is not consent to an activity.
9. **Data minimization.** Do not store identity documents, biometric templates, detailed BDSM questionnaire answers, intimate media, or payment details in the first milestone.
10. **Deletion and retention must be designed before launch.** Auth deletion cascades profile, block, like and report rows; legal retention exceptions and report evidence retention need a reviewed policy before real user data is accepted.

## First milestone data contracts

### Profile
- `id`: Auth user UUID; never supplied as another user's ID by the browser.
- `handle`: unique alias, 3–24 characters, letters/numbers/underscore.
- `display_name`: 1–50 characters.
- `role`: dominant, sub, slave, switch, or other.
- `city`: optional broad city, max 100 characters.
- `bio`: optional, max 500 characters.
- `is_visible`: false by default; publishing requires verified age and active consent.
- `show_online_status`: false by default; do not expose presence until the user opts in.

### Consent
- Purpose is explicit and versioned.
- Grant and withdrawal events are timestamped.
- A new version of consent text requires a new grant event.
- A withdrawn consent record is not silently reactivated; a fresh grant must be recorded.

### Age assurance
- The browser cannot create or update a verified result.
- Trusted server-side code verifies the provider callback and writes the minimal status.
- Store provider reference/status and expiry only where needed; never retain raw identity documents or biometric data in the DOMINUS database.

### Blocks, reports and likes
- Users can create and remove their own blocks.
- Users can submit a report about another account but cannot set its moderation outcome.
- Users can create likes only toward a profile that is currently discoverable to them.
- No chat or media payload is part of this milestone.

## Required server endpoints (future implementation)

These are contracts to implement later, not live endpoints today.

| Operation | Auth | Server-side requirement |
|---|---|---|
| Start age check | Signed-in user | Create provider session; return provider redirect/session |
| Age callback | Provider signature | Verify signature, status, expiry and replay protection |
| Save consent | Signed-in verified adult | Validate exact current consent version |
| Create/update profile | Signed-in verified adult | Validate fields and consent before publish |
| Withdraw consent | Signed-in user | Record withdrawal and immediately suppress discovery |
| Submit report | Signed-in user | Rate limit, validate category, keep details private |
| Moderation action | Staff role only | Audited, restricted, never exposed to client |
| Delete account | Signed-in user | Revoke sessions and run documented deletion workflow |

## Product features deliberately deferred

- **Chat:** requires message authorization, abuse reporting, blocking semantics, retention, deletion, rate limits and moderation.
- **Images/video:** requires private object storage, signed access, upload scanning, content reporting, retention and deletion. Never use public buckets for intimate content.
- **INTELLIGENCE:** requires purpose-limited preference storage, explicit sharing controls, model-provider review, no use of boundaries as a prompt to bypass consent, and deletion controls.
- **DYNAMIC / remote tasks:** requires both-party agreement state, revocation, timestamps, evidence privacy and safe handling of uploaded files.
- **Findom/payments:** excluded until legal review and written payment-provider approval of the complete adult business model.

## Release gates

Do not invite real users until all are true:
- legal entity, privacy notices, processor agreements and EU hosting decisions are documented;
- GDPR special-category data legal basis, explicit consent and DPIA are reviewed by counsel;
- age-assurance provider is selected and its server callback is implemented;
- RLS is tested with at least two unrelated users and anonymous access;
- account deletion, retention, backups, restore, monitoring and incident response are tested;
- moderation and underage-report escalation processes are staffed and documented.
