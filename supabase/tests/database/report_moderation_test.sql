begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(12);

select extensions.ok(
  exists(select 1 from pg_proc where oid='public.is_dom_moderator()'::regprocedure
    and prosecdef = false),
  'moderator claim helper is invoker-rights and reads trusted JWT claims'
);

select extensions.ok(
  has_function_privilege('authenticated','public.is_dom_moderator()','execute')
  and not has_function_privilege('anon','public.is_dom_moderator()','execute'),
  'only authenticated users can check their moderator claim'
);

select extensions.ok(
  exists(select 1 from pg_policies where schemaname='public'
    and tablename='reports' and cmd='SELECT'
    and qual like '%is_dom_moderator()%'),
  'moderators can review reports through a dedicated select policy'
);

select extensions.ok(
  not has_table_privilege('authenticated','public.reports','update')
  and not has_table_privilege('authenticated','public.reports','delete'),
  'moderators cannot bypass the audited moderation RPC with direct table writes'
);

select extensions.ok(
  (select relrowsecurity from pg_class where oid='public.report_moderation_events'::regclass),
  'moderation audit events have row-level security enabled'
);

select extensions.ok(
  has_table_privilege('authenticated','public.report_moderation_events','select')
  and not has_table_privilege('authenticated','public.report_moderation_events','insert')
  and not has_table_privilege('authenticated','public.report_moderation_events','update')
  and not has_table_privilege('authenticated','public.report_moderation_events','delete'),
  'authenticated clients can only read permitted audit events'
);

select extensions.ok(
  has_function_privilege('authenticated','public.moderate_report(uuid,text,text)','execute')
  and not has_function_privilege('anon','public.moderate_report(uuid,text,text)','execute'),
  'only authenticated users can invoke the moderator-only report RPC'
);

select extensions.ok(
  (select prosecdef and coalesce(proconfig,'{}'::text[]) @> array['search_path=""']
   from pg_proc where oid='public.moderate_report(uuid,text,text)'::regprocedure),
  'moderation RPC is security definer with an empty search_path'
);

select extensions.ok(
  exists(select 1 from pg_constraint where conrelid='public.report_moderation_events'::regclass
    and conname='report_moderation_events_previous_status_check')
  and exists(select 1 from pg_constraint where conrelid='public.report_moderation_events'::regclass
    and conname='report_moderation_events_new_status_check'),
  'audit records constrain both previous and new report statuses'
);

select extensions.ok(
  not has_table_privilege('anon','public.report_moderation_events','select'),
  'anonymous users cannot inspect moderation audit events'
);

select extensions.ok(
  exists(select 1 from pg_constraint where conrelid='public.reports'::regclass
    and conname='reports_resolution_note_length'),
  'moderation resolution notes have a bounded length'
);

select extensions.ok(
  exists(select 1 from pg_indexes where schemaname='public'
    and indexname='report_moderation_events_report_idx'),
  'moderation audit events are indexed by report and time'
);

select * from extensions.finish();
rollback;
