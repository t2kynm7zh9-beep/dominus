# Shared Roulette

Migrations: `202612040012_shared_roulette.sql`, `202612050015_roulette_activity_quality.sql`, `202612050016_roulette_cancelled_snapshot.sql`, `202612050017_roulette_stop_after_accept.sql`, `202612050018_roulette_stopped_snapshot.sql`, `202612050019_roulette_active_round_guard.sql`, `20261206130000_roulette_activity_expansion.sql`, `20261206140000_bind_roulette_to_ruleset.sql`, `20261206160000_roulette_optional_rulesets_and_role_permissions.sql`.

## User flow
1. A participant chooses an active DYNAMIC relationship and one of seven activity categories.
2. The first participant creates a round and is immediately marked ready.
3. The second participant opens Roulette, refreshes the status and independently marks ready.
4. Only after both readiness records exist does the database select one active curated activity and reveal it to both participants.
5. Each participant submits their own accept/decline decision. The activity becomes accepted only after both accept. A single decline ends the round.
6. Either participant can cancel an open round or stop an accepted activity at any time. A stopped activity remains in history with a neutral status. A new round can be started after the previous round is declined, cancelled or stopped. An accepted activity remains the active round until it is stopped.

The word “spin” is a shared reveal, not consent to perform the result. Consent is collected separately for every revealed activity. A revealed result includes a concrete completion criterion; choosing to decline or stop (including after acceptance) never counts as failure and never triggers a consequence.

## Categories and activity pool
Seven categories are seeded with 35 reviewed, low-intensity starter activities. Migration `20261206130000_roulette_activity_expansion.sql` expands the curated pool to 49 activities (seven per category): discipline, reward, challenge, service, mental, competition and surprise. Migration 015 adds a concrete completion criterion to every activity and revises the descriptions so the Sub/Slave is the central actor or recipient. Activities have a description, duration, intensity, delivery mode and measurable end condition. The expansion migration assigns every new activity an explicit `remote`, `in_person` or `hybrid` mode. CI quality checks assert seven active activities per category, valid metadata and Sub-centred task descriptions. Additions should be reviewed and introduced through migrations; the browser cannot write to the pool.

## Security and privacy
- Only members of an active relationship with current age assurance can create or reveal a round.
- Each participant can read sessions belonging to their relationship.
- Readiness and response tables are not directly readable by browser clients. The `get_my_roulette_state` RPC returns only the caller's own readiness and decision.
- The activity pool is not directly readable or writable by browser clients.
- Database functions enforce participant identity, active relationship state and mutual acceptance.
- A pause/end or expired age assurance prevents new readiness and acceptance.
- Both clients subscribe to realtime session changes. A manual refresh remains available if a client disconnects.

## Development setup
The Roulette Roulette migrations are appended to `supabase/setup_dev.sql` for a new empty development database. For the existing Supabase project, apply migrations 012 and 015–019 incrementally, after migrations 010, 011, 013 and 014 are installed. Report moderation is migration 020; direct Connect requests are migration 021. Never rerun the full bootstrap against an existing project.

## Remaining work
Realtime session updates and the accepted-round guard are implemented on this branch. A report-moderation panel and audited moderator workflow are now implemented on this branch. Before public use, add stale-round expiry/cleanup, define the operational moderation and escalation process, complete activity-pool governance, two-account end-to-end testing, and independent security review. Trusted age assurance is not yet integrated in the live product. Do not use real member data until that work is complete.


## Context-specific and top-only physical Roulette

Migration 023 adds a context selector. Remote rounds only draw from Remote or hybrid activities; physical rounds only draw from physical or hybrid activities. DYNAMIC rulesets are optional. Roulette is the spontaneous activity feature and can be used without creating any ruleset. DYNAMIC is the separate home for standing rules, agreed routines and recurring tasks. Both features are scoped to the same relationship, but neither depends on the other. Migration 032 removes the temporary ruleset binding and enforces relationship-specific Roulette permissions. Shared rounds still require both participants to mark ready and separately accept the revealed activity.

A Dominant may also choose a top-only physical result. The Dominant can run it on their own device while the other participant is physically present and does not need their own phone. No DYNAMIC ruleset is required. This is only a spontaneous suggestion: the Dominant explains the activity and obtains a clear verbal yes before confirming it in the app. A no ends the round without consequence. Any stop signal must be respected immediately. Top-only sessions remain in the creator's history.


## Context and privacy modes

Roulette distinguishes Remote from in-person activities. Physical top-only rounds do not require a DYNAMIC ruleset. They are private to the Dominant's device; the Dominant must explain the activity and obtain clear verbal acceptance before confirming it. The other participant can stop the activity verbally, and the Dominant can register that stop from their device. Stopping is immediate and never causes a penalty.


## Role permissions

Only the Dominant/top or a participant with an undefined role in the selected relationship can start a shared Roulette round. A Sub/Slave cannot create or spin a new round, but can independently accept or decline the revealed activity and can always stop an accepted activity. A Dominant may start private top-only physical Roulette on their own device while the other participant is present without using a phone. Private top-only rounds are restricted to the relationship's Dominant. Role checks are enforced by database functions using the roles stored on that specific relationship, not the general profile role.
