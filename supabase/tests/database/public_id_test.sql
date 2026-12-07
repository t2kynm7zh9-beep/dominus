begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(5);

select extensions.ok(
  exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='profiles'
      and column_name='public_id' and is_nullable='NO'
  ),
  'every profile has a required public ID'
);

select extensions.ok(
  exists (
    select 1 from pg_indexes
    where schemaname='public' and tablename='profiles'
      and indexname='profiles_public_id_unique' and indexdef ilike '%unique%'
  ),
  'public profile IDs are unique'
);

select extensions.ok(
  exists (
    select 1 from pg_attribute a
    join pg_class c on c.oid=a.attrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='profiles'
      and a.attname='public_id' and pg_get_expr(
        (select d.adbin from pg_attrdef d where d.adrelid=c.oid and d.adnum=a.attnum),
        c.oid
      ) ilike '%gen_random_uuid%'
  ),
  'public profile IDs are generated from random UUIDs'
);

select extensions.ok(
  exists (
    select 1 from pg_trigger t
    join pg_class c on c.oid=t.tgrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='profiles'
      and t.tgname='profiles_guard_public_id' and not t.tgisinternal
  ),
  'public profile IDs are protected by an immutability trigger'
);

select extensions.ok(
  not has_function_privilege('authenticated','public.guard_profile_public_id()','execute'),
  'authenticated users cannot call the internal public ID trigger function'
);

select * from extensions.finish();
rollback;
