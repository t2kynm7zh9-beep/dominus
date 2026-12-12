begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(39);
select extensions.ok(exists(select 1 from information_schema.columns where table_schema='public' and table_name='relationship_rulesets' and column_name='mode'),'rulesets have an explicit Remote/physical mode');
select extensions.ok(exists(select 1 from information_schema.columns where table_schema='public' and table_name='relationship_rulesets' and column_name='concrete_rules'),'rulesets store concrete selected rules');
select extensions.ok(exists(select 1 from information_schema.columns where table_schema='public' and table_name='relationship_rulesets' and column_name='hide_after_acceptance'),'rulesets can hide physical content after acceptance');
select extensions.ok(exists(select 1 from pg_trigger where tgrelid='public.relationship_rulesets'::regclass and tgname='relationship_rulesets_context_guard' and not tgisinternal),'ruleset context is validated by a trigger');
select extensions.ok(exists(select 1 from pg_constraint where conrelid='public.relationship_rulesets'::regclass and conname='relationship_rulesets_concrete_rules_shape'),'concrete rules have a strict structured shape');
select extensions.ok(exists(select 1 from pg_constraint where conrelid='public.relationship_rulesets'::regclass and conname='relationship_rulesets_hide_only_physical'),'only physical rulesets may be hidden after acceptance');
select extensions.ok(exists(select 1 from pg_constraint where conrelid='public.roulette_sessions'::regclass and conname='roulette_top_only_is_physical'),'top-only Roulette sessions must be physical');
select extensions.ok(exists(select 1 from pg_policies where schemaname='public' and tablename='relationship_rulesets' and cmd='SELECT' and qual like '%hide_after_acceptance%'),'accepted top-only physical rulesets are hidden from the recipient');
select extensions.ok(exists(select 1 from information_schema.columns where table_schema='public' and table_name='roulette_sessions' and column_name='interaction_mode'),'roulette sessions store their context');
select extensions.ok(exists(select 1 from information_schema.columns where table_schema='public' and table_name='roulette_sessions' and column_name='display_mode'),'roulette sessions store their display privacy');
select extensions.ok(exists(select 1 from pg_policies where schemaname='public' and tablename='roulette_sessions' and cmd='SELECT' and qual like '%display_mode%'),'top-only Roulette sessions are private at row level');
select extensions.ok(not has_function_privilege('authenticated','public.create_roulette_session(uuid,text,text)','execute'),'the legacy shared-round creator is disabled in favor of private-by-default delivery');
select extensions.ok(not has_function_privilege('anon','public.create_roulette_session(uuid,text,text)','execute'),'anonymous users cannot create shared Roulette rounds');
select extensions.ok(to_regprocedure('public.create_roulette_session(uuid,text)') is null,'the old context-free Roulette RPC is removed');
select extensions.ok(has_function_privilege('authenticated','public.create_top_only_roulette_session(uuid,text)','execute'),'authenticated users can call the guarded top-only RPC');
select extensions.ok(not has_function_privilege('anon','public.create_top_only_roulette_session(uuid,text)','execute'),'anonymous users cannot start top-only rounds');
select extensions.ok(exists(select 1 from pg_proc where oid='public.create_top_only_roulette_session(uuid,text)'::regprocedure and prosecdef and coalesce(proconfig,'{}'::text[]) @> array['search_path=""']),'top-only session creation is security definer with an empty search_path');
select extensions.ok(exists(select 1 from pg_proc where oid='public.mark_roulette_ready(uuid)'::regprocedure and prosecdef),'shared roulette reveal remains server-controlled');
select extensions.ok(
  not exists(select 1 from information_schema.columns where table_schema='public' and table_name='roulette_sessions' and column_name='ruleset_id'),
  'Roulette sessions do not require or store a DYNAMIC ruleset'
);
select extensions.ok(
  not exists(select 1 from pg_trigger where tgrelid='public.roulette_sessions'::regclass and tgname='roulette_sessions_ruleset_guard' and not tgisinternal)
  and to_regprocedure('public.bind_roulette_ruleset()') is null,
  'the former DYNAMIC ruleset guard is removed from Roulette'
);
select extensions.ok(
  position('Open the active relationship chat before using Roulette' in pg_get_functiondef('public.create_dominant_roulette_session(uuid,text,text)'::regprocedure)) > 0,
  'Roulette creation is restricted to the active chat relationship context'
);
select extensions.ok(
  position('p.mode in (session_row.interaction_mode,''hybrid'')' in pg_get_functiondef('public.mark_roulette_ready(uuid)'::regprocedure)) > 0,
  'shared Roulette only reveals activities compatible with the selected Remote or physical context'
);
select extensions.ok(
  position('p.mode in (''in_person'',''hybrid'')' in pg_get_functiondef('public.create_top_only_roulette_session(uuid,text)'::regprocedure)) > 0,
  'top-only Roulette only selects physical or hybrid activities'
);

