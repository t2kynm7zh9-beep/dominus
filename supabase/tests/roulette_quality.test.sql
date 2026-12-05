begin;
select plan(5);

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
        description ~* '\\m(Dominant|Dom)\\M.{0,50}\\m(perform|do|carry out|complete|execute)\\M'
        or completion_criteria ~* '\\m(Dominant|Dom)\\M.{0,50}\\m(perform|do|carry out|complete|execute)\\M'
      )
  ),
  'No starter activity makes the Dominant the task performer'
);

select * from finish();
rollback;
