begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(23);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('81000000-0000-4000-8000-000000000001','authenticated','authenticated','roulette-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('81000000-0000-4000-8000-000000000002','authenticated','authenticated','roulette-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('81000000-0000-4000-8000-000000000003','authenticated','authenticated','roulette-c@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('81000000-0000-4000-8000-000000000004','authenticated','authenticated','roulette-outsider@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('81000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('81000000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('81000000-0000-4000-8000-000000000003','test-fixture','verified',now()),
 ('81000000-0000-4000-8000-000000000004','test-fixture','verified',now());
insert into public.participant_boundary_consents(user_id,consent_text_version)
values
 ('81000000-0000-4000-8000-000000000001','dominus-boundaries-2026-12-v1'),
 ('81000000-0000-4000-8000-000000000002','dominus-boundaries-2026-12-v1'),
 ('81000000-0000-4000-8000-000000000003','dominus-boundaries-2026-12-v1'),
 ('81000000-0000-4000-8000-000000000004','dominus-boundaries-2026-12-v1');

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('81000000-0000-4000-8000-000000000001','sensitive_profile','roulette-lifecycle-v2'),
 ('81000000-0000-4000-8000-000000000002','sensitive_profile','roulette-lifecycle-v2'),
 ('81000000-0000-4000-8000-000000000003','sensitive_profile','roulette-lifecycle-v2'),
 ('81000000-0000-4000-8000-000000000004','sensitive_profile','roulette-lifecycle-v2');
insert into public.profiles(id,handle,display_name,role,city,is_visible)
values
 ('81000000-0000-4000-8000-000000000001','roulette_a_v2','Roulette A','dominant','Aalborg',true),
 ('81000000-0000-4000-8000-000000000002','roulette_b_v2','Roulette B','slave','Aarhus',true),
 ('81000000-0000-4000-8000-000000000003','roulette_c_v2','Roulette C','other','Odense',true),
 ('81000000-0000-4000-8000-000000000004','roulette_d_v2','Roulette D','other','Aalborg',true);
insert into public.likes(sender_id,recipient_id)
values
 ('81000000-0000-4000-8000-000000000001','81000000-0000-4000-8000-000000000002'),
 ('81000000-0000-4000-8000-000000000002','81000000-0000-4000-8000-000000000001'),
 ('81000000-0000-4000-8000-000000000001','81000000-0000-4000-8000-000000000003'),
 ('81000000-0000-4000-8000-000000000003','81000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select public.save_my_boundary_profile('[]'::jsonb,true);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select public.save_my_boundary_profile('[]'::jsonb,true);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select public.save_my_boundary_profile('[]'::jsonb,true);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000004',true);
select public.save_my_boundary_profile('[]'::jsonb,true);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);

insert into public.relationships(id,initiator_id,invitee_id,initiator_relation_role,invitee_relation_role)
values ('82000000-0000-4000-8000-000000000001',
 '81000000-0000-4000-8000-000000000001','81000000-0000-4000-8000-000000000002','dominant','slave');
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='82000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('82000000-0000-4000-8000-000000000002',
 '81000000-0000-4000-8000-000000000001','81000000-0000-4000-8000-000000000003','pending','undefined','undefined');
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
update public.relationships set status='active'
where id='82000000-0000-4000-8000-000000000002';

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select status from public.relationships where id='82000000-0000-4000-8000-000000000001'),
 'active','assigned Top/Sub relationship is active'
);
select extensions.is(
 (select status from public.relationships where id='82000000-0000-4000-8000-000000000002'),
 'active','undecided relationship is active'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $$select public.create_dominant_roulette_session('82000000-0000-4000-8000-000000000001','challenge','remote')$$,
 'P0001',
 'Roulette is available to both participants while undecided, or to the assigned Top',
 'assigned Slave cannot start Roulette'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select set_config('test.top_local_session',
 public.create_dominant_roulette_session('82000000-0000-4000-8000-000000000001','challenge','remote')::text,true);
select extensions.ok(current_setting('test.top_local_session')<>'','assigned Top can create a private-by-default Roulette result');
select extensions.is(
 (select status from public.roulette_sessions where id=current_setting('test.top_local_session')::uuid),
 'revealed','Top result is revealed to its creator'
);
select extensions.is(
 (select delivery_mode from public.roulette_sessions where id=current_setting('test.top_local_session')::uuid),
 'local','new result remains private until explicitly sent'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.top_local_session')::uuid),
 0,'assigned Slave cannot read a local Roulette result'
);
select extensions.is(
 (select count(*)::int from public.notifications where event_type='roulette_task'
  and source_id=current_setting('test.top_local_session')::uuid),
 0,'a local Roulette result creates no task notification'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select public.cancel_roulette_session(current_setting('test.top_local_session')::uuid);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select set_config('test.top_only_session',
 public.create_top_only_roulette_session('82000000-0000-4000-8000-000000000001','challenge')::text,true);
select extensions.ok(current_setting('test.top_only_session')<>'','assigned Top can create a private physical Roulette result');
select extensions.is(
 public.confirm_top_only_roulette_session(current_setting('test.top_only_session')::uuid,'accepted'),
 'accepted','Top-only activity starts only after explicit verbal confirmation'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.top_only_session')::uuid),
 0,'assigned Slave cannot read a Top-only physical session'
);
select extensions.ok(
 public.stop_active_top_only_roulette_session('82000000-0000-4000-8000-000000000001'),
 'either participant can stop a private physical activity without seeing its content'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select status from public.roulette_sessions where id=current_setting('test.top_only_session')::uuid),
 'stopped','private physical activity records the participant stop'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select set_config('test.undecided_a_session',
 public.create_dominant_roulette_session('82000000-0000-4000-8000-000000000002','challenge','remote')::text,true);
select extensions.ok(current_setting('test.undecided_a_session')<>'','first undecided participant can spin Roulette');
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.undecided_a_session')::uuid),
 0,'second undecided participant cannot read the first participant local result'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select public.cancel_roulette_session(current_setting('test.undecided_a_session')::uuid);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select set_config('test.undecided_c_session',
 public.create_dominant_roulette_session('82000000-0000-4000-8000-000000000002','challenge','remote')::text,true);
select extensions.ok(current_setting('test.undecided_c_session')<>'','second undecided participant has the same Roulette rights');
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.undecided_c_session')::uuid),
 1,'creator can read their own private result'
);
select extensions.ok(
 public.approve_roulette_and_send_task(current_setting('test.undecided_c_session')::uuid) is not null,
 'creator can explicitly deliver their local result to the active chat'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.undecided_c_session')::uuid),
 1,'other undecided participant can read the result only after explicit chat delivery'
);
select extensions.is(
 (select count(*)::int from public.notifications where recipient_id=auth.uid()
  and event_type='roulette_task' and source_id=current_setting('test.undecided_c_session')::uuid),
 1,'explicit Roulette delivery creates one recipient notification'
);
select extensions.is(
 public.respond_to_dominant_roulette_task(current_setting('test.undecided_c_session')::uuid,'accepted'),
 'accepted','recipient can accept a delivered Roulette task in chat'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select count(*)::int from public.notifications where recipient_id=auth.uid()
  and event_type='roulette_task_response' and source_id=current_setting('test.undecided_c_session')::uuid),
 1,'task creator receives the recipient response notification'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select set_config('test.pause_session',
 public.create_dominant_roulette_session('82000000-0000-4000-8000-000000000001','challenge','remote')::text,true);
update public.relationships set status='paused'
where id='82000000-0000-4000-8000-000000000001';
select extensions.is(
 (select status from public.roulette_sessions where id=current_setting('test.pause_session')::uuid),
 'cancelled','pausing the relationship cancels its in-flight private Roulette round'
);

reset role;
select * from extensions.finish();
rollback;
