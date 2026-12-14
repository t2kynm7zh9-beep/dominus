begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(79);

insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values
 ('86000000-0000-4000-8000-000000000001','authenticated','authenticated','roulette-delivery-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('86000000-0000-4000-8000-000000000002','authenticated','authenticated','roulette-delivery-slave@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('86000000-0000-4000-8000-000000000003','authenticated','authenticated','roulette-delivery-undecided-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('86000000-0000-4000-8000-000000000004','authenticated','authenticated','roulette-delivery-undecided-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
select id,'test-fixture','verified',now() from auth.users
where id::text like '86000000-0000-4000-8000-00000000000_';

insert into public.participant_boundary_consents(user_id,consent_text_version)
select id,'dominus-boundaries-2026-12-v1' from auth.users
where id::text like '86000000-0000-4000-8000-00000000000_';

set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000001',true);
select public.save_my_boundary_profile('[]'::jsonb,true);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000002',true);
select public.save_my_boundary_profile('[]'::jsonb,true);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select public.save_my_boundary_profile('[]'::jsonb,true);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select public.save_my_boundary_profile('[]'::jsonb,true);
reset role;

insert into public.profile_consents(user_id,purpose,consent_text_version)
select id,'sensitive_profile','roulette-delivery-v1' from auth.users
where id::text like '86000000-0000-4000-8000-00000000000_';

insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('86000000-0000-4000-8000-000000000001','delivery_top','Delivery Top','dominant',true),
 ('86000000-0000-4000-8000-000000000002','delivery_slave','Delivery Slave','slave',true),
 ('86000000-0000-4000-8000-000000000003','delivery_undecided_a','Undecided A','other',true),
 ('86000000-0000-4000-8000-000000000004','delivery_undecided_b','Undecided B','other',true);

insert into public.likes(sender_id,recipient_id)
values
 ('86000000-0000-4000-8000-000000000001','86000000-0000-4000-8000-000000000002'),
 ('86000000-0000-4000-8000-000000000002','86000000-0000-4000-8000-000000000001'),
 ('86000000-0000-4000-8000-000000000003','86000000-0000-4000-8000-000000000004'),
 ('86000000-0000-4000-8000-000000000004','86000000-0000-4000-8000-000000000003');

set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('87000000-0000-4000-8000-000000000001','86000000-0000-4000-8000-000000000001','86000000-0000-4000-8000-000000000002','pending','dominant','slave');

select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('87000000-0000-4000-8000-000000000002','86000000-0000-4000-8000-000000000003','86000000-0000-4000-8000-000000000004','pending','undefined','undefined');

select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active' where id='87000000-0000-4000-8000-000000000001';
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
update public.relationships set status='active' where id='87000000-0000-4000-8000-000000000002';

-- Fixed roles: a Top spin remains private until the sender explicitly chooses chat.
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000001',true);
select set_config('test.fixed_session',
 public.create_dominant_roulette_session_with_options('87000000-0000-4000-8000-000000000001','challenge','in_person','{"clothing":"Behageligt tøj","equipment":"Ingen","timeframe":"15 minutter"}'::jsonb)::text,true);
select extensions.is(
 (select delivery_mode from public.roulette_sessions where id=current_setting('test.fixed_session')::uuid),
 'local',
 'new Dominant-led physical spins default to creator-private delivery'
);
select extensions.is(
 (select task_options->>'clothing' from public.roulette_sessions where id=current_setting('test.fixed_session')::uuid),
 'Behageligt tøj',
 'prerequisites are stored atomically before the private spin is revealed'
);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.fixed_session')::uuid),
 1,
 'the creator can read their own private result'
);

select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.fixed_session')::uuid),
 0,
 'the assigned Slave cannot read a local result row'
);
select extensions.throws_ok(
 $fn$select * from public.get_my_pending_roulette_tasks('87000000-0000-4000-8000-000000000001')$fn$,
 '42501',
 'permission denied for function get_my_pending_roulette_tasks',
 'the assigned Slave cannot call the legacy pre-approval task disclosure RPC'
);
select extensions.throws_ok(
 $$select public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000001','challenge','remote')$$,
 'P0001',
 'Roulette is available to both participants while undecided, or to the assigned Top',
 'an assigned Slave cannot create a Roulette round'
);

