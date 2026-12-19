begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(12);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('65000000-0000-4000-8000-000000000001','authenticated','authenticated','undecided-pause-a@example.test','',now(),'{ "provider":"email","providers":["email"] }','{}',now(),now()),
 ('65000000-0000-4000-8000-000000000002','authenticated','authenticated','undecided-pause-b@example.test','',now(),'{ "provider":"email","providers":["email"] }','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('65000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('65000000-0000-4000-8000-000000000002','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('65000000-0000-4000-8000-000000000001','sensitive_profile','undecided-pause-v1'),
 ('65000000-0000-4000-8000-000000000002','sensitive_profile','undecided-pause-v1');

insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('65000000-0000-4000-8000-000000000001','undecided_pause_a','Ubestemt A','other',true),
 ('65000000-0000-4000-8000-000000000002','undecided_pause_b','Ubestemt B','other',true);

insert into public.likes(sender_id,recipient_id)
values
 ('65000000-0000-4000-8000-000000000001','65000000-0000-4000-8000-000000000002'),
 ('65000000-0000-4000-8000-000000000002','65000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','65000000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values (
 '66000000-0000-4000-8000-000000000001',
 '65000000-0000-4000-8000-000000000001',
 '65000000-0000-4000-8000-000000000002',
 'pending','undefined','undefined'
);

select set_config('request.jwt.claim.sub','65000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='66000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','65000000-0000-4000-8000-000000000001',true);
update public.relationships set status='paused'
where id='66000000-0000-4000-8000-000000000001';
select extensions.is(
 (select status from public.relationships where id='66000000-0000-4000-8000-000000000001'),
 'paused','the first Ubestemt participant can pause the shared relationship'
);

select set_config('request.jwt.claim.sub','65000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='66000000-0000-4000-8000-000000000001';
select extensions.is(
 (select status from public.relationships where id='66000000-0000-4000-8000-000000000001'),
 'active','the second Ubestemt participant can resume the shared relationship'
);

update public.relationships set status='paused'
where id='66000000-0000-4000-8000-000000000001';
select extensions.is(
 (select status from public.relationships where id='66000000-0000-4000-8000-000000000001'),
 'paused','the second Ubestemt participant can also pause the shared relationship'
);

select set_config('request.jwt.claim.sub','65000000-0000-4000-8000-000000000001',true);
update public.relationships set status='active'
where id='66000000-0000-4000-8000-000000000001';
select extensions.is(
 (select status from public.relationships where id='66000000-0000-4000-8000-000000000001'),
 'active','the first Ubestemt participant can also resume the shared relationship'
);

select set_config('request.jwt.claim.sub','65000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.activate_relationship_safety_pause('66000000-0000-4000-8000-000000000001'),
 'paused','either participant can activate the Help safety pause while the relationship is undecided'
);
select extensions.is(
 (select status from public.relationships where id='66000000-0000-4000-8000-000000000001'),
 'paused','the undecided Help safety pause immediately pauses shared activity'
);
select set_config('request.jwt.claim.sub','65000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.resume_relationship_safety_pause('66000000-0000-4000-8000-000000000001'),
 'active','either participant can resume the Help safety pause while the relationship is undecided'
);
select extensions.is(
 (select status from public.relationships where id='66000000-0000-4000-8000-000000000001'),
 'active','the undecided Help safety pause can be resumed by the other participant'
);
select extensions.is(
 public.activate_relationship_safety_pause('66000000-0000-4000-8000-000000000001'),
 'paused','the second participant can also activate the Help safety pause while undecided'
);
select set_config('request.jwt.claim.sub','65000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.resume_relationship_safety_pause('66000000-0000-4000-8000-000000000001'),
 'active','the first participant can resume the Help safety pause while undecided'
);
select extensions.is(
 (select status from public.relationships where id='66000000-0000-4000-8000-000000000001'),
 'active','the second undecided Help pause is fully resumed'
);


select set_config('request.jwt.claim.sub','65000000-0000-4000-8000-000000000002',true);
update public.relationships set status='paused'
where id='66000000-0000-4000-8000-000000000001';
select set_config('request.jwt.claim.sub','65000000-0000-4000-8000-000000000001',true);
update public.relationships set status='ended'
where id='66000000-0000-4000-8000-000000000001';
select extensions.is(
 (select status from public.relationships where id='66000000-0000-4000-8000-000000000001'),
 'ended','either Ubestemt participant can always end a paused relationship'
);

reset role;
select * from extensions.finish();
rollback;
