begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(68);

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

-- A private result cannot bypass boundaries when the creator tries to send it.
reset role;
insert into public.roulette_activity_pool
 (category,title,description,duration_minutes,intensity,mode,completion_criteria,boundary_reviewed_at)
values
 ('challenge','Boundary guard fixture','An intentionally over-limit activity for the database guard test.',10,'low','remote',
  'The task must remain undelivered when either participant boundary blocks it.',clock_timestamp())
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
 '[{"attribute_key":"physical_contact","value":"none","severity":"hard"}]'::jsonb,true
);
select set_config('test.blocked_session',
 public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000002','challenge','remote')::text,true);
reset role;
update public.roulette_sessions
set activity_id=:'id',title='Boundary guard fixture',
    description='An intentionally over-limit activity for the database guard test.'
where id=current_setting('test.blocked_session')::uuid;
set local role authenticated;
select extensions.throws_ok(
 $$select public.approve_roulette_and_send_task(current_setting('test.blocked_session')::uuid)$$,
 'P0001',
 'Roulette task requires an active relationship, verified adults, and compatible boundary profiles',
 'the central database guard blocks delivery when a hard boundary is exceeded'
);
select extensions.is(
 (select count(*)::int from public.chat_messages where roulette_session_id=current_setting('test.blocked_session')::uuid),
 0,
 'a blocked Roulette task does not leave a chat message behind'
);
select public.cancel_roulette_session(current_setting('test.blocked_session')::uuid);
select set_config('test.blocked_local_session',
 public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000002','challenge','in_person')::text,true);
reset role;
update public.roulette_sessions
set activity_id=:'id',title='Boundary guard fixture',
    description='An intentionally over-limit activity for the database guard test.'
where id=current_setting('test.blocked_local_session')::uuid;
set local role authenticated;
select extensions.throws_ok(
 $$select public.approve_roulette_local_task(current_setting('test.blocked_local_session')::uuid)$$,
 'P0001',
 'Roulette task requires an active relationship, verified adults, and compatible boundary profiles',
 'the central database guard also blocks local approval when a hard boundary is exceeded'
);
select extensions.is(
 (select local_approved_at is null from public.roulette_sessions where id=current_setting('test.blocked_local_session')::uuid),
 true,
 'a blocked local approval leaves the private task unapproved'
);
select public.save_my_boundary_profile('[]'::jsonb,true);
select public.cancel_roulette_session(current_setting('test.blocked_local_session')::uuid);

-- A delivered chat task is a proposal: only its recipient can approve their
-- own soft-boundary conflicts, and that approval is version-bound and temporary.
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select public.save_my_boundary_profile(
 '[{"attribute_key":"physical_contact","value":"none","severity":"soft"}]'::jsonb,true
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select public.save_my_boundary_profile(
 '[{"attribute_key":"physical_contact","value":"non_intimate","severity":"soft"}]'::jsonb,true
);
select set_config('test.soft_consent_session',
 public.create_dominant_roulette_session('87000000-0000-4000-8000-000000000002','challenge','remote')::text,true);
reset role;
update public.roulette_sessions
set activity_id=:'id',title='Boundary guard fixture',
    description='A delivered proposal that needs personal soft-boundary review.'
where id=current_setting('test.soft_consent_session')::uuid;
set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (public.get_my_roulette_soft_boundary_review(current_setting('test.soft_consent_session')::uuid)->>'required')::boolean,
 true,
 'the task creator sees their own soft-boundary review before delivery'
);
select extensions.is(
 public.get_my_roulette_soft_boundary_review(current_setting('test.soft_consent_session')::uuid)->'conflicts'->0->>'boundary_value',
 'non_intimate',
 'the creator review contains only the creator own boundary value'
);
select extensions.ok(
 public.approve_my_roulette_soft_boundary(current_setting('test.soft_consent_session')::uuid) is not null,
 'the creator must personally approve their own soft-boundary conflict before delivery'
);
reset role;
update public.participant_roulette_soft_boundary_approvals
set approved_at=clock_timestamp()-interval '16 minutes',
    expires_at=clock_timestamp()-interval '2 minutes'
where session_id=current_setting('test.soft_consent_session')::uuid
  and user_id='86000000-0000-4000-8000-000000000003';
set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (public.get_my_roulette_soft_boundary_review(current_setting('test.soft_consent_session')::uuid)->>'approved')::boolean,
 false,
 'an expired creator approval is no longer considered valid'
);
select extensions.throws_ok(
 $$select public.approve_roulette_and_send_task(current_setting('test.soft_consent_session')::uuid)$$,
 'P0001',
 'The task creator must personally approve their own soft-boundary conflicts before delivery',
 'the database refuses delivery when the creator approval has expired'
);
select extensions.ok(
 public.approve_my_roulette_soft_boundary(current_setting('test.soft_consent_session')::uuid) is not null,
 'the creator must renew an expired approval before delivery'
);
select extensions.ok(
 public.approve_roulette_and_send_task(current_setting('test.soft_consent_session')::uuid) is not null,
 'a proposal with only soft conflicts may be delivered for recipient review'
);
select extensions.is(
 (select task_sent_at is not null from public.roulette_sessions where id=current_setting('test.soft_consent_session')::uuid),
 true,
 'soft-boundary review begins only after the proposal is delivered'
);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select extensions.is(
 (public.get_my_roulette_soft_boundary_review(current_setting('test.soft_consent_session')::uuid)->>'required')::boolean,
 true,
 'the recipient can see that their own soft boundary requires review'
);
select extensions.is(
 public.get_my_roulette_soft_boundary_review(current_setting('test.soft_consent_session')::uuid)->'conflicts'->0->>'attribute_key',
 'physical_contact',
 'the review identifies the exact soft-boundary category'
);

select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select extensions.throws_ok(
 $$select public.respond_to_dominant_roulette_task(current_setting('test.soft_consent_session')::uuid,'accepted')$$,
 'P0001',
 'Each participant must personally approve their current soft-boundary conflicts before accepting',
 'the recipient cannot accept a soft-conflicting task before personal approval'
);
select extensions.ok(
 public.approve_my_roulette_soft_boundary(current_setting('test.soft_consent_session')::uuid) is not null,
 'the recipient can personally approve their own soft-boundary conflict'
);
select extensions.ok(
 public.withdraw_my_roulette_soft_boundary_approval(current_setting('test.soft_consent_session')::uuid),
 'the recipient can withdraw their own approval before acceptance'
);
select extensions.is(
 (public.get_my_roulette_soft_boundary_review(current_setting('test.soft_consent_session')::uuid)->>'approved')::boolean,
 false,
 'withdrawal immediately invalidates the soft-boundary approval'
);
select extensions.throws_ok(
 $$select public.respond_to_dominant_roulette_task(current_setting('test.soft_consent_session')::uuid,'accepted')$$,
 'P0001',
 'Each participant must personally approve their current soft-boundary conflicts before accepting',
 'a withdrawn approval blocks task acceptance again'
);
select extensions.ok(
 public.approve_my_roulette_soft_boundary(current_setting('test.soft_consent_session')::uuid) is not null,
 'the recipient may explicitly approve again after withdrawing'
);
select extensions.is(
 (public.get_my_roulette_soft_boundary_review(current_setting('test.soft_consent_session')::uuid)->>'approved')::boolean,
 true,
 'the renewed approval is active for this exact task'
);
select extensions.is(
 public.respond_to_dominant_roulette_task(current_setting('test.soft_consent_session')::uuid,'accepted'),
 'accepted',
 'the task is accepted after the recipient own current approval'
);
set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select extensions.throws_ok(
 $$select * from public.participant_roulette_soft_boundary_approvals$$,
 '42501',
 'permission denied for table participant_roulette_soft_boundary_approvals',
 'participants cannot directly read the private soft-boundary approval ledger'
);
select extensions.throws_ok(
 $$select * from public.participant_roulette_soft_boundary_approval_events$$,
 '42501',
 'permission denied for table participant_roulette_soft_boundary_approval_events',
 'participants cannot directly read the private approval audit trail'
);
select extensions.throws_ok(
 $$update public.participant_roulette_soft_boundary_approval_events
   set event_type='withdrawn'
   where session_id=current_setting('test.soft_consent_session')::uuid$$,
 '42501',
 'permission denied for table participant_roulette_soft_boundary_approval_events',
 'participants cannot alter the private approval audit trail'
);
reset role;
select extensions.is(
 (select count(*)::int from public.participant_roulette_soft_boundary_approval_events
  where session_id=current_setting('test.soft_consent_session')::uuid
    and user_id='86000000-0000-4000-8000-000000000004'),
 3,
 'the private audit trail preserves approval, withdrawal and renewed approval events'
);
set local role authenticated;
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000003',true);
select public.stop_roulette_session(current_setting('test.soft_consent_session')::uuid);
select public.save_my_boundary_profile('[]'::jsonb,true);
select set_config('request.jwt.claim.sub','86000000-0000-4000-8000-000000000004',true);
select public.save_my_boundary_profile('[]'::jsonb,true);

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
 'Roulette task requires an active relationship, verified adults, and compatible boundary profiles',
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