select extensions.throws_ok(
 $$select public.update_dominant_roulette_options(current_setting('test.fixed_session')::uuid,'{}'::jsonb)$$,
 'P0001',
 'Only the creator may adjust an unsent Roulette task',
 'an assigned Slave cannot change the Top-created task options'
);
select extensions.throws_ok(
 $$select public.approve_roulette_local_task(current_setting('test.fixed_session')::uuid)$$,
 'P0001',
 'Only the creator can approve an unsent local physical task',
 'an assigned Slave cannot approve a creator-private physical task'
);
select extensions.throws_ok(
 $$select public.approve_roulette_and_send_task(current_setting('test.fixed_session')::uuid)$$,
 'P0001',
 'Only the creator can explicitly send an unsent revealed task',
 'an assigned Slave cannot send the Top-created task to chat'
);
select extensions.throws_ok(
 $$select public.cancel_roulette_session(current_setting('test.fixed_session')::uuid)$$,
 'P0001',
 'Roulette session not found',
 'an assigned Slave cannot cancel the Top private Roulette round'
);
select extensions.throws_ok(
 $$select public.create_top_only_roulette_session('87000000-0000-4000-8000-000000000001','challenge')$$,
 'P0001',
 'Only the assigned Top or an undecided participant may start private top-only Roulette',
 'an assigned Slave cannot invoke the private Roulette creation RPC'
);
select extensions.throws_ok(
 $fn$select * from public.get_my_roulette_state(current_setting('test.fixed_session')::uuid)$fn$,
 'P0001',
 'Roulette session not found',
 'an assigned Slave cannot query the private Roulette state RPC'
);


select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000001',true);
select extensions.ok(
 public.approve_roulette_local_task(current_setting('test.fixed_session')::uuid) is not null,
 'Top can explicitly approve a private physical task'
);
select extensions.is(
 (select count(*)::int from public.chat_messages where roulette_session_id=current_setting('test.fixed_session')::uuid),
 0,
 'private approval creates no chat message or notification'
);
select extensions.is(
 (select delivery_mode from public.roulette_sessions where id=current_setting('test.fixed_session')::uuid),
 'local',
 'local approval keeps the round private until an explicit send'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.fixed_session')::uuid),
 0,
 'the assigned Slave still cannot read the round after local approval'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000001',true);
select extensions.ok(
 public.approve_roulette_and_send_task(current_setting('test.fixed_session')::uuid) is not null,
 'Top can later explicitly send the private task to chat'
);
select extensions.is(
 (select count(*)::int from public.chat_messages where roulette_session_id=current_setting('test.fixed_session')::uuid),
 1,
 'explicit chat approval creates exactly one task message'
);
select extensions.ok(
 (select body like '%Påklædning: Behageligt tøj%' from public.chat_messages where roulette_session_id=current_setting('test.fixed_session')::uuid),
 'the approved chat message includes the creator-selected prerequisites'
);
select extensions.throws_ok(
 $$select public.approve_roulette_and_send_task(current_setting('test.fixed_session')::uuid)$$,
 'P0001',
 'Only the creator can explicitly send an unsent revealed task',
 'a second send attempt is rejected'
);
select extensions.is(
 (select count(*)::int from public.chat_messages where roulette_session_id=current_setting('test.fixed_session')::uuid),
 1,
 'the task message cannot be duplicated'
);

select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $fn$select * from public.mark_roulette_ready(current_setting('test.fixed_session')::uuid)$fn$,
 'P0001',
 'Shared Roulette session not found',
 'an assigned Slave cannot call the legacy shared-round readiness RPC'
);
select extensions.throws_ok(
 $fn$select public.respond_roulette(current_setting('test.fixed_session')::uuid,'accepted')$fn$,
 'P0001',
 'Shared Roulette session not found',
 'an assigned Slave cannot call the legacy shared-round response RPC'
);
select extensions.is(
 (select count(*)::int from public.chat_messages where roulette_session_id=current_setting('test.fixed_session')::uuid),
 1,
 'the Slave sees the task only after it becomes a chat message'
);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.fixed_session')::uuid),
 0,
 'the Slave still cannot read Roulette session rows after delivery'
);
select extensions.is(
 public.respond_to_dominant_roulette_task(current_setting('test.fixed_session')::uuid,'accepted'),
 'accepted',
 'the assigned Slave can accept the delivered task in chat'
);

