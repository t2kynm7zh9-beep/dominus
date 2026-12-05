begin;
select plan(7);

select has_table('public', 'roulette_activity_pool', 'Roulette activity pool exists');

select is(
  (select count(*)::integer from public.roulette_activity_pool where active = true),
  35,
  'The reviewed starter pool contains 35 active activities'
);

select ok(
  not exists (
    select 1 from public.roulette_activity_pool
    where active = true
      and (
        completion_criteria is null
        or char_length(completion_criteria) not between 10 and 500
      )
  ),
  'Every active activity has a concrete completion criterion'
);

select ok(
  not exists (
    select 1 from public.roulette_activity_pool
    where active = true
      and description not like 'Sub %'
  ),
  'Every starter activity places Sub at the centre of the task description'
);

select ok(
  not exists (
    select 1 from public.roulette_activity_pool
    where active = true
      and (
        description ~* '(^|[^[:alpha:]])(Dominant|Dom)([^[:alpha:]]|$).{0,50}(perform|do|carry out|complete|execute)'
        or completion_criteria ~* '(^|[^[:alpha:]])(Dominant|Dom)([^[:alpha:]]|$).{0,50}(perform|do|carry out|complete|execute)'
      )
  ),
  'No starter activity makes the Dominant the task performer'
);

select ok(
  exists (
    select 1 from pg_indexes
    where schemaname = 'public'
      and tablename = 'roulette_sessions'
      and indexname = 'roulette_one_open_session_per_relationship'
      and indexdef like '%accepted%'
  ),
  'A mutually accepted activity remains the relationship active round'
);

select has_function(
  'public',
  'stop_roulette_session',
  array['uuid'],
  'Either participant can stop an accepted activity'
);

select * from finish();
rollback;
