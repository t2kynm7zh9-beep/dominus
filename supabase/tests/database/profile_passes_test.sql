begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(8);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('92000000-0000-4000-8000-000000000001','authenticated','authenticated','pass-a@example.test','',now(),'{ "provider":"email","providers":["email"] }','{}',now(),now()),
 ('92000000-0000-4000-8000-000000000002','authenticated','authenticated','pass-b@example.test','',now(),'{ "provider":"email","providers":["email"] }','{}',now(),now()),
 ('92000000-0000-4000-8000-000000000003','authenticated','authenticated','pass-c@example.test','',now(),'{ "provider":"email","providers":["email"] }','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('92000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('92000000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('92000000-0000-4000-8000-000000000003','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('92000000-0000-4000-8000-000000000001','sensitive_profile','passes-v1'),
 ('92000000-0000-4000-8000-000000000002','sensitive_profile','passes-v1'),
 ('92000000-0000-4000-8000-000000000003','sensitive_profile','passes-v1');

insert into public.profiles(id,handle,display_name,role,city,is_visible)
values
 ('92000000-0000-4000-8000-000000000001','pass_a','Pass A','dominant','Aalborg',true),
 ('92000000-0000-4000-8000-000000000002','pass_b','Pass B','sub','Aarhus',true),
 ('92000000-0000-4000-8000-000000000003','pass_c','Pass C','slave','Odense',false);

set local role authenticated;
select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000001',true);
select extensions.ok(
  has_table_privilege('authenticated','public.profile_passes','select')
  and has_table_privilege('authenticated','public.profile_passes','insert'),
  'authenticated users can read and create pass decisions'
);
insert into public.profile_passes(user_id,passed_user_id)
values ('92000000-0000-4000-8000-000000000001','92000000-0000-4000-8000-000000000002');
select extensions.is(
  (select count(*)::int from public.profile_passes),
  1,
  'a member can save a pass for an eligible visible profile'
);
select extensions.is(
  (select count(*)::int from public.profile_passes where user_id=auth.uid()),
  1,
  'the author can read their own pass'
);
select extensions.throws_ok(
  $$insert into public.profile_passes(user_id,passed_user_id) values (auth.uid(),'92000000-0000-4000-8000-000000000003')$$,
  '42501',
  null,
  'a member cannot pass a hidden profile'
);
select extensions.throws_ok(
  $$insert into public.profile_passes(user_id,passed_user_id) values (auth.uid(),auth.uid())$$,
  '42501',
  null,
  'row-level security rejects a self-pass'
);
select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000002',true);
select extensions.is(
  (select count(*)::int from public.profile_passes),
  0,
  'another member cannot read someone else’s pass decisions'
);
select extensions.throws_ok(
  $$insert into public.profile_passes(user_id,passed_user_id) values ('92000000-0000-4000-8000-000000000001','92000000-0000-4000-8000-000000000003')$$,
  '42501',
  null,
  'a member cannot create passes on behalf of another account'
);
select extensions.ok(
  not has_table_privilege('authenticated','public.profile_passes','update')
  and not has_table_privilege('authenticated','public.profile_passes','delete'),
  'pass decisions cannot be edited or deleted through the client'
);
reset role;
select * from extensions.finish();
rollback;
