begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(7);

select extensions.ok(
  not exists (
    select 1 from pg_trigger
    where tgrelid='auth.users'::regclass
      and tgname='on_auth_user_created_age_declaration'
      and not tgisinternal
  ),
  'signup metadata cannot invoke an age declaration trigger'
);
select extensions.ok(
  to_regprocedure('public.handle_new_user_age_declaration()') is null,
  'legacy signup metadata handler is removed'
);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values (
  '93000000-0000-4000-8000-000000000001',
  'authenticated','authenticated','metadata-age-test@example.test','',now(),
  '{"provider":"email","providers":["email"]}',
  '{"age_declaration":"true"}',
  now(),now()
);
select extensions.is(
  (select count(*)::int from public.age_assurance where user_id='93000000-0000-4000-8000-000000000001'),
  0,
  'user-editable signup metadata cannot create age assurance'
);

-- Simulate a legacy self-declaration that still contains a DOB.
insert into public.age_assurance(user_id, provider, status, verified_at, expires_at, date_of_birth)
values (
  '93000000-0000-4000-8000-000000000001',
  'self_declaration',
  'verified',
  now(),
  null,
  date '1990-01-01'
);

set local role authenticated;
select set_config('request.jwt.claim.sub','93000000-0000-4000-8000-000000000001',true);
select extensions.is(public.declare_adult(),true,
  'a signed-in user can explicitly record their own 18+ declaration');
reset role;
select extensions.is(
  (select provider from public.age_assurance where user_id='93000000-0000-4000-8000-000000000001'),
  'self_declaration',
  'the declaration is attributed only to the signed-in user'
);
select extensions.is(
  (select date_of_birth from public.age_assurance where user_id='93000000-0000-4000-8000-000000000001'),
  null::date,
  'the checkbox-only declaration clears any legacy date of birth'
);
select extensions.ok(
  not has_function_privilege('authenticated','public.declare_adult(date)','EXECUTE'),
  'the legacy date-of-birth declaration RPC is unavailable to browser users'
);
select * from extensions.finish();
rollback;
