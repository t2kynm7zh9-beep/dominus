begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(14);

select extensions.ok(
  not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='profiles'
      and column_name='show_online_status'
  ),
  'online visibility is no longer controlled by a profile-wide preference'
);

select extensions.ok(
  exists (
    select 1 from pg_tables
    where schemaname='public' and tablename='user_presence'
  ),
  'single-row presence table exists'
);

select extensions.ok(
  (select relrowsecurity from pg_class where oid='public.user_presence'::regclass),
  'presence table has row level security enabled'
);

select extensions.ok(
  not has_table_privilege('anon','public.user_presence','select')
  and not has_table_privilege('authenticated','public.user_presence','select'),
  'clients cannot read raw heartbeat timestamps'
);

select extensions.ok(
  has_function_privilege('authenticated','public.set_my_online_presence()','execute')
  and has_function_privilege('authenticated','public.clear_my_online_presence()','execute')
  and has_function_privilege('authenticated','public.get_online_status(uuid[])','execute'),
  'authenticated clients can use only the scoped presence RPCs'
);

select extensions.ok(
  not has_function_privilege('anon','public.set_my_online_presence()','execute')
  and not has_function_privilege('anon','public.get_online_status(uuid[])','execute'),
  'anonymous clients cannot publish or query presence'
);

select extensions.ok(
  (select prosecdef from pg_proc where oid='public.set_my_online_presence()'::regprocedure)
  and (select prosecdef from pg_proc where oid='public.get_online_status(uuid[])'::regprocedure),
  'presence writes and scoped reads are server-enforced'
);

select extensions.ok(
  (select proconfig @> array['search_path=""'] from pg_proc
   where oid='public.get_online_status(uuid[])'::regprocedure),
  'online lookup uses a fixed empty search path'
);

select extensions.ok(
  exists (
    select 1 from pg_proc
    where oid='public.get_online_status(uuid[])'::regprocedure
      and pg_get_functiondef(oid) ilike '%interval ''90 seconds''%'
      and pg_get_functiondef(oid) ilike '%public.blocks%'
      and pg_get_functiondef(oid) ilike '%public.relationships%'
      and pg_get_functiondef(oid) ilike '%relationship_presence_preferences%'
      and pg_get_functiondef(oid) ilike '%initiator_relation_role%'
      and pg_get_functiondef(oid) ilike '%90 seconds%'
  ),
  'online lookup expires stale heartbeats and scopes visibility to role-authorized active relationships without blocks'
);


select extensions.ok(
  not has_table_privilege('authenticated','public.relationship_presence_preferences','select')
  and has_function_privilege('authenticated','public.get_my_online_visibility()','execute'),
  'clients cannot read raw relationship visibility rows and use the owner-scoped RPC'
);

select extensions.ok(
  (select pg_get_functiondef('public.set_relationship_online_visibility(uuid,boolean)'::regprocedure)
    ilike '%my_role not in (''dominant'',''undefined'')%'),
  'only Dominant and Undefined roles may change their own visibility'
);

select extensions.ok(
  (select pg_get_functiondef('public.set_my_online_presence()'::regprocedure)
    ilike '%initiator_relation_role in (''dominant'',''undefined'')%'
    and pg_get_functiondef('public.set_my_online_presence()'::regprocedure)
    ilike '%invitee_relation_role in (''dominant'',''undefined'')%'),
  'only Dominant and Undefined participants can publish an online heartbeat'
);

select extensions.ok(
  exists(select 1 from pg_trigger where tgrelid='public.relationships'::regclass
    and tgname='clear_online_visibility_when_role_changes' and not tgisinternal)
  and (select pg_get_functiondef('public.clear_online_visibility_when_role_changes()'::regprocedure)
    ilike '%delete from public.relationship_presence_preferences%'
    and pg_get_functiondef('public.clear_online_visibility_when_role_changes()'::regprocedure)
    ilike '%initiator_relation_role%'
    and pg_get_functiondef('public.clear_online_visibility_when_role_changes()'::regprocedure)
    ilike '%invitee_relation_role%'),
  'changing to a submissive role clears the previous online opt-in for that relationship'
);

select extensions.ok(
  (select pg_get_functiondef('public.get_online_status(uuid[])'::regprocedure)
    ilike '%has_active_relationship_point_action%'
    and pg_get_functiondef('public.get_online_status(uuid[])'::regprocedure)
    ilike '%hide_online%'
    and pg_get_functiondef('public.get_online_status(uuid[])'::regprocedure)
    ilike '%slave%'),
  'the hide_online restriction prevents the Sub/Slave from seeing the assigned Top online'
);

select * from extensions.finish();
rollback;
