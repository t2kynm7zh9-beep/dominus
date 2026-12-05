# DOMINUS — Product direction (working draft)

Status: brainstorm / working draft. This document captures product intent; it is not a locked specification. Keep existing safety, consent and access controls intact while prototyping.

## 1. Product experience

DOMINUS should feel simple and mobile-first. CONNECT should use a full-screen, Tinder-like profile card: the profile image is the primary surface, concise profile information overlays it, and key actions sit at the bottom. Avoid crowded menus and unnecessary steps.

When a user opens a matched/connected profile, show the available relationship tools in a clear bottom action area, subject to access and consent:
- Chat
- Roulette
- Rulesets
- Relationship details / tasks

The profile remains the central place to return to the relationship and its accepted agreements.

## 2. Connect intent and matching

A user may express one of three intentions:
- Ordinary interest, with no role request. A like remains private unless a mutual match occurs.
- Request the other person as the user's slave/submissive.
- Request the other person as the user's Dominant / Top / hersker or herskerinde.

When a role intention is sent, the recipient should see the exact request when that profile appears, for example: "Kevin ønsker at have dig som herskerinde." The recipient can accept it or propose a counter-role. A role pairing is not final until both people explicitly accept the same pairing. Ordinary matches can remain role-undetermined.

Keep these states distinct:
1. Match: mutual interest.
2. Connection: both parties have accepted a private connection.
3. Role agreement: both have accepted a specific role pairing.
4. Active relationship: a connection with the permissions needed to use agreed relationship tools.

## 3. Private Connect codes

Support private, code-based connection requests for people who already know each other, including two couples who want to connect within DOMINUS. Codes should be unpredictable, scoped to the intended purpose, time-limited, revocable and rate-limited. Do not turn a private code into a public directory or expose a user's email/identity.

A code request still requires explicit acceptance from the recipient. A code is not consent to a role, ruleset, chat or activity.

## 4. Rulesets

Either party can initiate a ruleset:
- The submissive can request one. The Top is taken directly to the ruleset questionnaire.
- The Top can proactively create a proposed ruleset for an existing match/connection.

In both cases, the ruleset remains a proposal until the submissive explicitly accepts it. The Top's proposal must not become active merely because it was created or sent. A decline or request for changes must be available.

Once accepted, the ruleset is visible from the relevant person's profile / relationship page and can be revisited at any time. Preserve version/history so participants can see what they accepted and when, and so changes require a new acceptance.

A relationship may have two independent contexts:
- Remote (participants are physically apart)
- In-person / physical (participants are together)

Both rulesets may coexist for the same relationship. The context must be selected when creating or editing rules; do not overwrite the other context.

## 5. Relationship overview and filtering

Provide a simple Tinder-like overview of connections, grouped by role:
- Slaves / submissives — username
- Dominants / Tops — username
- Undetermined — username

Provide filters for all, slaves/submissives, dominants/Tops and undetermined. If the role pairing is not mutually agreed, do not place a person in a definitive role group.

## 6. Roulette interaction and context

The wheel itself should be the primary spin control: tapping/clicking the wheel starts the spin. Do not require a separate spin button. Keep other controls, such as context selection and category, visually secondary.

The participant chooses:
- Remote
- In-person / physical

For Remote, both participants should see the wheel animate and receive the same result. The result should be synchronized by the server, not independently randomized in each browser. Both participants must separately be ready before reveal and separately accept or decline the revealed activity. A single decline ends the round. Either participant can stop an accepted activity.

For solo preview/demo, the wheel can be locally simulated, but it must be clearly labelled as a demo and must not create a real relationship, round, consent record or database activity.

## 7. Dynamic activity construction

An activity has one stable core action and optional modifiers.

**Core action (required):** a concrete action with the submissive participant as the central person performing or receiving it. Examples include cleaning a specified room or completing a defined service task.

