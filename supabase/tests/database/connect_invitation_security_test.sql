begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(27);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('91000000-0000-4000-8000-000000000001','authenticated','authenticated','invite-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('91000000-0000-4000-8000-000000000002','authenticated','authenticated','invite-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('91000000-0000-4000-8000-000000000003','authenticated','authenticated','invite-c@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('91000000-0000-4000-8000-000000000004','authenticated','authenticated','invite-d@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('91000000-0000-4000-8000-000000000005','authenticated','authenticated','invite-e@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('91000000-0000-4000-8000-000000000006','authenticated','authenticated','invite-f@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('91000000-0000-4000-8000-000000000007','authenticated','authenticated','invite-g@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('91000000-0000-4000-8000-000000000008','authenticated','authenticated','invite-h@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('91000000-0000-4000-8000-000000000009','authenticated','authenticated','invite-i@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('91000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('91000000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('91000000-0000-4000-8000-000000000003','test-fixture','verified',now()),
 ('91000000-0000-4000-8000-000000000004','test-fixture','verified',now()),
 ('91000000-0000-4000-8000-000000000005','test-fixture','verified',now()),
 ('91000000-0000-4000-8000-000000000006','test-fixture','verified',now()),
 ('91000000-0000-4000-8000-000000000007','test-fixture','verified',now()),
 ('91000000-0000-4000-8000-000000000008','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('91000000-0000-4000-8000-000000000001','sensitive_profile','connect-invite-v1'),
 ('91000000-0000-4000-8000-000000000002','sensitive_profile','connect-invite-v1'),
 ('91000000-0000-4000-8000-000000000004','sensitive_profile','connect-invite-v1'),
 ('91000000-0000-4000-8000-000000000005','sensitive_profile','connect-invite-v1'),
 ('91000000-0000-4000-8000-000000000007','sensitive_profile','connect-invite-v1');

insert into public.profile_consents(user_id,purpose,consent_text_version,withdrawn_at)
values ('91000000-0000-4000-8000-000000000008','sensitive_profile','connect-invite-v1',now()),
 ('91000000-0000-4000-8000-000000000009','sensitive_profile','connect-invite-v1',null);

insert into public.profiles(id,handle,display_name,role,city,is_visible)
values
 ('91000000-0000-4000-8000-000000000001','invite_a_test','Invite A','dominant','Aalborg',true),
 ('91000000-0000-4000-8000-000000000002','invite_b_test','Invite B','sub','Aarhus',true),
 ('91000000-0000-4000-8000-000000000003','invite_c_test','Invite C','switch','Odense',true),
 ('91000000-0000-4000-8000-000000000004','invite_d_test','Invite D','switch','Odense',false),
 ('91000000-0000-4000-8000-000000000005','invite_e_test','Invite E','switch','Copenhagen',true),
 ('91000000-0000-4000-8000-000000000006','invite_f_test','Invite F','switch','Roskilde',true),
 ('91000000-0000-4000-8000-000000000007','invite_g_test','Invite G','switch','Aalborg',false),
 ('91000000-0000-4000-8000-000000000008','invite_h_test','Invite H','switch','Aalborg',true),
 ('91000000-0000-4000-8000-000000000009','invite_i_test','Invite I','switch','Aalborg',true);

-- Keep only exact fixture IDs available to the authenticated test role.
-- The profiles table itself intentionally has no direct SELECT grant.
create temporary table connect_invite_test_ids (
  user_id uuid primary key,
  public_id text not null
) on commit drop;
insert into connect_invite_test_ids(user_id,public_id)
select id,public_id from public.profiles
where id in (
 '91000000-0000-4000-8000-000000000002',
 '91000000-0000-4000-8000-000000000004',
 '91000000-0000-4000-8000-000000000005',
 '91000000-0000-4000-8000-000000000006',
 '91000000-0000-4000-8000-000000000007',
 '91000000-0000-4000-8000-000000000008',
 '91000000-0000-4000-8000-000000000009'
);
grant select on connect_invite_test_ids to authenticated;

set local role authenticated;
select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);

select extensions.lives_ok(
 $sql$insert into public.relationships(initiator_id,invitee_id)
   values('91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000002')$sql$,
 'visible verified consenting adult can send a direct invitation without a mutual like'
);

select extensions.lives_ok(
 $sql$insert into public.likes(sender_id,recipient_id)
   values('91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000002')$sql$,
 'visible consenting sender can send a Connect like'
);

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000003',true);
select extensions.throws_ok(
 $sql$insert into public.likes(sender_id,recipient_id)
   values('91000000-0000-4000-8000-000000000003','91000000-0000-4000-8000-000000000002')$sql$,
 '42501',
 'new row violates row-level security policy for table "likes"',
 'sender without active profile consent cannot send a Connect like'
);

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000004',true);
select extensions.throws_ok(
 $sql$insert into public.likes(sender_id,recipient_id)
   values('91000000-0000-4000-8000-000000000004','91000000-0000-4000-8000-000000000002')$sql$,
 '42501',
 'new row violates row-level security policy for table "likes"',
 'sender with a hidden profile cannot send a Connect like'
);

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $sql$insert into public.likes(sender_id,recipient_id)
   values('91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000004')$sql$,
 '42501',
 'new row violates row-level security policy for table "likes"',
 'a visible sender cannot send a Connect like to a hidden recipient'
);


select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $sql$insert into public.relationships(initiator_id,invitee_id)
   values('91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000004')$sql$,
 '42501',
 'new row violates row-level security policy for table "relationships"',
 'invitation to a hidden profile is rejected'
);

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000003',true);
select extensions.throws_ok(
 $sql$insert into public.relationships(initiator_id,invitee_id)
   values('91000000-0000-4000-8000-000000000003','91000000-0000-4000-8000-000000000002')$sql$,
 '42501',
 'new row violates row-level security policy for table "relationships"',
 'sender without active profile consent cannot invite'
);

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000002',true);
insert into public.blocks(blocker_id,blocked_id)
values('91000000-0000-4000-8000-000000000002','91000000-0000-4000-8000-000000000001');

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $sql$insert into public.relationships(initiator_id,invitee_id)
   values('91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000002')$sql$,
 '42501',
 'new row violates row-level security policy for table "relationships"',
 'a block in either direction prevents a direct invitation'
);

-- Capture exact IDs as the test owner; authenticated clients cannot enumerate them.
select set_config(
 'test.visible_target_public_id',
 (select public_id from connect_invite_test_ids where user_id='91000000-0000-4000-8000-000000000005'),
 true
);
select set_config(
 'test.hidden_target_public_id',
 (select public_id from connect_invite_test_ids where user_id='91000000-0000-4000-8000-000000000004'),
 true
);

select set_config(
 'test.no_consent_target_public_id',
 (select public_id from connect_invite_test_ids where user_id='91000000-0000-4000-8000-000000000006'),
 true
);

select set_config(
 'test.hidden_second_target_public_id',
 (select public_id from connect_invite_test_ids where user_id='91000000-0000-4000-8000-000000000007'),
 true
);

select set_config(
 'test.withdrawn_target_public_id',
 (select public_id from connect_invite_test_ids where user_id='91000000-0000-4000-8000-000000000008'),
 true
);

select set_config(
 'test.unverified_target_public_id',
 (select public_id from connect_invite_test_ids where user_id='91000000-0000-4000-8000-000000000009'),
 true
);

select set_config(
 'test.blocked_target_public_id',
 (select public_id from connect_invite_test_ids where user_id='91000000-0000-4000-8000-000000000002'),
 true
);

select extensions.lives_ok(
 $sql$select public.create_connect_invitation_by_public_id(
   current_setting('test.visible_target_public_id'),'dominant'
 )$sql$,
 'a visible, consenting, age-verified sender can invite a visible profile by exact DOMINUS ID'
);

select extensions.throws_ok(
 $sql$select public.create_connect_invitation_by_public_id(
   current_setting('test.visible_target_public_id'),null
 )$sql$,
 'P0001',
 'Invalid relationship role proposal',
 'a missing relationship role proposal is rejected instead of silently defaulting'
);

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000004',true);
select extensions.lives_ok(
 $sql$select public.create_connect_invitation_by_public_id(
   current_setting('test.hidden_second_target_public_id'),'slave'
 )$sql$,
 'a hidden, consenting, age-verified sender can invite another hidden profile by exact shared DOMINUS ID'
);

select extensions.is(
 (select count(*)::integer from public.lookup_profile_by_public_id(current_setting('test.hidden_second_target_public_id'))),
 1,
 'two hidden, consenting, age-verified users can find each other by exact shared DOMINUS ID'
);

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);
select extensions.lives_ok(
 $sql$select public.create_connect_invitation_by_public_id(
   current_setting('test.hidden_second_target_public_id'),'undefined'
 )$sql$,
 'an eligible sender can create an exact-ID invitation with the explicitly undefined relationship role'
);

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);
select extensions.lives_ok(
 $sql$select public.create_connect_invitation_by_public_id(
   current_setting('test.hidden_target_public_id'),'dominant'
 )$sql$,
 'a visible, consenting, age-verified sender can invite a hidden recipient by exact shared DOMINUS ID'
);

select extensions.is(
 (select count(*)::integer from public.lookup_profile_by_public_id(current_setting('test.hidden_target_public_id'))),
 1,
 'private-ID lookup resolves a hidden recipient when their exact DOMINUS ID is shared'
);

select extensions.is(
 (select count(*)::integer from public.lookup_profile_by_public_id(current_setting('test.visible_target_public_id'))),
 1,
 'private-ID lookup resolves an eligible visible profile'
);

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select count(*)::integer from public.lookup_profile_by_public_id(current_setting('test.visible_target_public_id'))),
 0,
 'a user without active profile consent cannot resolve a private DOMINUS ID'
);

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $sql$select public.create_connect_invitation_by_public_id(
   current_setting('test.no_consent_target_public_id'),'dominant'
 )$sql$,
 'P0001',
 'The shared DOMINUS ID is invalid or its owner is not eligible',
 'a visible sender cannot invite a recipient without active profile consent'
);
select extensions.is(
 (select count(*)::integer from public.lookup_profile_by_public_id(current_setting('test.no_consent_target_public_id'))),
 0,
 'private-ID lookup does not reveal a visible recipient without active profile consent'
);

