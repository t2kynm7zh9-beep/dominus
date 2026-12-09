begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(4);

select extensions.ok(
  (select pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%old.status = ''active'' and new.status = ''paused''%'
    and pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%old.initiator_relation_role=''dominant''%'
    and pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%old.invitee_relation_role=''dominant''%'
    and pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%Only the assigned Top or a participant in an undecided relationship may pause it%'),
  'only the assigned Top or either undecided participant can pause an active relationship'
);

select extensions.ok(
  (select pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%old.status = ''paused'' and new.status = ''active''%'
    and pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%Only the assigned Top or a participant in an undecided relationship may resume it%'),
  'only the assigned Top or either undecided participant can resume a paused relationship'
);

select extensions.ok(
  (select pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%old.status = ''active'' and new.status = ''ended''%'
    and pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%Only a relationship participant can end it%'),
  'either participant can always end an active relationship'
);

select extensions.ok(
  (select pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%old.status = ''paused'' and new.status = ''ended''%'
    and pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%Only a relationship participant can end it%'),
  'either participant can always end a paused relationship'
);

select * from extensions.finish();
rollback;
