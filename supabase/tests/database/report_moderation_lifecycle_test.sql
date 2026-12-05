begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(10);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('61000000-0000-4000-8000-000000000001','authenticated','authenticated','reporter@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('61000000-0000-4000-8000-000000000002','authenticated','authenticated','reported@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('61000000-0000-4000-8000-000000000003','authenticated','authenticated','moderator@example.test','',now(),'{"provider":"email","providers":["email"],"role":"moderator"}','{}',now(),now());

-- A normal authenticated user submits a report.
set local role authenticated;
select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"61000000-0000-4000-8000-000000000001","role":"authenticated","app_metadata":{}}',true);

insert into public.reports (id,reporter_id,reported_user_id,category,details)
values (
  '62000000-0000-4000-8000-000000000001',
  '61000000-0000-4000-8000-000000000001',
  '61000000-0000-4000-8000-000000000002',
  'spam',
  'Integration test report'
);

select extensions.is(
  (select count(*)::int from public.reports where id='62000000-0000-4000-8000-000000000001'),
  1,
  'reporter can read the report they submitted'
);

-- The reported user cannot inspect someone else's report.
select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000002',true);
select set_config('request.jwt.claims','{"sub":"61000000-0000-4000-8000-000000000002","role":"authenticated","app_metadata":{}}',true);
select extensions.is(
  (select count(*)::int from public.reports where id='62000000-0000-4000-8000-000000000001'),
  0,
  'reported user cannot read another users report'
);

-- A non-moderator must not be able to invoke the moderation RPC.
select extensions.throws_ok(
  'select public.moderate_report(''62000000-0000-4000-8000-000000000001'',''reviewing'',''Unauthorized attempt'')',
  '42501',
  'Moderator access required',
  'ordinary users cannot change report moderation status through the RPC'
);

-- Moderator can read and transition the report using the audited RPC.
select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000003',true);
select set_config('request.jwt.claims','{"sub":"61000000-0000-4000-8000-000000000003","role":"authenticated","app_metadata":{"role":"moderator"}}',true);
select extensions.is(public.is_dom_moderator(), true, 'trusted moderator app_metadata claim is recognized');
select extensions.is(
  (select count(*)::int from public.reports where id='62000000-0000-4000-8000-000000000001'),
  1,
  'moderator can read the submitted report'
);
select extensions.is(
  public.moderate_report('62000000-0000-4000-8000-000000000001','reviewing','Taking a look'),
  true,
  'moderator can move a report into review'
);
select extensions.is(
  public.moderate_report('62000000-0000-4000-8000-000000000001','resolved','Reviewed in integration test'),
  true,
  'moderator can resolve a report'
);
select extensions.is(
  (select count(*)::int from public.report_moderation_events
   where report_id='62000000-0000-4000-8000-000000000001'),
  2,
  'each moderation transition creates an audit event'
);
select extensions.is(
  (select status from public.reports where id='62000000-0000-4000-8000-000000000001'),
  'resolved',
  'final report status is stored'
);
select extensions.throws_ok(
  $$ select public.moderate_report('62000000-0000-4000-8000-000000000001','reviewing','Attempt reopen') $$,
  '55000',
  'Closed reports cannot be changed',
  'resolved reports cannot be reopened'
);

reset role;
select * from extensions.finish();
rollback;
