begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(10);

select extensions.ok(
  (select relrowsecurity from pg_class where oid='public.reports'::regclass),
  'RLS is enabled on user reports'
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
  'reporters cannot change or erase submitted reports'
);

select extensions.ok(
  exists(select 1 from pg_policies where schemaname='public'
    and tablename='reports' and cmd='INSERT'
    and with_check ~* 'reporter_id[[:space:]]*=[[:space:]]*[(][[:space:]]*select[[:space:]]+auth[.]uid[[:space:]]*[(][[:space:]]*[)][[:space:]]+as[[:space:]]+uid[[:space:]]*[(][[:space:]]*[)][[:space:]]+as[[:space:]]+uid'),
  'a report must be submitted as the authenticated reporter'
);

select extensions.ok(
  exists(select 1 from pg_policies where schemaname='public'
    and tablename='reports' and cmd='SELECT'
    and qual ~* 'reporter_id[[:space:]]*=[[:space:]]*[(][[:space:]]*select[[:space:]]+auth[.]uid'),
  'reporters can only read reports they submitted'
);

select extensions.ok(
  not exists(select 1 from pg_policies where schemaname='public'
    and tablename='reports' and cmd in ('UPDATE','DELETE','ALL')),
  'there are no client policies for changing or deleting reports'
);

select extensions.ok(
  exists(select 1 from pg_constraint where conrelid='public.reports'::regclass
    and conname='reports_no_self_report')
  and exists(select 1 from pg_constraint where conrelid='public.reports'::regclass
    and conname='reports_details_length'),
  'database constraints prevent self-reports and oversized report details'
);

select extensions.ok(
  exists(select 1 from pg_constraint
    where conrelid='public.reports'::regclass
      and pg_get_constraintdef(oid) like '%received%'
      and pg_get_constraintdef(oid) like '%reviewing%'
      and pg_get_constraintdef(oid) like '%resolved%'
      and pg_get_constraintdef(oid) like '%dismissed%'),
  'report status is restricted to the supported moderation states'
);

select extensions.ok(
  exists(select 1 from pg_constraint
    where conrelid='public.reports'::regclass
      and pg_get_constraintdef(oid) like '%fake_profile%'
      and pg_get_constraintdef(oid) like '%harassment%'
      and pg_get_constraintdef(oid) like '%underage_concern%'
      and pg_get_constraintdef(oid) like '%non_consensual_content%'
      and pg_get_constraintdef(oid) like '%spam%'
      and pg_get_constraintdef(oid) like '%other%'),
  'report categories are restricted to the documented choices'
);

select * from extensions.finish();
rollback;
