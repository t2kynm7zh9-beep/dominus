# Shared Roulette

Migration: `202612040012_shared_roulette.sql`.

## User flow
1. A participant chooses an active DYNAMIC relationship and one of seven activity categories.
2. The first participant creates a round and is immediately marked ready.
3. The second participant opens Roulette, refreshes the status and independently marks ready.
4. Only after both readiness records exist does the database select one active curated activity and reveal it to both participants.
5. Each participant submits their own accept/decline decision. The activity becomes accepted only after both accept. A single decline ends the round.
6. Either participant can cancel an open round. A new round can be started after the previous round is resolved.

The word “spin” is a shared reveal, not consent to perform the result. Consent is collected separately for every revealed activity.

## Categories and activity pool
Seven categories are seeded with 35 reviewed, low-intensity starter activities: discipline, reward, challenge, service, mental, competition and surprise. Activities have a description, duration, intensity and delivery mode. Additions should be reviewed and introduced through migrations; the browser cannot write to the pool.

## Security and privacy
- Only members of an active relationship with current age assurance can create or reveal a round.
- Each participant can read sessions belonging to their relationship.
- Readiness and response tables are not directly readable by browser clients. The `get_my_roulette_state` RPC returns only the caller's own readiness and decision.
- The activity pool is not directly readable or writable by browser clients.
- Database functions enforce participant identity, active relationship state and mutual acceptance.
- A pause/end or expired age assurance prevents new readiness and acceptance.
- Both clients subscribe to realtime session changes. A manual refresh remains available if a client disconnects.

## Development setup
The migration is appended to `supabase/setup_dev.sql` for a new empty development database. For the existing Supabase project, apply migration 012 incrementally only after migrations 010 and 011 are installed. Never rerun the full bootstrap against an existing project.

## Remaining work
Before public use, add and test real-time updates, stale-round expiry/cleanup, moderation and activity-pool governance, and independent security review. Trusted age assurance is not yet integrated in the live product. Do not use real member data until that work is complete.
