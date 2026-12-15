# Exact-head CI and live staging snapshot — 15 December 2026

## Exact documentation-head CI

Candidate branch: `release-candidate/staging-clean-2026-12-13`  
Exact documentation head: `d80d978ca156b8635f8f7a63501338c7ad1943a4`  
Pull request: [#22](https://github.com/t2kynm7zh9-beep/dominus/pull/22), Draft → `staging`.

Both workflows have now completed successfully on this exact head:

- Push workflow [49606611599](https://github.com/t2kynm7zh9-beep/dominus/actions/runs/49606611599): `frontend-syntax`, `intelligence-function-check`, and `database-tests` all succeeded.
- Pull-request workflow [49606623656](https://github.com/t2kynm7zh9-beep/dominus/actions/runs/49606623656): the same three jobs all succeeded.

This closes the exact-head CI wait recorded in the PR description. The exact head is a documentation-only refresh; it does not represent a new application-code change.

The immediately preceding application/test head `041db6efffd0739f2226fb66a549642e40ae1cb4` passed both push and PR workflows (runs `49605742484` and `49605755836`). Each database job completed 53 pgTAP files / 977 assertions, generated-bootstrap parity, migration immutability, and both independent two-account browser scenarios. The Help safety-pause test includes the corrected Top activation assertion and verifies the intended fixed-role Sub/Slave behavior.

## Read-only live staging observations

Project: `DOMINUS-STAGING` (`utbuyvkivhedzbvbgvvg`).

A fresh read-only check confirms the project is `ACTIVE_HEALTHY`; this is service health only and is not release approval.

The current live catalog still reports 62 public `SECURITY DEFINER` functions executable by `authenticated`. All 62 have an explicit function-level fixed `search_path` and reference `auth.uid()`; none are executable by `anon`. These are useful baseline controls, not proof of correct per-function authorization. Do not blanket-revoke the functions.

Focused live function inspection confirms two known candidate/live differences remain present on staging:
- `can_chat_with(uuid)` still requires both profiles to be publicly visible, including established relationship chats. Candidate migration `20261213140000_preserve_relationship_chat_when_profile_hidden_in_eligibility.sql` separates established relationship-chat eligibility from public discovery visibility.
- `set_relationship_gallery_access(uuid,boolean)` still has the older four-role implementation. Candidate migration `20261213190000_guard_remaining_relationship_controls_after_block.sql` applies durable relationship-access revocation and restricts control to the governing or undecided participant.

These are not permission to hot-patch staging. They must be addressed through the reviewed candidate migration plan after provenance and schema parity are established.

## Release blockers remain open

- Migration provenance: the current reconciliation snapshot records 40 candidate migration names without normalized ledger matches, five historical applied names without candidate source files, and two duplicated ledger names. These are provenance discrepancies, not proof that SQL effects are missing or safe to replay.
- Native schema-only dump of live staging and object-level comparison against a clean candidate database remain outstanding.
- Semantic review of all 62 authenticated-executable `SECURITY DEFINER` functions remains incomplete.
- Supabase Auth leaked-password protection remains disabled; email-confirmation and redirect settings require owner-controlled verification.
- Privacy/legal/retention/moderation sign-off and a real iPhone walkthrough with two synthetic accounts remain outstanding.

## Safety boundary

PR #22 remains Draft, open, and unmerged. No live staging DDL, grants, migration ledger, data, Auth setting, `main`, or production resource was changed by these checks. Do not merge or deploy until the migration provenance and native schema-parity gates are independently reconciled and the external beta gates are signed off.
