# DOMINUS — security and release checklist

This checklist is a release gate, not evidence that the checks have already passed.

## Database migration review

- [ ] Review all SQL migrations with a PostgreSQL/Supabase security specialist.
- [ ] Apply migrations to a disposable EU-region development project, never production first.
- [ ] Confirm RLS is enabled on every table containing user or moderation data.
- [ ] Confirm no anonymous role can read profiles, consent, verification, blocks, likes, or reports.
- [ ] Confirm age-assurance rows cannot be inserted or edited from the browser client.
- [ ] Confirm helper functions have fixed search paths and only intended EXECUTE grants.
- [ ] Confirm a profile cannot be created or made visible before server-verified age assurance and active explicit consent.
- [ ] Confirm withdrawing consent hides the profile and removes it from discovery immediately.
- [ ] Confirm either direction of a block prevents discovery and likes.
- [ ] Confirm users cannot read another user's private consent, age-assurance, block, or report records.
- [ ] Confirm report status and moderation fields cannot be changed by the reporting user.
- [ ] Confirm handles and profile text are length-limited and safely rendered as text, never trusted HTML.

## Required two-account access tests

Use separate test accounts A and B, plus an unauthenticated browser.

| Test | Expected result |
|---|---|
| Anonymous reads profiles | Denied |
| A creates profile without verified age | Denied |
| A creates profile without explicit consent | Denied |
| Verified + consenting A creates hidden profile | Allowed |
| A makes own profile visible | Allowed only while age verification and consent remain valid |
| B views visible eligible A | Allowed |
| B views hidden A | Denied |
| A blocks B | B cannot discover A or send a like to A |
| B blocks A | A cannot discover B or send a like to B |
| B reads A's consent or verification record | Denied |
| A reads B's report | Denied |
| A submits report about B | Allowed |
| A changes report moderation status | Denied |
| Consent withdrawn | A profile becomes unavailable in discovery |
| Expired age assurance | A profile cannot remain discoverable |

## Server-side work required before any public beta

- [ ] Choose and contract an age-assurance provider. Verify callback signatures server-side.
- [ ] Implement signup, login, account recovery, email verification, and session revocation.
- [ ] Add rate limits and abuse detection to signup, profile edits, likes, and reports.
- [ ] Build a restricted moderation console with audited staff access.
- [ ] Define retention, account deletion, backups, restore tests, and incident response.
- [ ] Add monitoring for credential stuffing, scraping, spam, harassment, and suspected underage accounts.
- [ ] Add privacy notices, consent text/versioning, data export and deletion workflows.
- [ ] Complete DPIA and legal review before processing special-category data.
- [ ] Review app-store, hosting, payment, and content-provider terms before selecting integrations.

## Explicit non-goals for this release

No chat, image/video upload, intimate media, AI preference inference, remote tasks, Findom, or payments. These need separate designs and reviews. Never place service-role credentials or provider secrets in frontend files.
