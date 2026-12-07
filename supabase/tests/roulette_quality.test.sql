begin;
select plan(11);

select has_table('public', 'roulette_activity_pool', 'Roulette activity pool exists');

select is(
  (select count(*)::integer from public.roulette_activity_pool where active = true),
  49,
  'The reviewed activity pool contains 49 active activities'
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
  'Every activity places Sub at the centre of the task description'
);

select ok(
  not exists (
    select 1 from public.roulette_activity_pool
    where active = true
      and (
        completion_criteria !~* '\\m(Sub|Slave|Slaven)\\M'
        or char_length(completion_criteria) < 10
      )
  ),
  'Every completion criterion explicitly identifies the Sub or Slave as the actor'
);

select ok(
  not exists (
    select 1 from public.roulette_activity_pool
    where active = true
      and (
        description ~* '\\m(Dominant|Dom)\\M.{0,60}\\m(does|performs|completes|executes|writes|sends|prepares|cleans|serves|gør|udfører|gennemfører|skriver|sender|forbereder|rengør|serverer)\\M'
        or completion_criteria ~* '\\m(Dominant|Dom)\\M.{0,60}\\m(does|performs|completes|executes|writes|sends|prepares|cleans|serves|gør|udfører|gennemfører|skriver|sender|forbereder|rengør|serverer)\\M'
      )
  ),
  'Neither description nor completion criterion assigns task performance to the Dominant'
);

select is(
  (select count(*)::integer
   from (
     select category
     from public.roulette_activity_pool
     where active = true
     group by category
     having count(*) <> 7
   ) uneven_categories),
  0,
  'Every Roulette category has exactly seven active activities'
);

select ok(
  not exists (
    select 1 from public.roulette_activity_pool
    where active = true
      and (
        duration_minutes not between 5 and 90
        or intensity not in ('low','moderate')
        or mode not in ('remote','in_person','hybrid')
      )
  ),
  'All active activities have valid duration, intensity and delivery mode'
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
