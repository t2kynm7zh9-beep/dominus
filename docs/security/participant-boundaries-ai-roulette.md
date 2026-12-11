# DOMINUS: canonical participant boundaries for AI and Roulette

Status: implementation design, branch-only. No database or production deployment is authorized by this document.

## Why this is a separate model

The free-text `answers.boundaries` and questionnaire answers in `relationship_rulesets` are human-readable agreement material, not an authorization source. Existing structured rules describe proposed relationship rules and must remain immutable historical snapshots. They must not be reinterpreted as current safety boundaries.

The current Roulette pool has no reviewed boundary attributes. The two session-creation RPCs select a random active row by category and mode. The Intelligence Edge Function accepts no relationship ID and therefore cannot resolve the two participants' current boundaries.

## Canonical data model

Introduce a participant-owned boundary profile, independent of relationship rulesets:

- `participant_boundary_profiles`: one current profile per auth user; monotonically increasing `version`, explicit `status` (draft/active/withdrawn), timestamps and owner. A profile is never edited by the other participant.
- `participant_boundary_items`: rows owned through the profile, each with a stable catalog key, a constrained value, and `severity` = `hard` or `soft`. Hard means never offer. Soft means a preference/limit that may only be used by a future, explicitly consented flow; it must never be treated as permission to cross a hard boundary.
- Profile writes must atomically advance the version. Withdrawal must remain available regardless of relationship pause/end/block, and must not require the other participant's approval.
- The active profile is private to its owner. The other participant may receive only the minimum evaluation result needed to filter an activity, never the owner's full private boundary list unless the owner explicitly shares it.

Use a server-owned, versioned boundary catalog. Do not accept arbitrary keys, labels, tags, or severity from the browser. Unknown keys/values, duplicate keys, malformed rows, absent profiles, and unsupported catalog versions fail closed for relationship-specific generation.

## Activity representation and evaluation

A free-text category such as `discipline`, `reward`, or `challenge` is not a boundary attribute.

Every fixed Roulette activity must have reviewed, server-maintained normalized attributes before it can be eligible. Do not infer these from its title or description at request time. Existing unclassified pool rows must be excluded until reviewed.

For AI, do not rely on model-authored tags as proof that generated prose respects boundaries. The robust route is to constrain generation to a reviewed library of atomic activity primitives, each with server-owned attributes, and let the model compose only those primitives. Validate the returned primitive IDs and reconstruct/validate the final activity server-side. If the model introduces an unrecognized action or text outside the constrained representation, reject the result. A secondary classifier can be defense in depth, not the source of truth.

One shared server-side evaluator must:
1. Load both participants from the active relationship, never from client-supplied user IDs.
2. Verify active relationship, age assurance, current consent, no block/revocation, and the correct interaction mode.
3. Load both participants' current active boundary profiles and versions.
4. Reject if either profile is absent, withdrawn, malformed, unsupported, or otherwise unavailable.
5. Reject an activity if any normalized attribute intersects either participant's hard boundaries.
6. Keep soft preferences separate; never let a Top's preference override Bund's hard boundary or vice versa.
7. Return only eligible activity IDs plus the exact two profile versions used.

## Stale proposal protection

Store the boundary-profile versions used when a Roulette proposal/session is created. Re-check both versions and the relationship/consent state at reveal, confirmation, and acceptance. If either participant changes or withdraws their profile, invalidate any pending proposal based on the old versions. Do not rewrite accepted ruleset history; accepted rulesets remain immutable snapshots.

A new request must not silently fall back to the existing unfiltered pool or context-free AI endpoint. Relationship-specific AI generation must require a valid relationship ID and resolve the two participants server-side. Generic generation without a relationship must not claim to be boundary-screened for a pair.

## Rollout sequence

1. Add tables, catalog constraints, RLS, owner-only writes, versioning, and database tests.
2. Add reviewed attributes to the fixed Roulette pool; keep unclassified rows ineligible.
3. Implement and test one shared evaluator with two-account fixtures.
4. Wire both Roulette creation paths and all later reveal/accept transitions to version checks.
5. Add a relationship-aware AI request, constrained primitive output, server reconstruction, and the same evaluator.
6. Add tests for hard-boundary filtering, soft preference separation, profile updates/withdrawal, stale proposals, missing/malformed profiles, pause, block, ended relationships, and both participant directions.
7. Only after local CI is green, consider staging. Production remains out of scope.

## Non-negotiable invariants

- Either participant controls only their own boundary data.
- A hard boundary from either participant excludes the activity.
- No role, relationship status, prior acceptance, or Top-side setting overrides a hard boundary.
- Bund's ability to decline, pause, stop, leave, block, report, and withdraw consent remains intact.
- Existing ruleset questionnaire/free text is never parsed as machine-enforceable consent.
- No migration is applied to staging or production as part of the design phase.
