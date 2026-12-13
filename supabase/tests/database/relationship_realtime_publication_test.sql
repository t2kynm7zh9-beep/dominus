begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(1);

select extensions.is(
  (
    select count(*)::integer
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'relationships'
  ),
  1,
  'relationship state changes are published to Supabase Realtime exactly once'
);

select * from extensions.finish();
rollback;
