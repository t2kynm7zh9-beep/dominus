begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(10);

select extensions.ok(
  (select rowsecurity from pg_tables where schemaname='public' and tablename='ai_processing_consents'),
  'AI processing consents has RLS enabled'
);
select extensions.ok(
  not has_table_privilege('anon','public.ai_processing_consents','select'),
  'anonymous users cannot read AI consent records'
);
select extensions.ok(
  not has_table_privilege('authenticated','public.intelligence_usage','select'),
  'browser users cannot inspect AI quota counters'
);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('50000000-0000-4000-8000-000000000001','authenticated','authenticated','intelligence-test@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

set local role authenticated;
select set_config('request.jwt.claim.sub','50000000-0000-4000-8000-000000000001',true);

select extensions.is(public.can_use_intelligence(), false, 'AI use is denied without age assurance and consent');

reset role;
insert into public.age_assurance(user_id,provider,status,verified_at)
values ('50000000-0000-4000-8000-000000000001','test-fixture','verified',now());
set local role authenticated;
select set_config('request.jwt.claim.sub','50000000-0000-4000-8000-000000000001',true);

insert into public.ai_processing_consents(user_id,policy_version)
values ('50000000-0000-4000-8000-000000000001','intelligence-ai-test-v1');

select extensions.is(public.can_use_intelligence(), true, 'verified adult with AI consent is eligible');

select extensions.is(
  (select count(*)::int from generate_series(1,5) where public.consume_intelligence_quota()),
  5,
  'five daily quota units can be consumed'
);

select extensions.is(public.consume_intelligence_quota(), false, 'sixth daily request is denied');

update public.ai_processing_consents
set withdrawn_at = now()
where user_id = '50000000-0000-4000-8000-000000000001'
  and withdrawn_at is null;

select extensions.is(public.can_use_intelligence(), false, 'AI use is denied after consent withdrawal');
select extensions.is(public.consume_intelligence_quota(), false, 'quota cannot be consumed after consent withdrawal');

reset role;
select extensions.is(
  (select request_count from public.intelligence_usage where user_id='50000000-0000-4000-8000-000000000001' and usage_day=(now() at time zone 'utc')::date),
  5,
  'quota counter stores exactly five requests'
);

select * from extensions.finish();
rollback;
