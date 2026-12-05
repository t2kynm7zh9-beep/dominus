-- Keep an accepted activity as the one active Roulette round for its relationship.
-- Either participant may stop it through stop_roulette_session; only then may a new round begin.

drop index if exists public.roulette_one_open_session_per_relationship;

create unique index roulette_one_open_session_per_relationship
  on public.roulette_sessions(relationship_id)
  where status in ('waiting','revealed','accepted');

comment on index public.roulette_one_open_session_per_relationship is
  'At most one waiting, revealed or mutually accepted Roulette activity may exist per relationship.';
