# Role-specific permissions and feature roadmap

This document separates current role authority from ideas for future development. The role named `dominant` is the governing-part role (displayed using the participant's chosen title, e.g. Hersker or Herskerinde); the Sub/Slave role remains a separate participant role. Permissions must always follow the agreed relationship roles, never a profile preference.

## Current authority in the development branch

| Capability | Governing part | Sub / Slave | Both Ubestemt |
|---|---|---|---|
| Roulette after roles are assigned | Create, configure, approve and explicitly deliver tasks | Receive tasks sent to chat; accept or decline | Not applicable once roles are fixed |
| Roulette while both roles are undefined | Equal exploratory governing-party controls for both | Not applicable until roles are agreed | Both can create and manage exploratory rounds |
| Rulesets | Author proposals and manage the governing-party workflow | Review, accept, decline, or request changes | Both can author and manage exploratory rulesets |
| Delivered Roulette task | Send and follow status | Accept or decline in chat | Either participant can respond while both remain Ubestemt |
| Control room | Full relationship-level workspace | Not visible; retains participant-side rights | Both have the same control-room access and controls |
| Chat protocol | Set a 1–3 consecutive-message limit or temporary silence up to 24 hours | Uses chat within the agreed protocol | Both can configure future Sub/Slave settings; neither is restricted while both remain Ubestemt |
| Relationship display names | Manage governing-party and Sub/Slave names | Uses the agreed names | Either participant can edit the shared prospective role names |
| Online presence | Chooses per active relationship whether to appear online; no last-active history | Cannot publish or control own online presence; can see the governing participant only when that participant has opted in for that relationship | Each participant controls their own visibility per relationship |
| Role changes | Propose; cannot apply alone | Propose; cannot apply alone | Either can propose; the other must explicitly approve |
| Relationship pause / resume | Controls pause and resume in a fixed role pairing | Cannot pause or resume the shared relationship state | Both participants can pause or resume while undecided |
| Relationship exit and safety | Either participant can end the relationship, block, report, and withdraw consent | Same rights to end, block, report, and withdraw consent | Same rights to end, block, report, and withdraw consent |

## High-value future capabilities

### 1. The governing participant's control room
Implemented in the development branch as a private, relationship-specific workspace. It includes the agreed chat protocol, role-change approvals, Roulette response counts and activity, ruleset versions, a permission-request center, shared schedule proposals and a metadata-only activity history. The assigned governing participant sees it in a fixed governing-part/Sub or governing-part/Slave relationship; while both participants are Ubestemt, both receive the same workspace access and exploratory controls. Private Roulette results remain subject to the existing creator-only visibility rules.

The dashboard is an organizer, not a way to silently create obligations. A task is visible to the recipient only after it is explicitly sent.

### 2. Permission requests
Implemented with relationship-scoped database records and RPC-only writes. In a fixed role pairing, the assigned Sub/Slave can submit a concrete request and the assigned governing participant can approve, decline or ask for clarification. The requester can provide a follow-up or withdraw an open request. Decisions are recorded and both participants can read the request history. If the roles change to Ubestemt while a request is awaiting clarification, the requester can still provide the requested follow-up. While both participants are Ubestemt, either may decide an already-pending request, but the fixed-role request workflow is not used to invent a hierarchy before roles are agreed. The feature does not gate personal autonomy.

### 3. Shared calendar and routines
Implemented with one-time appointment and recurring routine proposals. Either participant can propose an item, the other participant must explicitly accept or decline it, and either participant can cancel an accepted item. Recurring routines require a finite end date, limited to one year. Only accepted proposals become shared agreements.

### 3. Protocol modes
Participants can jointly define named modes such as everyday, remote, private meeting, or public setting. Each mode contains its own pre-approved rules. Switching modes must be visible, reversible, and within the boundaries already accepted by both.

### 4. Training and progression
A learning path with small, measurable exercises, reflection prompts and optional milestones. The governing participant can suggest or assign an exercise within agreed boundaries; the Sub/Slave can request a change, decline, or pause. Progress should reward learning and communication, not obedience at any cost.

### 5. Check-ins and aftercare
Scheduled wellbeing check-ins, post-activity reflection and optional aftercare reminders. Either participant can initiate a check-in. Private reflections remain private unless their author deliberately shares them.

### 6. Rewards and recognition
Optional, jointly agreed positive reinforcement such as milestones, privileges, appreciation notes or shared goals. Avoid financial pressure, debt, public shaming or punitive scoring.

### 7. Personal journal with selective sharing
A private journal for the Sub/Slave and a separate private journal for the governing participant. Entries are private by default; sharing is explicit and revocable. Neither role receives automatic access to the other's private notes.

## Non-negotiable safeguards

- No app feature can override a person's no, withdrawal of consent, or ability to leave a relationship. Either participant can always end the relationship, block, or report. In a fixed role pairing, the assigned governing participant controls the app's shared pause/resume state; while both are Ubestemt, both have equal pause/resume controls.
- No remote control of devices, location tracking, financial accounts, medical decisions, employment, contacts, or access to emergency help.
- Communication limits must be time-bounded and visible. DOMINUS does not provide an in-chat STOP/HELP bypass that interrupts an agreed roleplay protocol. App-level pause/resume authority does not restrict anyone from withdrawing consent in real life, ending the relationship, or seeking outside help.
- Every permission change must be logged and auditable.
- The Sub/Slave retains control over personal data, account security, blocking, reporting and relationship exit.
- Role changes and changes to boundaries require explicit agreement; a governing-party-only action cannot silently expand the agreed scope.


## Permission requests across role changes

- An open permission request is tied to the role pairing under which it was created. When both participants approve a new role pairing, any still-open request (pending or awaiting clarification) is marked `superseded` in the same transaction.
- Superseded requests remain visible in relationship history as **Forældet efter rolleafklaring**. They cannot be clarified, approved, declined, or withdrawn; participants create a new request under the current role pairing if the matter is still relevant.
- Completed, declined, or withdrawn requests are retained unchanged. Automatic superseding does not generate a misleading permission-decision notification.
