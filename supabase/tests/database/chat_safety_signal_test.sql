begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(12);

select extensions.ok(
  exists(select 1 from pg_proc where oid='public.send_chat_safety_signal(uuid,text)'::regprocedure
    and prosecdef and coalesce(proconfig,'{}'::text[]) @> array['search_path=""']),
  'the safety signal RPC is a security definer function with an empty search_path'
);
select extensions.ok(
  has_function_privilege('authenticated','public.send_chat_safety_signal(uuid,text)','execute')
  and not has_function_privilege('anon','public.send_chat_safety_signal(uuid,text)','execute'),
  'only authenticated users can send a safety signal'
);
select extensions.ok(
  position('is_safety_signal' in pg_get_functiondef('public.guard_chat_message_insert()'::regprocedure))>0
  and position('not is_safety_signal' in pg_get_functiondef('public.guard_chat_message_insert()'::regprocedure))>0,
  'STOP and HELP signals bypass submissive silence and message limits'
);
select extensions.ok(
  position('relationship_row.status=''paused''' in pg_get_functiondef('public.guard_chat_message_insert()'::regprocedure))>0,
  'safety signals remain available when a relationship is paused'
);
select extensions.ok(
  position('set status=''stopped''' in pg_get_functiondef('public.send_chat_safety_signal(uuid,text)'::regprocedure))>0
  and position('target_signal=''stop''' in pg_get_functiondef('public.send_chat_safety_signal(uuid,text)'::regprocedure))>0,
  'a STOP signal immediately stops all accepted Roulette activities in that relationship'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgrelid='public.chat_messages'::regclass
    and tgname='notify_chat_safety_signal' and not tgisinternal),
  'the other participant receives a notification for STOP or HELP'
);
select extensions.ok(
  position('safety_signal' in pg_get_functiondef('public.enqueue_notification(uuid,uuid,uuid,uuid,text,text,text,text,text,uuid,text)'::regprocedure))>0,
  'the notification pipeline accepts the safety signal event type'
);


insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('90000000-0000-4000-8000-000000000001','authenticated','authenticated','safety-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('90000000-0000-4000-8000-000000000002','authenticated','authenticated','safety-slave@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());
insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('90000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('90000000-0000-4000-8000-000000000002','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('90000000-0000-4000-8000-000000000001','sensitive_profile','safety-test-v1'),
 ('90000000-0000-4000-8000-000000000002','sensitive_profile','safety-test-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('90000000-0000-4000-8000-000000000001','safety_top','Safety Top','dominant',true),
 ('90000000-0000-4000-8000-000000000002','safety_slave','Safety Slave','slave',true);
insert into public.likes(sender_id,recipient_id)
values
 ('90000000-0000-4000-8000-000000000001','90000000-0000-4000-8000-000000000002'),
 ('90000000-0000-4000-8000-000000000002','90000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
insert into public.relationships(
  id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role
) values (
 '91000000-0000-4000-8000-000000000001',
 '90000000-0000-4000-8000-000000000001',
 '90000000-0000-4000-8000-000000000002',
 'pending','dominant','slave'
);
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='91000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
select public.set_submissive_chat_silence('91000000-0000-4000-8000-000000000001',60);
select set_config('test.safety_top_only_session',
 public.create_top_only_roulette_session('91000000-0000-4000-8000-000000000001','challenge')::text,true);
select public.confirm_top_only_roulette_session(current_setting('test.safety_top_only_session')::uuid,'accepted');

select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000002',true);
select set_config('test.stop_message',
 public.send_chat_safety_signal(
  (select id from public.chat_conversations where relationship_id='91000000-0000-4000-8000-000000000001' and status='active'),
  'stop'
 )::text,true);
select extensions.ok(
 current_setting('test.stop_message')<>''
 and exists(select 1 from public.chat_messages where id=current_setting('test.stop_message')::uuid),
 'a silenced Sub/Slave can still send the fixed STOP signal'
);

select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select status from public.roulette_sessions where id=current_setting('test.safety_top_only_session')::uuid),
 'stopped','STOP automatically stops the accepted physical Roulette activity'
);
select extensions.is(
 (select count(*)::int from public.notifications where recipient_id=auth.uid()
  and event_type='safety_signal' and source_id=current_setting('test.stop_message')::uuid),
 1,'the other participant receives one STOP notification'
);

update public.relationships set status='paused'
where id='91000000-0000-4000-8000-000000000001';
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000002',true);
select set_config('test.help_message',
 public.send_chat_safety_signal(
  (select id from public.chat_conversations where relationship_id='91000000-0000-4000-8000-000000000001' and status='active'),
  'help'
 )::text,true);
select extensions.ok(
 current_setting('test.help_message')<>''
 and exists(select 1 from public.chat_messages where id=current_setting('test.help_message')::uuid),
 'a participant can send HELP while the relationship is paused'
);
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::int from public.notifications where recipient_id=auth.uid()
  and event_type='safety_signal' and source_id=current_setting('test.help_message')::uuid),
 1,'the other participant receives one HELP notification during a pause'
);

reset role;

select * from extensions.finish();
rollback;
