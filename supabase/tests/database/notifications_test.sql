begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(17);

select extensions.ok(
  exists(select 1 from pg_class where oid='public.notifications'::regclass and relrowsecurity),
  'notification rows are protected by row-level security'
);
select extensions.ok(
  has_table_privilege('authenticated','public.notifications','SELECT'),
  'authenticated users can read their own notification rows'
);
select extensions.ok(
  has_column_privilege('authenticated','public.notifications','read_at','UPDATE')
  and not has_table_privilege('authenticated','public.notifications','INSERT')
  and not has_table_privilege('authenticated','public.notifications','DELETE'),
  'clients can only update read state and cannot create or delete notifications'
);
select extensions.ok(
  not has_table_privilege('anon','public.notifications','SELECT'),
  'anonymous users cannot read notifications'
);
select extensions.ok(
  not has_function_privilege('authenticated','public.enqueue_notification(uuid,uuid,uuid,uuid,text,text,text,text,text,uuid,text)','execute')
  and not has_function_privilege('anon','public.enqueue_notification(uuid,uuid,uuid,uuid,text,text,text,text,text,uuid,text)','execute'),
  'the internal notification enqueue function is not a client API'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgrelid='public.likes'::regclass and tgname='notify_connect_interest' and not tgisinternal)
  and exists(select 1 from pg_trigger where tgrelid='public.relationships'::regclass and tgname='notify_relationship_action' and not tgisinternal)
  and position('connect_response' in pg_get_functiondef('public.notify_relationship_action()'::regprocedure))>0,
  'Connect interest, invitations and invitation responses generate notifications'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgrelid='public.relationship_role_change_requests'::regclass and tgname='notify_role_change_request' and not tgisinternal)
  and position('role_change_response' in pg_get_functiondef('public.notify_role_change_request()'::regprocedure))>0,
  'role-change requests and their decisions generate recipient notifications'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgrelid='public.relationship_ruleset_requests'::regclass and tgname='notify_ruleset_request' and not tgisinternal)
  and position('ruleset_request_response' in pg_get_functiondef('public.notify_ruleset_request()'::regprocedure))>0
  and exists(select 1 from pg_trigger where tgrelid='public.relationship_rulesets'::regclass and tgname='notify_ruleset_proposal_notification' and not tgisinternal)
  and position('changes_requested' in pg_get_functiondef('public.notify_ruleset_proposal()'::regprocedure))>0
  and position('ruleset_response' in pg_get_functiondef('public.notify_ruleset_proposal()'::regprocedure))>0,
  'ruleset requests, proposals, change requests and decisions generate notifications'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgrelid='public.roulette_sessions'::regclass and tgname='notify_roulette_task_delivery' and not tgisinternal)
  and position('old.task_sent_at is not null' in lower(pg_get_functiondef('public.notify_roulette_task_delivery()'::regprocedure)))>0,
  'Roulette task notifications are emitted only after the explicit send RPC marks delivery'
);
select extensions.ok(
  exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='notifications'),
  'recipient notifications are available through the existing Realtime publication'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgrelid='public.roulette_sessions'::regclass and tgname='notify_roulette_task_response' and not tgisinternal),
  'the assigned Top is notified when a delivered Roulette task is accepted or declined'
);


insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('88000000-0000-4000-8000-000000000001','authenticated','authenticated','notification-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('88000000-0000-4000-8000-000000000002','authenticated','authenticated','notification-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());
insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('88000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('88000000-0000-4000-8000-000000000002','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('88000000-0000-4000-8000-000000000001','sensitive_profile','notifications-test-v1'),
 ('88000000-0000-4000-8000-000000000002','sensitive_profile','notifications-test-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('88000000-0000-4000-8000-000000000001','notification_a','A','other',true),
 ('88000000-0000-4000-8000-000000000002','notification_b','B','other',true);

set local role authenticated;
select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000001',true);
insert into public.relationships(
  id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role
) values (
 '89000000-0000-4000-8000-000000000001',
 '88000000-0000-4000-8000-000000000001',
 '88000000-0000-4000-8000-000000000002',
 'pending','undefined','undefined'
);

select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from public.notifications
  where recipient_id=auth.uid() and event_type='connect_request'
    and relationship_id='89000000-0000-4000-8000-000000000001'),
 1,
 'the Connect invitation creates one notification for its recipient'
);
select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::int from public.notifications
  where relationship_id='89000000-0000-4000-8000-000000000001'),
 0,
 'the invitation sender cannot read the recipient-only notification'
);
select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='89000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000001',true);
select set_config('test.notification_role_request',
 public.request_relationship_role_change('89000000-0000-4000-8000-000000000001','dominant')::text,true);
select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from public.notifications
  where recipient_id=auth.uid() and event_type='role_change'
    and source_id=current_setting('test.notification_role_request')::uuid),
 1,
 'a role-change request creates a notification for the other participant'
);
update public.notifications set read_at=now()
where event_type='role_change' and source_id=current_setting('test.notification_role_request')::uuid;
select extensions.ok(
 exists(select 1 from public.notifications
  where recipient_id=auth.uid() and event_type='role_change'
    and source_id=current_setting('test.notification_role_request')::uuid
    and read_at is not null),
 'the recipient can mark their notification as read'
);

-- A recipient can safely decline after blocking, but this must not send a
-- follow-up notification that reopens contact with the blocker.
insert into public.blocks(blocker_id,blocked_id)
values ('88000000-0000-4000-8000-000000000002',
        '88000000-0000-4000-8000-000000000001');
select extensions.is(
 public.respond_relationship_role_change(
   current_setting('test.notification_role_request')::uuid,'decline'
 ),
 'declined',
 'the recipient can safely decline a pending role proposal after blocking'
);
select extensions.is(
 (select count(*)::int from public.notifications
  where recipient_id='88000000-0000-4000-8000-000000000001'
    and event_type='role_change_response'
    and source_id=current_setting('test.notification_role_request')::uuid),
 0,
 'a post-block decline does not notify the blocker or reopen contact'
);

reset role;

select * from extensions.finish();
rollback;
