begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(4);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('62000000-0000-4000-8000-000000000001','authenticated','authenticated','undecided-controls-a@example.test','',now(),'{ "provider":"email","providers":["email"] }','{}',now(),now()),
 ('62000000-0000-4000-8000-000000000002','authenticated','authenticated','undecided-controls-b@example.test','',now(),'{ "provider":"email","providers":["email"] }','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('62000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('62000000-0000-4000-8000-000000000002','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('62000000-0000-4000-8000-000000000001','sensitive_profile','undecided-chat-controls-v1'),
 ('62000000-0000-4000-8000-000000000002','sensitive_profile','undecided-chat-controls-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('62000000-0000-4000-8000-000000000001','undecided_controls_a','Ubestemt A','other',true),
 ('62000000-0000-4000-8000-000000000002','undecided_controls_b','Ubestemt B','other',true);
insert into public.likes(sender_id,recipient_id)
values
 ('62000000-0000-4000-8000-000000000001','62000000-0000-4000-8000-000000000002'),
 ('62000000-0000-4000-8000-000000000002','62000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','62000000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('64000000-0000-4000-8000-000000000001',
 '62000000-0000-4000-8000-000000000001',
 '62000000-0000-4000-8000-000000000002',
 'pending','undefined','undefined');

select set_config('request.jwt.claim.sub','62000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='64000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','62000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.update_submissive_chat_controls('64000000-0000-4000-8000-000000000001',2::smallint)->>'submissive_message_limit',
 '2',
 'the first undecided participant can configure the future Sub/Slave message limit'
);

select set_config('request.jwt.claim.sub','62000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.update_submissive_chat_controls('64000000-0000-4000-8000-000000000001',1::smallint)->>'submissive_message_limit',
 '1',
 'the second undecided participant has the same chat-control permission'
);

select set_config('request.jwt.claim.sub','62000000-0000-4000-8000-000000000001',true);
select extensions.ok(
 public.set_submissive_chat_silence('64000000-0000-4000-8000-000000000001',5) > clock_timestamp(),
 'either undecided participant can set a timed Skammekrog for a future Sub/Slave role'
);

select set_config('request.jwt.claim.sub','62000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.set_submissive_chat_silence('64000000-0000-4000-8000-000000000001',0),
 null::timestamptz,
 'the other undecided participant can also lift the timed Skammekrog'
);

reset role;
select * from extensions.finish();
rollback;
