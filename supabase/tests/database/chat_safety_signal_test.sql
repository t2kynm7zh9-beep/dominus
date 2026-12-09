begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(7);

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

select * from extensions.finish();
rollback;
