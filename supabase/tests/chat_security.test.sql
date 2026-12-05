begin;
select plan(8);

select has_table('public', 'chat_conversations', 'Chat conversations table exists');
select has_table('public', 'chat_messages', 'Chat messages table exists');

select ok(
  (select relrowsecurity from pg_class where oid = 'public.chat_conversations'::regclass)
  and
  (select relrowsecurity from pg_class where oid = 'public.chat_messages'::regclass),
  'Row-level security is enabled on both chat tables'
);

select has_function(
  'public',
  'can_chat_with',
  array['uuid'],
  'Chat eligibility is checked by a database function'
);

select has_function(
  'public',
  'guard_chat_message_insert',
  array[],
  'Message sender, participant and active-conversation state are guarded'
);

select ok(
  exists (
    select 1 from pg_trigger
    where tgrelid = 'public.chat_conversations'::regclass
      and tgname = 'chat_conversations_guard_state'
      and not tgisinternal
  )
  and exists (
    select 1 from pg_trigger
    where tgrelid = 'public.chat_messages'::regclass
      and tgname = 'chat_messages_guard_insert'
      and not tgisinternal
  ),
  'Conversation transitions and message inserts have database triggers'
);

select ok(
  not has_table_privilege('anon', 'public.chat_conversations', 'SELECT')
  and not has_table_privilege('anon', 'public.chat_messages', 'SELECT')
  and not has_table_privilege('anon', 'public.chat_conversations', 'INSERT')
  and not has_table_privilege('anon', 'public.chat_messages', 'INSERT'),
  'Anonymous users have no direct chat table access'
);

select ok(
  has_table_privilege('authenticated', 'public.chat_conversations', 'SELECT')
  and has_table_privilege('authenticated', 'public.chat_conversations', 'INSERT')
  and has_table_privilege('authenticated', 'public.chat_messages', 'SELECT')
  and has_table_privilege('authenticated', 'public.chat_messages', 'INSERT'),
  'Authenticated participants have only the base privileges needed for chat policies'
);

select * from finish();
rollback;
