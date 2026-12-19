begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(15);

select extensions.ok(
  (select bool_and(rowsecurity) from pg_tables
   where schemaname='public' and tablename in ('roulette_activity_pool','roulette_sessions','roulette_ready','roulette_responses')),
  'RLS is enabled on all Roulette tables'
);
select extensions.ok(
  not has_table_privilege('anon','public.roulette_activity_pool','select'),
  'anonymous users cannot read the Roulette activity pool directly'
);
select extensions.ok(
  not has_table_privilege('authenticated','public.roulette_activity_pool','select'),
  'authenticated users cannot read the curated pool directly'
);
select extensions.ok(
  has_table_privilege('authenticated','public.roulette_sessions','select'),
  'authenticated users can read their own relationship sessions through RLS'
);
select extensions.ok(
  not has_table_privilege('authenticated','public.roulette_ready','select'),
  'participants cannot inspect the other participant readiness row'
);
select extensions.ok(
  not has_table_privilege('authenticated','public.roulette_responses','select'),
  'participants cannot inspect the other participant decision row'
);
select extensions.ok(
  has_function_privilege('authenticated','public.create_dominant_roulette_session(uuid,text,text)','execute')
  and not has_function_privilege('authenticated','public.create_roulette_session(uuid,text,text)','execute'),
  'authenticated users can use the private-by-default creator; the legacy shared creator is disabled'
);
select extensions.ok(
  not has_function_privilege('anon','public.create_dominant_roulette_session(uuid,text,text)','execute'),
  'anonymous users cannot create Roulette sessions'
);
select extensions.ok(
  has_function_privilege('authenticated','public.mark_roulette_ready(uuid)','execute'),
  'authenticated users can mark themselves ready'
);
select extensions.ok(
  has_function_privilege('authenticated','public.respond_roulette(uuid,text)','execute'),
  'authenticated users can submit their own decision'
);
select extensions.ok(
  has_function_privilege('authenticated','public.get_my_roulette_state(uuid)','execute'),
  'authenticated users can inspect only their own readiness and decision'
);
select extensions.ok(
  not has_function_privilege('anon','public.get_my_roulette_state(uuid)','execute'),
  'anonymous users cannot inspect Roulette state'
);
select extensions.ok(
  (select count(*) >= 35 from public.roulette_activity_pool where active),
  'the curated activity pool contains at least 35 active entries'
);
select extensions.ok(
  exists(select 1 from pg_indexes where schemaname='public' and indexname='roulette_one_open_session_per_relationship'),
  'only one waiting or revealed round can exist per relationship'
);
select extensions.ok(
  exists(select 1 from pg_publication_tables
    where pubname='supabase_realtime' and schemaname='public' and tablename='roulette_sessions'),
  'session changes are published for realtime clients'
);

select * from extensions.finish();
rollback;