-- Finish the prior accepted activity before opening another session
-- for the same relationship; the one-open-session index is intentional.
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000001',true);
select extensions.ok(
 public.stop_roulette_session(current_setting('test.fixed_session')::uuid),
 'either participant can stop the previously accepted activity before another round'
);

-- The dedicated private physical mode is available to the assigned Top,
-- stores the same prerequisites atomically, and never discloses its result to Sub.
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000001',true);
select set_config('test.top_only_session',
 public.create_top_only_roulette_session_with_options(
   '87000000-0000-4000-8000-000000000001','challenge',
   '{"clothing":"Behageligt tøj","equipment":"Ingen","timeframe":"15 minutter"}'::jsonb
 )::text,true);
select extensions.is(
 (select display_mode from public.roulette_sessions where id=current_setting('test.top_only_session')::uuid),
 'top_only',
 'the dedicated private physical path creates a Top-only result'
);
select extensions.is(
 (select delivery_mode from public.roulette_sessions where id=current_setting('test.top_only_session')::uuid),
 'local',
 'private physical results are not delivered to chat by default'
);
select extensions.is(
 (select interaction_mode from public.roulette_sessions where id=current_setting('test.top_only_session')::uuid),
 'in_person',
 'private physical results cannot be created for remote use'
);
select extensions.is(
 (select task_options->>'clothing' from public.roulette_sessions where id=current_setting('test.top_only_session')::uuid),
 'Behageligt tøj',
 'private physical prerequisites are stored atomically with the spin'
);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.top_only_session')::uuid),
 1,
 'the Top can read their own private physical result'
);
select extensions.is(
 (select count(*)::int from public.chat_messages where roulette_session_id=current_setting('test.top_only_session')::uuid),
 0,
 'creating a private physical result sends no chat message or notification'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.top_only_session')::uuid),
 0,
 'the assigned Slave cannot read the private physical result'
);
select extensions.throws_ok(
 $$select public.confirm_top_only_roulette_session(current_setting('test.top_only_session')::uuid,'accepted')$$,
 'P0001',
 'Private physical Roulette result not found',
 'the assigned Slave cannot confirm the Top-only physical result'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.confirm_top_only_roulette_session(current_setting('test.top_only_session')::uuid,'accepted'),
 'accepted',
 'the Top can confirm the separate, explicit verbal acceptance'
);
select extensions.is(
 (select status from public.roulette_sessions where id=current_setting('test.top_only_session')::uuid),
 'accepted',
 'the private physical activity becomes active only after explicit confirmation'
);

