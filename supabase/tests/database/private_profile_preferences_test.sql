begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(12);

select extensions.ok(
  (select count(*) = 2 and bool_and(rowsecurity)
   from pg_tables where schemaname='public'
   and tablename in ('profile_preference_consents','profile_preferences')),
  'RLS is enabled on both private preference tables'
);
select extensions.ok(
  not has_table_privilege('anon','public.profile_preferences','select'),
  'anonymous users cannot read private preferences'
);
select extensions.ok(
  not has_table_privilege('authenticated','public.profile_preferences','select') = false,
  'authenticated role has table privilege, constrained by owner-only RLS'
);
select extensions.ok(
  not has_table_privilege('authenticated','public.profile_preferences','delete') = false,
  'authenticated users can delete their own preference row'
);
select extensions.ok(
  not has_table_privilege('authenticated','public.profile_preference_consents','insert') = false,
  'authenticated users can record consent subject to age-verification RLS'
);
select extensions.ok(
  not has_table_privilege('anon','public.profile_preference_consents','select'),
  'anonymous users cannot read preference consent history'
);
select extensions.ok(
  exists(select 1 from pg_policies where schemaname='public'
    and tablename='profile_preferences' and policyname='users read their own private preferences'
    and qual like '%auth.uid()%'),
  'private preference read policy is scoped to auth.uid'
);
select extensions.ok(
  exists(select 1 from pg_policies where schemaname='public'
    and tablename='profile_preferences' and policyname='verified users manage preferences with active consent'
    and with_check like '%profile_preference_consents%'),
  'preference insert requires active consent'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgname='profile_preference_consents_delete_data' and not tgisinternal),
  'withdrawing preference consent triggers deletion of preference data'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgname='profile_preference_consents_guard_update' and not tgisinternal),
  'preference consent history is protected from editing'
);
select extensions.ok(
  (select proconfig @> array['search_path=""'] from pg_proc
   where oid='public.delete_private_preferences_on_withdrawal()'::regprocedure),
  'consent withdrawal trigger uses an empty search_path'
);
select extensions.ok(
  exists(select 1 from pg_constraint
   where conrelid='public.profile_preferences'::regclass
   and conname='profile_preferences_themes_allowed'),
  'interest themes are restricted to the approved set'
);

select * from extensions.finish();
rollback;
