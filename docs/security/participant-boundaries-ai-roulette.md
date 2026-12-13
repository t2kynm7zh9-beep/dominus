# DOMINUS: personal boundary lists, privacy and Roulette

Status: product direction accepted; forward migration is drafted on `feature/connect-card-polish`. It has not been applied to the staging database or production.

## Product behavior

A personal boundary list is an informational relationship reference, comparable to a ruleset. It helps participants understand each other's preferences and discuss activities; it is not a technical authorization engine.

- Each participant owns and edits only their own list.
- A saved draft is private to its owner.
- The owner explicitly chooses **Aktivér og del** before the other participant can see it.
- An activated list is returned only to the other participant in the relevant active relationship. It is not exposed through public profiles, discovery, search, or anonymous access.
- The owner can withdraw the list and its separate privacy consent. Withdrawal deletes the stored selections, marks the profile withdrawn, and immediately removes partner visibility.
- Personal list entries do not automatically block Roulette or other tasks. They are context for discussion, not a substitute for the recipient's decision on a specific task.
- There is no separate per-task soft-boundary approval flow. The normal task-level accept/decline action is the decision point.
- Declining or stopping a task does not itself create a point deduction or other automatic negative consequence.

## Database ownership and access

The model uses:

- `boundary_attribute_catalog`: server-maintained, versioned set of supported fields and values. Browser clients cannot add catalog entries.
- `participant_boundary_profiles`: one versioned profile per user, with draft/active/withdrawn state and an explicit `shared_with_partner` flag.
- `participant_boundary_items`: values owned by the profile owner. There is no hard/soft severity classifier in the informational model.
- `participant_boundary_consents`: separate, versioned privacy consent for storing this sensitive personal information.

Direct client writes to profile/item tables are not the write path. The authenticated owner saves through `save_my_boundary_profile` and withdraws through their own consent/profile withdrawal path. The relationship read RPC derives the other participant from the stored relationship; it does not accept a client-supplied owner ID. It checks the signed-in user, relationship membership/state, age assurance and relationship-content access before returning the partner's activated list.

RLS remains enabled. The owner can read their own profile and items; another participant cannot query those tables directly. The relationship RPC is executable only by authenticated users and returns only the other participant's explicitly shared active list. Anonymous users, public visitors and unrelated authenticated users are denied.

## Roulette and task enforcement

The shared Roulette eligibility function checks that an activity is active and has a complete, reviewed server-side classification. It no longer compares activity attributes with personal list values or requires an active personal boundary profile.

The central transition guard remains in place for delivery, local approval and acceptance. It continues to enforce:
- an active relationship;
- age assurance for both participants;
- a reviewed, correctly classified Roulette activity;
- the existing role, participant, block and relationship-content authorization rules enforced by the relevant RPCs and policies.

These platform and relationship controls are independent of personal preferences and must not be removed as part of this product change. No client-side filter is trusted as an authorization control.

The task recipient can accept or decline a delivered task. A decline changes the task response/status only. It must not call the point ledger or create a negative point entry. The point system remains available through explicit, reasoned ledger entries when enabled in the mutually accepted ruleset; it is not an automatic punishment for declining.

## Migration and validation

Forward migration: `20261212120000_informational_relationship_boundary_lists.sql`.

It:
1. adds the explicit partner-sharing flag;
2. replaces the profile-save and withdrawal functions to remove severity and preserve owner-only writes;
3. replaces Roulette eligibility with reviewed-activity classification only;
4. removes the profile-change trigger that cancelled open Roulette sessions;
5. retires the redundant per-task soft-boundary approval functions and tables;
6. retains the central relationship/age/activity transition guard; and
7. adds a participant-scoped read RPC for activated lists.

Historical migrations remain unchanged. The migration is included in the generated empty-project bootstrap. It must pass the complete clean-database pgTAP, frontend, AI and two-account browser CI workflow before any staging application.

Tests cover owner-only profile writes, private drafts, both relationship sharing directions, unrelated-user and anonymous denial, withdrawal, Roulette eligibility despite personal preferences, removal of approval APIs/tables, and a delivered task decline that creates no point deduction. The two-account browser scenario also verifies that a private draft is not visible and that activation makes the list visible to the partner.

## Non-negotiable invariants

- A participant edits, shares and withdraws only their own personal list.
- Public discovery and unrelated users never receive the list.
- A personal preference is not a technical Roulette blocker and does not create an extra approval ceremony.
- A task is a proposal; refusal or stopping is not itself punishable through automatic point deductions.
- Explicit point rewards and deductions remain available only under the accepted ruleset and through the existing authorized point ledger.
- Age assurance, active relationship, role permissions, block/report, privacy, RLS and legal/platform safety checks remain independent and enforced.
- No migration is applied to staging or production until CI and the required review gates pass.