-- Undefined roles are symmetric: both parties can create, edit, locally approve,
-- and explicitly deliver their own Roulette tasks.
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select set_config('test.undecided_a_session',
 public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000002','service','remote')::text,true);
select extensions.is(
 (select delivery_mode from public.roulette_sessions where id=current_setting('test.undecided_a_session')::uuid),
 'local',
 'an undecided participant can create a private spin'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.undecided_a_session')::uuid),
 0,
 'the other undecided participant cannot see a local spin before delivery'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.ok(
 public.approve_roulette_and_send_task(current_setting('test.undecided_a_session')::uuid) is not null,
 'the creator can explicitly deliver their own task'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select extensions.is(
 public.respond_to_dominant_roulette_task(current_setting('test.undecided_a_session')::uuid,'accepted'),
 'accepted',
 'either undecided participant can accept a task delivered by the other'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.ok(
 public.stop_roulette_session(current_setting('test.undecided_a_session')::uuid),
 'either undecided participant can stop an accepted task'
);

-- The private physical Roulette path must use the same symmetric Top/Undefined
-- permission rule as ordinary Roulette while both participants remain undefined.
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select set_config('test.undecided_a_private_physical',
 public.create_top_only_roulette_session('87000000-0000-4000-8000-000000000002','challenge')::text,true);
select extensions.is(
 (select display_mode from public.roulette_sessions where id=current_setting('test.undecided_a_private_physical')::uuid),
 'top_only',
 'the first undecided participant can create a private physical Roulette result'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.undecided_a_private_physical')::uuid),
 0,
 'the other undecided participant cannot read the first participant private physical result'
);
select extensions.throws_ok(
 $sql$select public.confirm_top_only_roulette_session(current_setting('test.undecided_a_private_physical')::uuid,'accepted')$sql$,
 'P0001',
 'Private physical Roulette result not found',
 'the other undecided participant cannot confirm a private physical result they did not create'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.is(
 public.confirm_top_only_roulette_session(current_setting('test.undecided_a_private_physical')::uuid,'accepted'),
 'accepted',
 'the first undecided participant can confirm their own private physical result'
);
select extensions.ok(
 public.stop_active_top_only_roulette_session('87000000-0000-4000-8000-000000000002'),
 'either participant can stop an accepted private physical activity as a safety control'
);

select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select set_config('test.undecided_b_private_physical',
 public.create_top_only_roulette_session('87000000-0000-4000-8000-000000000002','service')::text,true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.undecided_b_private_physical')::uuid),
 1,
 'the second undecided participant can independently create their own private physical result'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.undecided_b_private_physical')::uuid),
 0,
 'the first undecided participant cannot read the second participant private physical result'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select extensions.is(
 public.confirm_top_only_roulette_session(current_setting('test.undecided_b_private_physical')::uuid,'accepted'),
 'accepted',
 'the second undecided participant can confirm their own private physical result'
);
select extensions.ok(
 public.stop_active_top_only_roulette_session('87000000-0000-4000-8000-000000000002'),
 'the second private physical activity can be stopped safely before the next test state'
);

select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select set_config('test.undecided_b_session',
 public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000002','challenge','in_person')::text,true);
select extensions.ok(
 public.update_dominant_roulette_options(current_setting('test.undecided_b_session')::uuid,'{"clothing":"Valgfrit","equipment":"Ingen","timeframe":"10 minutter"}'::jsonb) is not null,
 'the other undecided participant can manage their own task options'
);
select extensions.ok(
 public.approve_roulette_local_task(current_setting('test.undecided_b_session')::uuid) is not null,
 'the other undecided participant can approve a private physical task'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.undecided_b_session')::uuid),
 0,
 'the first undecided participant cannot read the other local task'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select extensions.ok(
 public.approve_roulette_and_send_task(current_setting('test.undecided_b_session')::uuid) is not null,
 'the other undecided participant can later send their own locally approved task'
);
select extensions.ok(
 public.cancel_roulette_session(current_setting('test.undecided_b_session')::uuid),
 'the creator can close their delivered round before a role change'
);

select set_config('test.role_change_private_session',
 public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000002','service','remote')::text,true);

reset role;
-- Simulate the role-pair update performed by a future mutually accepted
-- in-relationship role-change flow; the state guard currently permits changes
-- only during invitation acceptance.
alter table public.relationships disable trigger relationships_guard_state;
update public.relationships
set initiator_relation_role='dominant',invitee_relation_role='slave'
where id='87000000-0000-4000-8000-000000000002';
alter table public.relationships enable trigger relationships_guard_state;

select extensions.is(
 (select status from public.roulette_sessions where id=current_setting('test.role_change_private_session')::uuid),
 'cancelled',
 'a private local round is cancelled when its creator becomes the assigned Slave'
);

set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.role_change_private_session')::uuid),
 0,
 'the newly assigned Slave cannot read their old private Roulette round'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where id=current_setting('test.role_change_private_session')::uuid),
 0,
 'the new Top does not inherit the other participant private result'
);

-- Personal boundary lists are informational. The creator and recipient
-- may choose the task through the normal delivery and response flow.
reset role;
insert into public.roulette_activity_pool
 (category,title,description,duration_minutes,intensity,mode,completion_criteria,boundary_reviewed_at)
values
 ('challenge','Informational boundary fixture','A reviewed task that touches a participant preference.',10,'low','remote',
  'The recipient chooses whether to accept the task.',clock_timestamp())
returning id \gset

insert into public.roulette_activity_boundary_requirements
 (activity_id,catalog_version,attribute_key,required_value)
select :'id',1,c.attribute_key,
       case when c.attribute_key='physical_contact' then 'intimate'
            when c.attribute_key='public_setting' then 'private'
            else 'none' end
from public.boundary_attribute_catalog c
where c.catalog_version=1 and c.is_active;

set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select public.save_my_boundary_profile(
 '[{"attribute_key":"physical_contact","value":"none"}]'::jsonb,true
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select public.save_my_boundary_profile(
 '[{"attribute_key":"physical_contact","value":"non_intimate"}]'::jsonb,true
);
reset role;
select extensions.ok(
 public.is_roulette_activity_allowed(
   :'id','86000000-0000-4000-8000-000000000003','86000000-0000-4000-8000-000000000004'
 ),
 'personal preferences do not automatically block a reviewed activity'
);
set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select set_config('test.preference_delivery_session',
 public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000002','challenge','remote')::text,true);
reset role;
update public.roulette_sessions
set activity_id=:'id',title='Informational boundary fixture',
    description='A reviewed task that touches a participant preference.'
where id=current_setting('test.preference_delivery_session')::uuid;
set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.ok(
 public.approve_roulette_and_send_task(current_setting('test.preference_delivery_session')::uuid) is not null,
 'the creator can send a task despite a personal preference conflict'
);
select extensions.is(
 (select task_sent_at is not null from public.roulette_sessions where id=current_setting('test.preference_delivery_session')::uuid),
 true,
 'the task is delivered through the normal chat proposal flow'
);
select extensions.is(
 (select count(*)::int from public.chat_messages where roulette_session_id=current_setting('test.preference_delivery_session')::uuid),
 1,
 'the delivered task creates exactly one chat message'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select extensions.is(
 public.respond_to_dominant_roulette_task(current_setting('test.preference_delivery_session')::uuid,'accepted'),
 'accepted',
 'the recipient can choose to accept despite their own listed preference'
);
-- Session rows remain creator-private after chat delivery; verify the persisted
-- state as the creator rather than weakening recipient RLS for this assertion.
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select status from public.roulette_sessions where id=current_setting('test.preference_delivery_session')::uuid),
 'accepted',
 'normal task acceptance completes the two-party acceptance flow'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select public.stop_roulette_session(current_setting('test.preference_delivery_session')::uuid);
select set_config('test.preference_local_session',
 public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000002','challenge','in_person')::text,true);
reset role;
update public.roulette_sessions
set activity_id=:'id',title='Informational boundary fixture',
    description='A reviewed private physical task that touches a participant preference.'
where id=current_setting('test.preference_local_session')::uuid;
set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.ok(
 public.approve_roulette_local_task(current_setting('test.preference_local_session')::uuid) is not null,
 'private physical approval is also available despite a personal preference conflict'
);
select extensions.is(
 (select local_approved_at is not null from public.roulette_sessions where id=current_setting('test.preference_local_session')::uuid),
 true,
 'the private physical task is approved without a separate boundary ceremony'
);
select public.cancel_roulette_session(current_setting('test.preference_local_session')::uuid);
reset role;

-- Adult verification is rechecked centrally at the final state transition,
-- not merely when the Roulette session is created.
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select set_config('test.unverified_session',
 public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000002','service','remote')::text,true);
reset role;
delete from public.age_assurance
where user_id='86000000-0000-4000-8000-000000000004';
select extensions.throws_ok(
 $$update public.roulette_sessions
   set task_sent_at=clock_timestamp()
   where id=current_setting('test.unverified_session')::uuid$$,
 'P0001',
 'Roulette task requires an active relationship, verified adults, and a reviewed activity',
 'the central guard blocks delivery if either participant loses verified-adult status'
);
select extensions.is(
 (select task_sent_at is null from public.roulette_sessions where id=current_setting('test.unverified_session')::uuid),
 true,
 'an unverified participant cannot leave a Roulette task marked as delivered'
);
insert into public.age_assurance(user_id,provider,status,verified_at)
values ('86000000-0000-4000-8000-000000000004','test-fixture','verified',now());
set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select public.cancel_roulette_session(current_setting('test.unverified_session')::uuid);

-- A refusal is a valid task response, not a point event or automatic punishment.
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select set_config('test.preference_decline_session',
 public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000002','challenge','remote')::text,true);
reset role;
update public.roulette_sessions
set activity_id=:'id',title='Informational boundary refusal fixture',
    description='The recipient may decline without an automatic point deduction.'
where id=current_setting('test.preference_decline_session')::uuid;
set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.ok(
 public.approve_roulette_and_send_task(current_setting('test.preference_decline_session')::uuid) is not null,
 'Top can deliver a separate task for the recipient to accept or decline'
);
reset role;
select set_config('test.point_entries_before_decline',
 (select count(*)::text from public.relationship_point_entries
  where relationship_id='87000000-0000-4000-8000-000000000002'),true);
set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select extensions.is(
 public.respond_to_dominant_roulette_task(current_setting('test.preference_decline_session')::uuid,'declined'),
 'declined',
 'the recipient can decline the task through the normal response flow'
);
reset role;
select extensions.is(
 (select status from public.roulette_sessions
  where id=current_setting('test.preference_decline_session')::uuid),
 'declined',
 'the task refusal is persisted as declined'
);
select extensions.is(
 (select count(*)::text from public.relationship_point_entries
  where relationship_id='87000000-0000-4000-8000-000000000002'),
 current_setting('test.point_entries_before_decline'),
 'declining a Roulette task creates no automatic point deduction'
);

-- Durable block revocation must stop both pending delivery and response to a
-- task that was already sent before the block.
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select set_config('test.blocked_sent_session',
 public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000002','challenge','remote')::text,true);
select set_config('test.blocked_unsent_session',
 public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000002','challenge','remote')::text,true);
reset role;
update public.roulette_sessions
set activity_id=:'id',title='Pre-block delivered task',
    description='This task was sent before the block.'
where id=current_setting('test.blocked_sent_session')::uuid;
update public.roulette_sessions
set activity_id=:'id',title='Pre-block pending task',
    description='This task must not be sent after the block.'
where id=current_setting('test.blocked_unsent_session')::uuid;
set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.ok(
 public.approve_roulette_and_send_task(current_setting('test.blocked_sent_session')::uuid) is not null,
 'the first task is delivered before the relationship is blocked'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select extensions.lives_ok(
 $q$insert into public.blocks(blocker_id,blocked_id) values(auth.uid(),'86000000-0000-4000-8000-000000000003')$q$,
 'the task recipient can independently block the task creator'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.throws_ok(
 $q$select public.approve_roulette_and_send_task(current_setting('test.blocked_unsent_session')::uuid)$q$,
 'P0001','An active, age-verified relationship is required',
 'a revealed but unsent Roulette task cannot be delivered after a block'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select extensions.throws_ok(
 $q$select public.respond_to_dominant_roulette_task(current_setting('test.blocked_sent_session')::uuid,'accepted')$q$,
 'P0001','The relationship is no longer active',
 'a previously delivered Roulette task cannot be accepted after a block'
);
select extensions.ok(
 (select count(*)=0 from public.chat_messages where roulette_session_id=current_setting('test.blocked_unsent_session')::uuid)
 and (select count(*)=1 from public.chat_messages where roulette_session_id=current_setting('test.blocked_sent_session')::uuid),
 'blocking prevents new task delivery without deleting the already-sent chat record'
);
reset role;

-- Closing the chat must block any new Roulette session.
reset role;
update public.chat_conversations
set status='closed'
where relationship_id='87000000-0000-4000-8000-000000000002' and status='active';
set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.throws_ok(
 $fn$select public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000002','service','remote')$fn$,
 'P0001',
 'Open the active relationship chat before using Roulette',
 'the database blocks direct Roulette creation without an active chat'
);
reset role;

select * from extensions.finish();
rollback;
