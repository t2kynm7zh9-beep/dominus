begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(10);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('93000000-0000-4000-8000-000000000001','authenticated','authenticated','rev-ruleset-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('93000000-0000-4000-8000-000000000002','authenticated','authenticated','rev-ruleset-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('93000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('93000000-0000-4000-8000-000000000002','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('93000000-0000-4000-8000-000000000001','sensitive_profile','revocation-policy-v1'),
 ('93000000-0000-4000-8000-000000000002','sensitive_profile','revocation-policy-v1');

insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('93000000-0000-4000-8000-000000000001','rev_ruleset_a','Revocation A','dominant',true),
 ('93000000-0000-4000-8000-000000000002','rev_ruleset_b','Revocation B','slave',true);

insert into public.likes(sender_id,recipient_id)
values
 ('93000000-0000-4000-8000-000000000001','93000000-0000-4000-8000-000000000002'),
 ('93000000-0000-4000-8000-000000000002','93000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','93000000-0000-4000-8000-000000000001',true);
insert into public.relationships(
 id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role
)
values (
 '93000000-0000-4000-8000-000000000010',
 '93000000-0000-4000-8000-000000000001',
 '93000000-0000-4000-8000-000000000002',
 'pending','dominant','slave'
);

select set_config('request.jwt.claim.sub','93000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='93000000-0000-4000-8000-000000000010';

reset role;
set local role authenticated;
-- Only the Sub/Slave participant may initiate a ruleset request.
select set_config('request.jwt.claim.sub','93000000-0000-4000-8000-000000000002',true);
insert into public.relationship_ruleset_requests(
 id,relationship_id,requested_by,requested_from,mode,status
) values (
 '93000000-0000-4000-8000-000000000020',
 '93000000-0000-4000-8000-000000000010',
 '93000000-0000-4000-8000-000000000002',
 '93000000-0000-4000-8000-000000000001',
 'remote','pending'
);
reset role;

insert into public.relationship_control_pause_periods(
 id,relationship_id,paused_at,resumed_at
) values (
 '93000000-0000-4000-8000-000000000030',
 '93000000-0000-4000-8000-000000000010',
 now(),null
);

set local role authenticated;
select set_config('request.jwt.claim.sub','93000000-0000-4000-8000-000000000001',true);
insert into public.blocks(blocker_id,blocked_id)
values (
 '93000000-0000-4000-8000-000000000001',
 '93000000-0000-4000-8000-000000000002'
);

select set_config('request.jwt.claim.sub','93000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::integer from public.relationship_ruleset_requests
  where id='93000000-0000-4000-8000-000000000020'),
 0,
 'blocked participant cannot read historical ruleset requests'
);
select extensions.is(
 (select count(*)::integer from public.relationship_control_pause_periods
  where id='93000000-0000-4000-8000-000000000030'),
 0,
 'blocked participant cannot read control-pause history'
);
select set_config('request.jwt.claim.sub','93000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::integer from public.relationship_ruleset_requests
  where id='93000000-0000-4000-8000-000000000020'),
 0,
 'blocker also loses access to historical ruleset requests'
);
select extensions.is(
 (select count(*)::integer from public.relationship_control_pause_periods
  where id='93000000-0000-4000-8000-000000000030'),
 0,
 'blocker also loses access to control-pause history'
);

select set_config('request.jwt.claim.sub','93000000-0000-4000-8000-000000000002',true);
update public.relationship_ruleset_requests
set status='accepted'
where id='93000000-0000-4000-8000-000000000020';
reset role;
select extensions.is(
 (select status from public.relationship_ruleset_requests
  where id='93000000-0000-4000-8000-000000000020'),
 'pending',
 'blocked participant cannot update a historical ruleset request'
);

delete from public.blocks
where blocker_id='93000000-0000-4000-8000-000000000001'
  and blocked_id='93000000-0000-4000-8000-000000000002';

set local role authenticated;
select set_config('request.jwt.claim.sub','93000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::integer from public.relationship_ruleset_requests
  where id='93000000-0000-4000-8000-000000000020'),
 0,
 'unblocking does not restore ruleset-request history access'
);
select extensions.is(
 (select count(*)::integer from public.relationship_control_pause_periods
  where id='93000000-0000-4000-8000-000000000030'),
 0,
 'unblocking does not restore control-pause history access'
);
select extensions.throws_ok(
 $tag$insert into public.relationship_ruleset_requests(
   id,relationship_id,requested_by,requested_from,mode,status
 ) values (
   '93000000-0000-4000-8000-000000000021',
   '93000000-0000-4000-8000-000000000010',
   '93000000-0000-4000-8000-000000000002',
   '93000000-0000-4000-8000-000000000001',
   'remote','pending'
 )$tag$,
 '42501',
 'new row violates row-level security policy for table "relationship_ruleset_requests"',
 'durably revoked relationship cannot create a new ruleset request after unblock'
);
select extensions.throws_ok(
 $q$select public.get_relationship_control_settings('93000000-0000-4000-8000-000000000010')$q$,
 'P0001',
 'Relationship participant access required',
 'unblocking does not restore control-settings access for the Sub/Slave participant'
);
select set_config('request.jwt.claim.sub','93000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $q$select public.get_relationship_control_settings('93000000-0000-4000-8000-000000000010')$q$,
 'P0001',
 'Relationship participant access required',
 'unblocking does not restore control-settings access for the Dominant participant'
);
reset role;

select * from extensions.finish();
rollback;
