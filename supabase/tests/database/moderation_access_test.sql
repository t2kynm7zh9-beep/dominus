begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(9);

select extensions.ok(
  (select relrowsecurity from pg_class where oid='public.reports'::regclass),
  'RLS is enabled on the reports table'
);

select extensions.ok(
  not has_table_privilege('anon','public.reports','select')
  and not has_table_privilege('anon','public.reports','insert'),
  'anonymous users cannot read or submit reports'
);

select extensions.ok(
  has_table_privilege('authenticated','public.reports','insert')
  and has_table_privilege('authenticated','public.reports','select'),
  'authenticated users can submit reports and read their own reports subject to RLS'
);

select extensions.ok(
  not has_table_privilege('authenticated','public.reports','update')
  and not has_table_privilege('authenticated','public.reports','delete'),
  'reporters cannot alter or erase submitted reports'
);

select extensions.ok(
  exists(select 1 from pg_policies where schemaname='public'
    and tablename='reports' and cmd='INSERT'
    and with_check ~* 'reporter_id[[:space:]]*=[[:space:]]*[(][[:space:]]*select[[:space:]]+auth[.]uid[[:space:]]*[(][[:space:]]*[)][[:space:]]+as[[:space:]]+uid'),
  'report submissions must identify the authenticated reporter'
);

select extensions.ok(
  exists(select 1 from pg_policies where schemaname='public'
    and tablename='reports' and cmd='SELECT'
    and qual ~* 'reporter_id[[:space:]]*=[[:space:]]*[(][[:space:]]*select[[:space:]]+auth[.]uid[[:space:]]*[(][[:space:]]*[)][[:space:]]+as[[:space:]]+uid'),
  'reporters can only read their own reports'
);

select extensions.ok(
  not exists(select 1 from pg_policies where schemaname='public'
    and tablename='reports' and cmd in ('UPDATE','DELETE','ALL')),
  'there are no client policies for changing or deleting reports'
);

select extensions.ok(
  exists(select 1 from pg_constraint
    where conrelid='public.reports'::regclass
      and conname='reports_no_self_report'),
  'users cannot report themselves'
);

select extensions.ok(
  exists(select 1 from pg_constraint
    where conrelid='public.reports'::regclass
      and conname='reports_details_length'),
  'report details have a database-enforced length limit'
);

select * from extensions.finish();
rollback;