**Optional modifiers (selected only when compatible with the participants' accepted boundaries):**
- Clothing / outfit
- Time limit or duration
- Approved equipment / accessories
- Location or setting
- Difficulty / number of repetitions
- Tone or presentation style

Example structure:
- Core action: "Slaven skal vaske gulvet i stuen."
- Modifiers: "iført aftalt stuepigekostume", "inden for 30 minutter", "med et på forhånd accepteret og sikkert tilbehør".
- Generated result combines the fixed action and selected modifiers into one clear task description.

The task must always state:
- Who performs/receives the action (the submissive participant)
- What exactly is done
- Where / which object or area is involved, if relevant
- Any selected duration or measurable limit
- A clear completion criterion
- A stop/decline route that never triggers punishment or a negative consequence

Never describe the Dominant as the active performer of the task. The Dominant may set an agreed framework, observe, give feedback or provide a pre-agreed reward; the submissive remains the grammatical and functional subject of the task.

## 8. Language and humiliation style

The desired product tone can include vulgar, strict and humiliating wording, but this must be an explicit, mutually agreed style setting rather than a default imposed on every user or every activity. Offer distinct tone levels, for example:
- Neutral / practical
- Strict / commanding
- Vulgar / humiliating (opt-in)

The ruleset should define which language is allowed, which words or themes are prohibited, and whether the tone applies to Roulette, tasks, chat prompts or all of them. A user must be able to withdraw consent or stop. Never infer consent to humiliation from a role label or prior activity.

## 9. Safety and privacy invariants

- Adult-only access must rely on actual age assurance before enabling real profiles, discovery, matching, relationship data or shared activities. A checkbox is not age verification.
- Match, connection, role agreement, ruleset acceptance and activity acceptance are separate consent events.
- Both participants can decline, pause, stop, block and report.
- No activity is mandatory. A stop or decline is never a failure and never causes a punishment.
- Validate activities against both participants' accepted boundaries before offering them.
- Remote and physical permissions are independent.
- Minimize sensitive data, keep private profiles private, and do not expose identity/contact details through Connect codes.
- Keep the solo preview isolated from real user data and database writes.

## 10. Suggested implementation sequence

1. Finalize the profile-first mobile navigation and clickable wheel interaction.
2. Build the role-intent and counterproposal state model for Connect.
3. Add relationship overview groups and role filters.
4. Add private, expiring Connect codes.
5. Build ruleset request/proposal/acceptance with separate Remote and physical versions.
6. Redesign Roulette around a stable action plus optional modifiers.
7. Add shared wheel synchronization and verify it with two independent accounts.
8. Add configurable tone and boundaries, then validate every generated/curated activity against them.

This is a working product direction. Do not weaken existing consent, age-assurance, moderation or security gates to make a demo appear complete.


## 11. Connected profile is the home for relationship features

The central navigation principle is: **all relationship-specific functionality lives under the profile of the person the user has Connected with.** CONNECT, DYNAMIC, Roulette, chat, rulesets and tasks remain distinct capabilities in the product, but should not feel like separate disconnected destinations.

A user can browse and discover profiles before connecting. Once a connection is mutually accepted, opening that person's profile becomes the relationship home. The profile should have a clean, mobile-first bottom action area or compact tab row for the relevant tools.

The connected profile should expose:
- **Overview:** profile image, alias, agreed role pairing (or "undetermined"), connection state and a concise relationship summary.
- **Chat:** the private conversation for this connection, with existing invitation/acceptance rules where required.
- **Rules:** all accepted rulesets for this connection, with separate Remote and physical versions, current version, history and the ability to propose changes.
- **Roulette:** the shared Roulette for this connection, with Remote / physical context, category, shared wheel animation, synchronized result, separate readiness and separate acceptance.
- **Tasks / DYNAMIC:** relationship invitations, accepted role agreement, proposed/accepted tasks, status, completion and stop controls.
- **Settings / safety:** pause or end connection, block, report, manage permissions and withdraw relevant consent.

Only show a feature when the relationship state and permissions allow it. For example, an unconnected profile must not show private chat or shared Roulette controls. A match alone must not silently activate a relationship or ruleset. A connected pair may still have an undetermined role pairing until both explicitly accept a role proposal.

## 12. Preserve existing capabilities; simplify the experience

The redesign is a navigation and experience simplification, not a feature reduction. The following capabilities remain part of DOMINUS:
- CONNECT profiles, discovery, ordinary private likes, mutual matches, role-intent proposals and counterproposals.
- Private Connect-code requests for people who already know one another, with explicit recipient acceptance.
- DYNAMIC relationship lifecycle, role agreement, pause/resume/end, and task proposal/accept/decline/complete/stop.
- Ruleset questionnaire, initiated by either participant, with explicit recipient acceptance and version history.
- Separate Remote and physical rulesets on the same connection.
- Shared Roulette categories, curated activity library, readiness, synchronized reveal, individual accept/decline, history and stop.
- Action-plus-modifiers activity construction, where the core action is required and optional settings can add clothing, duration, agreed accessories, location, difficulty and tone.
- Configurable language tone, including neutral, strict and vulgar/humiliating styles only when explicitly agreed in advance.
- INTELLIGENCE scenario creation with separate AI-processing consent, age-assurance checks, output validation and usage limits.
- Private chat, blocking, reporting and moderation workflows.
- Profile privacy, explicit profile-publication consent and private preferences.

The interface should make these capabilities easier to find rather than remove them. Avoid duplicating the same relationship action in multiple global sections. Global navigation should focus on a small number of destinations such as Discover, Connections, and the user's own Profile; opening a connection reveals its relationship-specific tools.

## 13. Relationship overview for multiple connections

The Connections screen should be a compact, Tinder-like list or card stack. Each connection should appear once and be grouped or filterable by the mutually agreed role pairing:
- Slaves / submissives
- Dominants / Tops
- Undetermined

A person with an unconfirmed role proposal remains under Undetermined until both accept the same pairing. Search and filters should allow the user to switch between all connections and each group. Opening any item leads to that person's connected-profile hub.

## 14. Connected profile information architecture

Suggested mobile layout:
1. Full-screen profile image / cover with alias, short bio and agreed role label.
2. A small connection status and context indicator.
3. Bottom actions: Chat, Roulette, Rules, Tasks. Keep icons and labels clear, avoid dense menus.
4. Each action opens a focused view within the same connection, with a persistent way back to the profile.
5. The Rules view includes a visible Remote / Physical switch; both sets can coexist.
6. The Roulette view includes a visible Remote / Physical switch and category selection; the wheel itself is the spin target.

Keep the interface responsive and accessible. The wheel must support tap/click and keyboard activation. On Remote rounds, both participants see the same server-selected result and synchronized state, not independent local random outcomes.


## 15. Icon-first profile actions (Tinder-inspired)

The connected profile must keep the person and profile image as the visual focus. Do not use large, full-width feature buttons for Chat, Roulette, Rules or Tasks on the profile screen.

Instead, use a compact bottom action dock with small, recognizable icons and short labels (or accessible labels on icon-only controls):
- Chat
- Roulette
- Rules
- Tasks

Design requirements:
- Keep the action dock visually light, restrained and consistent with the profile aesthetic.
- Use equal-sized tap targets with generous invisible hit areas, not oversized visual buttons. Aim for at least 44x44 CSS px touch targets.
- Use simple, consistent line icons; avoid emoji as the primary icon system.
- Provide accessible names, keyboard focus, and clear pressed/selected states.
- Show a subtle unread badge for chat and a restrained pending indicator for rules/tasks when relevant.
- Do not display actions that the current connection state or permissions do not allow; explain locked features without exposing private data.
- Tapping an icon opens the corresponding focused view within that same connection, with an unobtrusive back affordance to the connected profile.
- The profile image and identity remain dominant; avoid stacking large cards or multiple call-to-action buttons over the photo.
- On small screens, respect safe-area insets and avoid covering profile content with the dock.

The global app navigation should be similarly restrained. The profile action dock is the primary way to reach relationship tools, rather than a collection of large buttons or unrelated global feature tabs.
