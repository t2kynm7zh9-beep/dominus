begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(9);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('92000000-0000-4000-8000-000000000001','authenticated','authenticated','workflow-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('92000000-0000-4000-8000-000000000002','authenticated','authenticated','workflow-slave@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('92000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('92000000-0000-4000-8000-000000000002','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('92000000-0000-4000-8000-000000000001','sensitive_profile','workflow-notifications-v1'),
 ('92000000-0000-4000-8000-000000000002','sensitive_profile','workflow-notifications-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('92000000-0000-4000-8000-000000000001','workflow_top','Workflow Top','dominant',true),
 ('92000000-0000-4000-8000-000000000002','workflow_slave','Workflow Slave','slave',true);
insert into public.likes(sender_id,recipient_id)
values
 ('92000000-0000-4000-8000-000000000001','92000000-0000-4000-8000-000000000002'),
 ('92000000-0000-4000-8000-000000000002','92000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('93000000-0000-4000-8000-000000000001',
 '92000000-0000-4000-8000-000000000001','92000000-0000-4000-8000-000000000002',
 'pending','dominant','slave');

select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='93000000-0000-4000-8000-000000000001';

select set_config('test.permission_request',
 public.request_relationship_permission('93000000-0000-4000-8000-000000000001','activity','Notification test','A permission request for notification testing.')::text,true);
select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::integer from public.notifications
  where recipient_id='92000000-0000-4000-8000-000000000001' and event_type='permission_request'),
 1,'a new permission request notifies the assigned Top'
);

select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000002',true);
select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::integer from public.notifications where event_type='permission_request'),
 1,'the Top can read the notification for their own permission request'
);
select extensions.is(
 public.respond_relationship_permission(current_setting('test.permission_request')::uuid,'clarification','Please add a preferred time.'),
 'clarification_requested','the Top can ask for clarification'
);

select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::integer from public.notifications
  where recipient_id='92000000-0000-4000-8000-000000000002' and event_type='permission_response'),
 1,'the requester receives the clarification response'
);
select extensions.is(
 public.revise_relationship_permission_request(current_setting('test.permission_request')::uuid,'I prefer Saturday afternoon.'),
 'pending','the requester can send clarification and reopen the request'
);
select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::integer from public.notifications
  where recipient_id='92000000-0000-4000-8000-000000000001' and event_type='permission_request'),
 2,'the Top is notified when the requester provides clarification'
);

select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000002',true);
select set_config('test.schedule_item',
 public.propose_relationship_schedule_item(
  '93000000-0000-4000-8000-000000000001','appointment','Shared calendar event',
  'A schedule proposal for notification testing.',now()+interval '3 days',null,'none',null
 )::text,true);
select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::integer from public.notifications
  where recipient_id='92000000-0000-4000-8000-000000000001' and event_type='schedule_proposal'),
 1,'a schedule proposal notifies the other participant'
);

select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.respond_relationship_schedule_item(current_setting('test.schedule_item')::uuid,'accept',null),
 'accepted','the other participant can accept the schedule proposal'
);
select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::integer from public.notifications
  where recipient_id='92000000-0000-4000-8000-000000000002' and event_type='schedule_response'),
 1,'the proposer receives the schedule decision notification'
);

reset role;
select * from extensions.finish();
rollback;
