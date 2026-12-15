begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(14);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('86000000-0000-4000-8000-000000000001','authenticated','authenticated','role-change-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('86000000-0000-4000-8000-000000000002','authenticated','authenticated','role-change-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('86000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('86000000-0000-4000-8000-000000000002','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('86000000-0000-4000-8000-000000000001','sensitive_profile','role-change-test-v1'),
 ('86000000-0000-4000-8000-000000000002','sensitive_profile','role-change-test-v1');

insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('86000000-0000-4000-8000-000000000001','role_change_a','Role A','dominant',true),
 ('86000000-0000-4000-8000-000000000002','role_change_b','Role B','slave',true);

insert into public.likes(sender_id,recipient_id)
values
 ('86000000-0000-4000-8000-000000000001','86000000-0000-4000-8000-000000000002'),
 ('86000000-0000-4000-8000-000000000002','86000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('87000000-0000-4000-8000-000000000001',
 '86000000-0000-4000-8000-000000000001','86000000-0000-4000-8000-000000000002',
 'pending','dominant','slave');

select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='87000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $sql$select public.request_relationship_role_change('87000000-0000-4000-8000-000000000001',null)$sql$,
 'P0001',
 'Invalid role selection',
 'a NULL role choice cannot create a pending role-change proposal'
);
select set_config('test.role_request',
 public.request_relationship_role_change('87000000-0000-4000-8000-000000000001','undefined')::text,true);
select extensions.is(
 (select status from public.relationship_role_change_requests where id=current_setting('test.role_request')::uuid),
 'pending',
 'a participant can create a pending role-change request'
);
select extensions.is(
 (select initiator_relation_role||'/'||invitee_relation_role from public.relationships where id='87000000-0000-4000-8000-000000000001'),
 'dominant/slave',
 'requesting a role change does not change the active roles'
);
select extensions.throws_ok(
 $$update public.relationships set initiator_relation_role='undefined',invitee_relation_role='undefined' where id='87000000-0000-4000-8000-000000000001'$$,
 'P0001',
 'A role change requires explicit approval by the other participant',
 'participants cannot update active roles directly'
);
select extensions.throws_ok(
 $$select public.respond_relationship_role_change(current_setting('test.role_request')::uuid,'approve')$$,
 'P0001',
 'The other participant must respond',
 'the requester cannot approve their own role proposal'
);

select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 'select public.respond_relationship_role_change(current_setting(''test.role_request'')::uuid,null)',
 'P0001',
 'Unsupported response',
 'a NULL role-change response cannot be interpreted as approval'
);
select extensions.is(
 public.respond_relationship_role_change(current_setting('test.role_request')::uuid,'approve'),
 'approved',
 'the other participant can explicitly approve the role proposal'
);
select extensions.is(
 (select initiator_relation_role||'/'||invitee_relation_role from public.relationships where id='87000000-0000-4000-8000-000000000001'),
 'undefined/undefined',
 'the approved role pairing becomes active'
);
select extensions.ok(
 (select applied_at is not null and responded_by='86000000-0000-4000-8000-000000000002'::uuid
  from public.relationship_role_change_requests where id=current_setting('test.role_request')::uuid),
 'the approval records who approved and that the request was applied'
);

select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000002',true);
select set_config('test.role_request_two',
 public.request_relationship_role_change('87000000-0000-4000-8000-000000000001','dominant')::text,true);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.respond_relationship_role_change(current_setting('test.role_request_two')::uuid,'decline'),
 'declined',
 'the other participant can decline a role proposal'
);
select extensions.is(
 (select initiator_relation_role||'/'||invitee_relation_role from public.relationships where id='87000000-0000-4000-8000-000000000001'),
 'undefined/undefined',
 'declining leaves the active role pairing unchanged'
);

-- A durable block must not trap the recipient in a pending role proposal.
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000002',true);
select set_config('test.role_request_after_block',
 public.request_relationship_role_change('87000000-0000-4000-8000-000000000001','dominant')::text,true);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000001',true);
insert into public.blocks(blocker_id,blocked_id)
values ('86000000-0000-4000-8000-000000000001','86000000-0000-4000-8000-000000000002');
select extensions.throws_ok(
 $sql$select public.respond_relationship_role_change(current_setting('test.role_request_after_block')::uuid,'approve')$sql$,
 'P0001',
 'An active relationship is required',
 'a durable block prevents approval of a pending role proposal'
);
select extensions.is(
 public.respond_relationship_role_change(current_setting('test.role_request_after_block')::uuid,'decline'),
 'declined',
 'the recipient can safely decline a pending role proposal after blocking the requester'
);
select extensions.is(
 (select initiator_relation_role||'/'||invitee_relation_role from public.relationships where id='87000000-0000-4000-8000-000000000001'),
 'undefined/undefined',
 'post-block decline does not apply the proposed role pairing'
);

reset role;
select * from extensions.finish();
rollback;