select extensions.is(
 (select count(*)::integer from public.lookup_profile_by_public_id(current_setting('test.withdrawn_target_public_id'))),
 0,
 'private-ID lookup does not reveal a recipient after profile consent has been withdrawn'
);

select extensions.is(
 (select count(*)::integer from public.lookup_profile_by_public_id(current_setting('test.unverified_target_public_id'))),
 0,
 'private-ID lookup does not reveal a target without valid age verification'
);

select extensions.throws_ok(
 $sql$select public.create_connect_invitation_by_public_id(
   current_setting('test.unverified_target_public_id'),'dominant'
 )$sql$,
 'P0001',
 'The shared DOMINUS ID is invalid or its owner is not eligible',
 'private-ID invitations are rejected when the target is not age-verified'
);

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000009',true);
select extensions.throws_ok(
 $sql$select public.create_connect_invitation_by_public_id(
   current_setting('test.visible_target_public_id'),'dominant'
 )$sql$,
 'P0001',
 'Your age-verified profile and active consent are required',
 'private-ID invitations are rejected when the initiating user is not age-verified'
);


select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $sql$select public.create_connect_invitation_by_public_id(
   current_setting('test.withdrawn_target_public_id'),'dominant'
 )$sql$,
 'P0001',
 'The shared DOMINUS ID is invalid or its owner is not eligible',
 'private-ID invitations are rejected when the recipient has withdrawn profile consent'
);

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000003',true);
select extensions.throws_ok(
 $sql$select public.create_connect_invitation_by_public_id(
   current_setting('test.visible_target_public_id'),'dominant'
 )$sql$,
 'P0001',
 'Your age-verified profile and active consent are required',
 'private-ID invitations are rejected when the initiating user has no active profile consent'
);

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::integer from public.lookup_profile_by_public_id(current_setting('test.blocked_target_public_id'))),
 0,
 'private-ID lookup does not reveal a profile blocked in either direction'
);

select extensions.throws_ok(
 $sql$select public.create_connect_invitation_by_public_id(
   current_setting('test.blocked_target_public_id'),'dominant'
 )$sql$,
 'P0001',
 'This profile is not available for Connect',
 'private-ID invitations are rejected when a block exists in either direction'
);

reset role;
select * from extensions.finish();
rollback;