select extensions.ok(
  position('and rs_latest.status = ''accepted''' in pg_get_functiondef('public.create_top_only_roulette_session(uuid,text)'::regprocedure)) > 0,
  'top-only creation resolves the latest accepted physical ruleset, not a newer draft'
);
select extensions.ok(
  position('and rs_latest.status = ''accepted''' in pg_get_functiondef('public.confirm_top_only_roulette_session(uuid,text)'::regprocedure)) > 0,
  'top-only confirmation resolves the latest accepted physical ruleset, not a newer draft'
);
select extensions.ok(has_function_privilege('authenticated','public.confirm_top_only_roulette_session(uuid,text)','execute'),'Dominant can confirm a top-only result after obtaining verbal acceptance');
select extensions.ok(exists(select 1 from information_schema.columns where table_schema='public' and table_name='roulette_sessions' and column_name='top_only_confirmed_by'),'top-only verbal confirmation records the confirming Dominant');
select extensions.ok(exists(select 1 from information_schema.columns where table_schema='public' and table_name='roulette_sessions' and column_name='top_only_confirmed_at'),'top-only verbal confirmation records its timestamp');
select extensions.ok(not has_function_privilege('anon','public.confirm_top_only_roulette_session(uuid,text)','execute'),'anonymous users cannot confirm a top-only result');
select extensions.ok(exists(select 1 from pg_proc where oid='public.respond_roulette(uuid,text)'::regprocedure and prosecdef),'shared response RPC is guarded server-side');
select extensions.ok(exists(select 1 from pg_proc where oid='public.cancel_roulette_session(uuid)'::regprocedure and prosecdef),'session cancellation is guarded server-side');
select extensions.ok(exists(select 1 from pg_proc where oid='public.get_my_roulette_state(uuid)'::regprocedure and prosecdef),'private session state is returned only through the guarded RPC');

select extensions.ok(position('can_manage_roulette_relationship(target_relationship_id)' in pg_get_functiondef('public.create_top_only_roulette_session(uuid,text)'::regprocedure)) > 0,'private top-only Roulette is available to the assigned Top or either undecided participant');
select extensions.ok(position('can_manage_roulette_relationship(session_row.relationship_id)' in pg_get_functiondef('public.confirm_top_only_roulette_session(uuid,text)'::regprocedure)) > 0,'only the assigned Top or an undecided participant can confirm a private top-only activity');

select extensions.ok(position('created_by <> auth.uid()' in pg_get_functiondef('public.stop_roulette_session(uuid)'::regprocedure)) = 0,'either relationship participant can stop an accepted top-only activity');

select extensions.ok(has_function_privilege('authenticated','public.stop_active_top_only_roulette_session(uuid)','execute') and not has_function_privilege('anon','public.stop_active_top_only_roulette_session(uuid)','execute'),'either authenticated relationship participant can invoke the private-session stop control');
select extensions.ok(exists(select 1 from pg_proc where oid='public.stop_active_top_only_roulette_session(uuid)'::regprocedure and prosecdef and coalesce(proconfig,'{}'::text[]) @> array['search_path=""']),'private-session stop control is security definer with an empty search_path');
select extensions.ok(not has_function_privilege('anon','public.guard_relationship_ruleset_context()','execute'),'anonymous users cannot invoke the internal ruleset trigger function directly');
select extensions.ok(not has_function_privilege('authenticated','public.guard_relationship_ruleset_context()','execute'),'signed-in users cannot invoke the internal ruleset trigger function directly');
select * from extensions.finish();
rollback;
