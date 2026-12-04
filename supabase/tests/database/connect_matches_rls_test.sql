begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(4);

-- Isolated synthetic users; the transaction is rolled back at the end.
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('10000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'connect-a@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
  ('10000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'connect-b@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
  ('10000000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'connect-c@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now());

insert into public.age_assurance (user_id, provider, status, verified_at)
values
  ('10000000-0000-4000-8000-000000000001', 'test-fixture', 'verified', now()),
  ('10000000-0000-4000-8000-000000000002', 'test-fixture', 'verified', now());

insert into public.profile_consents (user_id, purpose, consent_text_version)
values
  ('10000000-0000-4000-8000-000000000001', 'sensitive_profile', 'test-fixture-v1'),
  ('10000000-0000-4000-8000-000000000002', 'sensitive_profile', 'test-fixture-v1');

insert into public.profiles (id, handle, display_name, role, city, is_visible)
values
  ('10000000-0000-4000-8000-000000000001', 'connect_a_test', 'Connect A', 'dominant', 'Aalborg', true),
  ('10000000-0000-4000-8000-000000000002', 'connect_b_test', 'Connect B', 'sub', 'Aarhus', true),
  ('10000000-0000-4000-8000-000000000003', 'connect_c_test', 'Connect C', 'switch', 'Odense', true);

insert into public.likes (sender_id, recipient_id)
values
  ('10000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002'),
  ('10000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000001'),
  ('10000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000002'),
  ('10000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000003');

-- Run the view as the actual authenticated database role, not as the table owner.
set local role authenticated;

select set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000001', true);
select extensions.is((select count(*)::int from public.matches), 1, 'User A sees the mutual match with B');

select set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000002', true);
select extensions.is((select count(*)::int from public.matches), 1, 'User B sees the mutual match with A');

select set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000003', true);
select extensions.is((select count(*)::int from public.matches), 0, 'Unverified user C cannot see a match');

-- User B blocks A. The match must disappear for both parties.
select set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000002', true);
insert into public.blocks (blocker_id, blocked_id)
values ('10000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000001');

select set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000001', true);
select extensions.is((select count(*)::int from public.matches), 0, 'A no longer sees B after B blocks A');

reset role;

select * from extensions.finish();
rollback;
