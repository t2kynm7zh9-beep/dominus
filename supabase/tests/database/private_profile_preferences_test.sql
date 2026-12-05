begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(13);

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
  has_table_privilege('authenticated','public.profile_preferences','select'),
  'authenticated role has table privilege, constrained by owner-only RLS'
);
select extensions.ok(
  has_table_privilege('authenticated','public.profile_preferences','delete'),
  'authenticated users can delete their own preference row'
);
select extensions.ok(
  has_table_privilege('authenticated','public.profile_preference_consents','insert'),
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

select extensions.ok(
  exists(select 1 from pg_indexes
   where schemaname='public'
   and indexname='profile_preference_consents_one_active_idx'
   and indexdef ilike '%where (withdrawn_at IS NULL)%'),
  'only one active private-preference consent can exist per user'
);

select * from extensions.finish();
rollback;
