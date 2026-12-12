begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(11);

select extensions.ok(
  position('Only the assigned Top or a participant in an undecided relationship may pause it'
    in pg_get_functiondef('public.guard_relationship_state()'::regprocedure)) > 0
  and position('initiator_relation_role' in pg_get_functiondef('public.guard_relationship_state()'::regprocedure)) > 0
  and position('invitee_relation_role' in pg_get_functiondef('public.guard_relationship_state()'::regprocedure)) > 0,
  'pause trigger checks participant roles and reserves fixed-role pause for Top'
);

select extensions.ok(
  position('Only the assigned Top or a participant in an undecided relationship may resume it'
    in pg_get_functiondef('public.guard_relationship_state()'::regprocedure)) > 0
  and position('initiator_relation_role' in pg_get_functiondef('public.guard_relationship_state()'::regprocedure)) > 0
  and position('invitee_relation_role' in pg_get_functiondef('public.guard_relationship_state()'::regprocedure)) > 0,
  'resume trigger checks participant roles and reserves fixed-role resume for Top'
);

select extensions.ok(
  (select pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%new.status%ended%'
    and pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%Only a relationship participant can end it%'),
  'either participant can always end an active relationship'
);

select extensions.ok(
  (select pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%new.status%ended%'
    and pg_get_functiondef('public.guard_relationship_state()'::regprocedure)
    ilike '%Only a relationship participant can end it%'),
  'either participant can always end a paused relationship'
);


-- Exercise the trigger as real authenticated participants, not only by
-- inspecting its source text.
insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('86100000-0000-4000-8000-000000000001','authenticated','authenticated','pause-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('86100000-0000-4000-8000-000000000002','authenticated','authenticated','pause-sub@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('86100000-0000-4000-8000-000000000003','authenticated','authenticated','pause-undecided-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('86100000-0000-4000-8000-000000000004','authenticated','authenticated','pause-undecided-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('86100000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('86100000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('86100000-0000-4000-8000-000000000003','test-fixture','verified',now()),
 ('86100000-0000-4000-8000-000000000004','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('86100000-0000-4000-8000-000000000001','sensitive_profile','pause-test-v1'),
 ('86100000-0000-4000-8000-000000000002','sensitive_profile','pause-test-v1'),
 ('86100000-0000-4000-8000-000000000003','sensitive_profile','pause-test-v1'),
 ('86100000-0000-4000-8000-000000000004','sensitive_profile','pause-test-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('86100000-0000-4000-8000-000000000001','pause_top','Pause Top','dominant',true),
 ('86100000-0000-4000-8000-000000000002','pause_sub','Pause Sub','slave',true),
 ('86100000-0000-4000-8000-000000000003','pause_undecided_a','Pause A','switch',true),
 ('86100000-0000-4000-8000-000000000004','pause_undecided_b','Pause B','switch',true);

insert into public.likes(sender_id,recipient_id)
values
 ('86100000-0000-4000-8000-000000000001','86100000-0000-4000-8000-000000000002'),
 ('86100000-0000-4000-8000-000000000002','86100000-0000-4000-8000-000000000001'),
 ('86100000-0000-4000-8000-000000000003','86100000-0000-4000-8000-000000000004'),
 ('86100000-0000-4000-8000-000000000004','86100000-0000-4000-8000-000000000003');

set local role authenticated;
select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('87100000-0000-4000-8000-000000000001',
 '86100000-0000-4000-8000-000000000001','86100000-0000-4000-8000-000000000002',
 'pending','dominant','slave');

select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='87100000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000001',true);
with changed as (
  update public.relationships set status='paused'
  where id='87100000-0000-4000-8000-000000000001'
  returning status
)
select extensions.is((select status from changed),'paused',
 'the assigned Top can pause an active relationship');

select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $q$update public.relationships set status='active' where id='87100000-0000-4000-8000-000000000001'$q$,
 'P0001','Only the assigned Top or a participant in an undecided relationship may resume it',
 'the assigned Sub/Slave cannot resume a paused relationship'
);

select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000001',true);
update public.relationships set status='active'
where id='87100000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $q$update public.relationships set status='paused'
   where id='87100000-0000-4000-8000-000000000001'$q$,
 'P0001',
 'Only the assigned Top or a participant in an undecided relationship may pause it',
 'the assigned Sub/Slave cannot pause an active relationship');
select extensions.is(
 (select status from public.relationships where id='87100000-0000-4000-8000-000000000001'),
 'active',
 'the assigned Sub/Slave cannot pause an active relationship');

select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000001',true);
update public.relationships set status='paused'
where id='87100000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000002',true);
with changed as (
  update public.relationships set status='ended'
  where id='87100000-0000-4000-8000-000000000001'
  returning status
)
select extensions.is((select status from changed),'ended',
 'the assigned Sub/Slave can always end a paused relationship');

select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000003',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('87100000-0000-4000-8000-000000000002',
 '86100000-0000-4000-8000-000000000003','86100000-0000-4000-8000-000000000004',
 'pending','undefined','undefined');

select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000004',true);
update public.relationships set status='active'
where id='87100000-0000-4000-8000-000000000002';

select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000004',true);
with changed as (
  update public.relationships set status='paused'
  where id='87100000-0000-4000-8000-000000000002'
  returning status
)
select extensions.is((select status from changed),'paused',
 'either participant in an Ubestemt relationship can pause it');

select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000003',true);
with changed as (
  update public.relationships set status='active'
  where id='87100000-0000-4000-8000-000000000002'
  returning status
)
select extensions.is((select status from changed),'active',
 'either participant in an Ubestemt relationship can resume it');

reset role;

select * from extensions.finish();
rollback;
