begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(9);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('84000000-0000-4000-8000-000000000001','authenticated','authenticated','roulette-visibility-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('84000000-0000-4000-8000-000000000002','authenticated','authenticated','roulette-visibility-slave@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('84000000-0000-4000-8000-000000000003','authenticated','authenticated','roulette-visibility-neutral@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('84000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('84000000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('84000000-0000-4000-8000-000000000003','test-fixture','verified',now());
insert into public.participant_boundary_consents(user_id,consent_text_version)
values
 ('84000000-0000-4000-8000-000000000001','dominus-boundaries-2026-12-v1'),
 ('84000000-0000-4000-8000-000000000002','dominus-boundaries-2026-12-v1'),
 ('84000000-0000-4000-8000-000000000003','dominus-boundaries-2026-12-v1');
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('84000000-0000-4000-8000-000000000001','sensitive_profile','roulette-visibility-v1'),
 ('84000000-0000-4000-8000-000000000002','sensitive_profile','roulette-visibility-v1'),
 ('84000000-0000-4000-8000-000000000003','sensitive_profile','roulette-visibility-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('84000000-0000-4000-8000-000000000001','visibility_top','Top','dominant',true),
 ('84000000-0000-4000-8000-000000000002','visibility_slave','Slave','slave',true),
 ('84000000-0000-4000-8000-000000000003','visibility_neutral','Neutral','other',true);
insert into public.likes(sender_id,recipient_id)
values
 ('84000000-0000-4000-8000-000000000001','84000000-0000-4000-8000-000000000002'),
 ('84000000-0000-4000-8000-000000000002','84000000-0000-4000-8000-000000000001'),
 ('84000000-0000-4000-8000-000000000001','84000000-0000-4000-8000-000000000003'),
 ('84000000-0000-4000-8000-000000000003','84000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','84000000-0000-4000-8000-000000000001',true);
select public.save_my_boundary_profile('[]'::jsonb,true);
select set_config('request.jwt.claim.sub','84000000-0000-4000-8000-000000000002',true);
select public.save_my_boundary_profile('[]'::jsonb,true);
select set_config('request.jwt.claim.sub','84000000-0000-4000-8000-000000000003',true);
select public.save_my_boundary_profile('[]'::jsonb,true);
select set_config('request.jwt.claim.sub','84000000-0000-4000-8000-000000000001',true);

insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values
 ('85000000-0000-4000-8000-000000000001','84000000-0000-4000-8000-000000000001','84000000-0000-4000-8000-000000000002','pending','dominant','slave'),
 ('85000000-0000-4000-8000-000000000002','84000000-0000-4000-8000-000000000001','84000000-0000-4000-8000-000000000003','pending','undefined','undefined');

select set_config('request.jwt.claim.sub','84000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active' where id='85000000-0000-4000-8000-000000000001';
select set_config('request.jwt.claim.sub','84000000-0000-4000-8000-000000000003',true);
update public.relationships set status='active' where id='85000000-0000-4000-8000-000000000002';

select set_config('request.jwt.claim.sub','84000000-0000-4000-8000-000000000001',true);
select set_config('test.dominant_session_id',
 public.create_dominant_roulette_session('85000000-0000-4000-8000-000000000001','challenge','remote')::text,true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.dominant_session_id')::uuid),
 1,
 'Top can read the result of a Top-led spin'
);

select set_config('request.jwt.claim.sub','84000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.dominant_session_id')::uuid),
 0,
 'Slave cannot read Roulette session rows and receives approved tasks in chat'
);
select extensions.throws_ok(
 $fn$select * from public.get_my_pending_roulette_tasks('85000000-0000-4000-8000-000000000001')$fn$,
 '42501',
 'permission denied for function get_my_pending_roulette_tasks',
 'Slave cannot call the legacy pre-approval task disclosure RPC'
);
select extensions.ok(
 not has_function_privilege('authenticated','public.get_my_pending_roulette_tasks(uuid)','execute'),
 'the legacy pre-approval task disclosure RPC is unavailable to authenticated users'
);

select set_config('request.jwt.claim.sub','84000000-0000-4000-8000-000000000001',true);
select set_config('test.neutral_session_id',
 public.create_dominant_roulette_session('85000000-0000-4000-8000-000000000002','challenge','remote')::text,true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.neutral_session_id')::uuid),
 1,
 'an undecided participant can read their own private Roulette result'
);

select set_config('request.jwt.claim.sub','84000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.neutral_session_id')::uuid),
 0,
 'the other undecided participant cannot read a local result before delivery'
);

select set_config('request.jwt.claim.sub','84000000-0000-4000-8000-000000000001',true);
select extensions.ok(
 public.approve_roulette_and_send_task(current_setting('test.neutral_session_id')::uuid) is not null,
 'an undecided creator can explicitly send their result to the active chat'
);
select set_config('request.jwt.claim.sub','84000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.neutral_session_id')::uuid),
 1,
 'both undecided participants can read the result only after explicit chat delivery'
);

select set_config('request.jwt.claim.sub','84000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where relationship_id='85000000-0000-4000-8000-000000000002'),
 0,
 'a participant cannot read another relationship Roulette session'
);

reset role;
select * from extensions.finish();
rollback;
