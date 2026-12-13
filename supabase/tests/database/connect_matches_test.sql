begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(7);

select extensions.ok(
  exists (
    select 1 from pg_views
    where schemaname = 'public' and viewname = 'matches'
  ),
  'matches view exists'
);

select extensions.ok(
  exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'matches'
      and coalesce(c.reloptions, '{}'::text[]) @> array['security_invoker=true']
  ),
  'matches view runs with invoker security'
);



select extensions.ok(
  has_table_privilege('authenticated', 'public.matches', 'select'),
  'authenticated users can read their policy-filtered matches'
);

select extensions.ok(
  not has_table_privilege('anon', 'public.matches', 'select'),
  'anonymous users cannot read matches'
);

select extensions.ok(
  has_column_privilege('authenticated', 'public.matches', 'match_user_id', 'select')
  and has_column_privilege('authenticated', 'public.matches', 'matched_at', 'select'),
  'authenticated match fields are selectable'
);

select extensions.ok(
  not has_table_privilege('authenticated', 'public.age_assurance', 'select'),
  'match access does not expose age assurance records'
);

select extensions.ok(
  exists (
    select 1
    from pg_policies
    where schemaname = 'public'
      and tablename = 'likes'
      and policyname = 'users send a like to an eligible profile'
      and cmd = 'INSERT'
      and position('has_active_profile_consent' in coalesce(with_check, '')) > 0
      and position('is_visible' in coalesce(with_check, '')) > 0
  ),
  'sending a Connect like requires the sender active profile consent'
);

select * from extensions.finish();
rollback;
