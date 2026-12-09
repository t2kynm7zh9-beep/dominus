begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(9);

select extensions.ok(
  exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='profiles'
      and column_name='show_online_status'
      and column_default in ('false','false::boolean')
  ),
  'online visibility is an explicit opt-in and defaults off'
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
      and pg_get_functiondef(oid) ilike '%public.likes%'
  ),
  'online lookup expires stale heartbeats and scopes visibility to matches or active relationships without blocks'
);

select * from extensions.finish();
rollback;
