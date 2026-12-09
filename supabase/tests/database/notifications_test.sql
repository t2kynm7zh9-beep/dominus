begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(11);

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
  and exists(select 1 from pg_trigger where tgrelid='public.relationships'::regclass and tgname='notify_relationship_action' and not tgisinternal),
  'Connect interest and relationship invitations generate notifications'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgrelid='public.relationship_role_change_requests'::regclass and tgname='notify_role_change_request' and not tgisinternal),
  'role-change requests generate recipient notifications'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgrelid='public.relationship_ruleset_requests'::regclass and tgname='notify_ruleset_request' and not tgisinternal)
  and exists(select 1 from pg_trigger where tgrelid='public.relationship_rulesets'::regclass and tgname='notify_ruleset_proposal_notification' and not tgisinternal),
  'ruleset requests and proposals generate recipient notifications'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgrelid='public.chat_messages'::regclass and tgname='notify_roulette_task_delivery' and not tgisinternal)
  and position('if new.roulette_session_id is null then return new' in lower(pg_get_functiondef('public.notify_roulette_task_delivery()'::regprocedure)))>0,
  'only Roulette tasks explicitly delivered into chat can create task notifications'
);
select extensions.ok(
  exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='notifications'),
  'recipient notifications are available through the existing Realtime publication'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgrelid='public.roulette_sessions'::regclass and tgname='notify_roulette_task_response' and not tgisinternal),
  'the assigned Top is notified when a delivered Roulette task is accepted or declined'
);

select * from extensions.finish();
rollback;
