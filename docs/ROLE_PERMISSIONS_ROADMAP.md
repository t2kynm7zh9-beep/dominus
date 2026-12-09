# Role-specific permissions and feature roadmap

This document separates current role authority from ideas for future development. The role named `dominant` is the Top role (displayed as Herskerinde/Hersker where appropriate); the Sub/Slave role remains a separate participant role. Permissions must always follow the agreed relationship roles, never a profile preference.

## Current authority in the development branch

| Capability | Top | Sub / Slave |
|---|---|---|
| Roulette after roles are assigned | Create, configure, approve and explicitly deliver tasks | No Roulette controls; receive only tasks sent to chat |
| Roulette while both roles are undefined | Both participants have equal Top-level controls | Not applicable until roles are agreed |
| Rulesets | Propose rulesets and manage the Top-side workflow | Review, accept, decline, or request a ruleset |
| Delivered Roulette task | Send and follow status | Accept or decline in chat |
| Herskerindens control room | Private relationship-level task and ruleset overview | Not visible; retains the same task and ruleset rights as already agreed |
| Chat protocol | Set a 1–3 consecutive-message limit or temporary silence up to 24 hours | Uses chat within the agreed protocol; the app does not add a shortcut that breaks a configured silence |
| Role changes | Propose; cannot apply alone | Propose; cannot apply alone |
| Relationship exit and stop | Must respect either participant's stop/exit | Same rights to stop, pause, block, report and exit |

## High-value future capabilities

### 1. Herskerindens control room
Implemented in the development branch as a private, relationship-specific workspace. It includes the agreed chat protocol, role-change approvals, Roulette response counts and activity, ruleset versions, a permission-request center, shared schedule proposals and a metadata-only activity history. Private Roulette results remain subject to the existing creator-only visibility rules.

The dashboard is an organizer, not a way to silently create obligations. A task is visible to the recipient only after it is explicitly sent.

### 2. Permission requests
Implemented with relationship-scoped database records and RPC-only writes. The assigned Sub/Slave can submit a concrete request; the assigned Top can approve, decline or ask for clarification. The requester can provide a follow-up or withdraw an open request. Decisions are recorded and both participants can read the request history. The feature does not gate emergency action or personal autonomy.

### 3. Shared calendar and routines
Implemented with one-time appointment and recurring routine proposals. Either participant can propose an item, the other participant must explicitly accept or decline it, and either participant can cancel an accepted item. Recurring routines require a finite end date, limited to one year. Only accepted proposals become shared agreements.

### 3. Protocol modes
Participants can jointly define named modes such as everyday, remote, private meeting, or public setting. Each mode contains its own pre-approved rules. Switching modes must be visible, reversible, and within the boundaries already accepted by both.

### 4. Training and progression
A learning path with small, measurable exercises, reflection prompts and optional milestones. The Top can suggest or assign an exercise within agreed boundaries; the Sub/Slave can request a change, decline, or pause. Progress should reward learning and communication, not obedience at any cost.

### 5. Check-ins and aftercare
Scheduled wellbeing check-ins, post-activity reflection and optional aftercare reminders. Either participant can initiate a check-in. Private reflections remain private unless their author deliberately shares them.

### 6. Rewards and recognition
Optional, jointly agreed positive reinforcement such as milestones, privileges, appreciation notes or shared goals. Avoid financial pressure, debt, public shaming or punitive scoring.

### 7. Personal journal with selective sharing
A private journal for the Sub/Slave and a separate private journal for the Top. Entries are private by default; sharing is explicit and revocable. Neither role receives automatic access to the other's private notes.

## Non-negotiable safeguards

- No app feature can override a person's no, stop, pause, withdrawal of consent, or ability to leave a relationship.
- No remote control of devices, location tracking, financial accounts, medical decisions, employment, contacts, or access to emergency help.
- Communication limits must be time-bounded and visible. DOMINUS does not provide an in-chat STOP/HELP bypass that interrupts an agreed roleplay protocol. Consent can always be withdrawn in real life; no app setting can prevent a person from leaving, ending the relationship, or seeking outside help.
- Every permission change must be logged and auditable.
- The Sub/Slave retains control over personal data, account security, blocking, reporting and relationship exit.
- Role changes and changes to boundaries require explicit agreement; a Top-only action cannot silently expand the agreed scope.
