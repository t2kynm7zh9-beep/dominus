begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(4);

select extensions.ok(
  not exists(select 1 from pg_proc where pronamespace='public'::regnamespace and proname='send_chat_safety_signal'),
  'the chat STOP/HELP shortcut RPC is removed'
);
select extensions.ok(
  not exists(select 1 from pg_trigger where tgrelid='public.chat_messages'::regclass
    and tgname='notify_chat_safety_signal' and not tgisinternal),
  'chat messages no longer create STOP/HELP notifications'
);
select extensions.ok(
  position('is_safety_signal' in pg_get_functiondef('public.guard_chat_message_insert()'::regprocedure))=0
  and position('not is_safety_signal' in pg_get_functiondef('public.guard_chat_message_insert()'::regprocedure))=0,
  'there is no special-message bypass around the agreed chat protocol'
);
select extensions.ok(
  position('relationship_row.status<>''active''' in pg_get_functiondef('public.guard_chat_message_insert()'::regprocedure))>0
  and position('submissive_silenced_until' in pg_get_functiondef('public.guard_chat_message_insert()'::regprocedure))>0
  and position('submissive_message_limit' in pg_get_functiondef('public.guard_chat_message_insert()'::regprocedure))>0,
  'chat access still requires an active relationship and enforces silence and message limits'
);

select * from extensions.finish();
rollback;
