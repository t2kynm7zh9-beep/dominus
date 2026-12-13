begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(7);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('91000000-0000-4000-8000-000000000001','authenticated','authenticated','invite-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('91000000-0000-4000-8000-000000000002','authenticated','authenticated','invite-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('91000000-0000-4000-8000-000000000003','authenticated','authenticated','invite-c@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('91000000-0000-4000-8000-000000000004','authenticated','authenticated','invite-d@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('91000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('91000000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('91000000-0000-4000-8000-000000000003','test-fixture','verified',now()),
 ('91000000-0000-4000-8000-000000000004','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('91000000-0000-4000-8000-000000000001','sensitive_profile','connect-invite-v1'),
 ('91000000-0000-4000-8000-000000000002','sensitive_profile','connect-invite-v1'),
 ('91000000-0000-4000-8000-000000000004','sensitive_profile','connect-invite-v1');

insert into public.profiles(id,handle,display_name,role,city,is_visible)
values
 ('91000000-0000-4000-8000-000000000001','invite_a_test','Invite A','dominant','Aalborg',true),
 ('91000000-0000-4000-8000-000000000002','invite_b_test','Invite B','sub','Aarhus',true),
 ('91000000-0000-4000-8000-000000000003','invite_c_test','Invite C','switch','Odense',true),
 ('91000000-0000-4000-8000-000000000004','invite_d_test','Invite D','switch','Odense',false);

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

reset role;
select * from extensions.finish();
rollback;
