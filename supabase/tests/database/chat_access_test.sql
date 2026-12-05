begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(18);

select extensions.ok(
  (select bool_and(rowsecurity) from pg_tables
   where schemaname='public' and tablename in ('chat_conversations','chat_messages')),
  'RLS is enabled on both chat tables'
);
select extensions.ok(
  not has_table_privilege('anon','public.chat_conversations','select'),
  'anonymous users cannot read chat conversations'
);
select extensions.ok(
  not has_table_privilege('anon','public.chat_messages','select'),
  'anonymous users cannot read chat messages'
);
select extensions.ok(
  has_table_privilege('authenticated','public.chat_conversations','select'),
  'authenticated users can read conversations subject to RLS'
);
select extensions.ok(
  has_table_privilege('authenticated','public.chat_conversations','insert'),
  'authenticated users can request a chat subject to RLS and trigger checks'
);
select extensions.ok(
  has_table_privilege('authenticated','public.chat_conversations','update'),
  'authenticated users can respond to or close a chat subject to trigger checks'
);
select extensions.ok(
  not has_table_privilege('authenticated','public.chat_conversations','delete'),
  'authenticated users cannot hard-delete conversation history'
);
select extensions.ok(
  has_table_privilege('authenticated','public.chat_messages','select'),
  'authenticated users can read messages subject to active-chat RLS'
);
select extensions.ok(
  has_table_privilege('authenticated','public.chat_messages','insert'),
  'authenticated users can send messages subject to active-chat RLS'
);
select extensions.ok(
  not has_table_privilege('authenticated','public.chat_messages','delete')
  and not has_table_privilege('authenticated','public.chat_messages','update'),
  'chat messages cannot be edited or deleted by participants'
);
select extensions.ok(
  has_function_privilege('authenticated','public.can_chat_with(uuid)','execute')
  and not has_function_privilege('anon','public.can_chat_with(uuid)','execute'),
  'only authenticated users can call the limited chat eligibility helper'
);
select extensions.ok(
  (select coalesce(proconfig, '{}'::text[]) @> array['search_path=""']
   from pg_proc where oid='public.can_chat_with(uuid)'::regprocedure),
  'chat eligibility SECURITY DEFINER helper has an empty search_path'
);
select extensions.ok(
  (select coalesce(proconfig, '{}'::text[]) @> array['search_path=""']
   from pg_proc where oid='public.close_chats_for_user()'::regprocedure),
  'automatic chat closure trigger has an empty search_path'
);
select extensions.ok(
  (select count(*) = 2 from pg_publication_tables
   where pubname='supabase_realtime' and schemaname='public'
     and tablename in ('chat_conversations','chat_messages')),
  'conversation and message changes are available to realtime subscribers'
);
select extensions.ok(exists(select 1 from pg_trigger where tgname='close_chats_after_unlike' and not tgisinternal),'unlike closes open chat');
select extensions.ok(exists(select 1 from pg_trigger where tgname='close_chats_after_profile_hidden' and not tgisinternal),'hiding a profile closes open chat');

select extensions.ok(
  exists(select 1 from pg_trigger where tgrelid='public.chat_messages'::regclass
    and tgname='chat_messages_guard_insert' and not tgisinternal)
  and exists(select 1 from pg_trigger where tgrelid='public.chat_conversations'::regclass
    and tgname='chat_conversations_guard_state' and not tgisinternal),
  'database triggers enforce sender identity and conversation state transitions'
);

select extensions.ok(
  not exists(select 1 from pg_policies where schemaname='public'
    and tablename='chat_messages' and cmd='DELETE'),
  'no participant DELETE policy exists for chat messages'
);

select * from extensions.finish();
rollback;
