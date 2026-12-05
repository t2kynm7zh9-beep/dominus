begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(7);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('20000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'dynamic-a@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
  ('20000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'dynamic-b@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
  ('20000000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'dynamic-c@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now());

insert into public.age_assurance (user_id, provider, status, verified_at)
values
  ('20000000-0000-4000-8000-000000000001', 'test-fixture', 'verified', now()),
  ('20000000-0000-4000-8000-000000000002', 'test-fixture', 'verified', now());

insert into public.profile_consents (user_id, purpose, consent_text_version)
values
  ('20000000-0000-4000-8000-000000000001', 'sensitive_profile', 'dynamic-test-v1'),
  ('20000000-0000-4000-8000-000000000002', 'sensitive_profile', 'dynamic-test-v1');

insert into public.profiles (id, handle, display_name, role, city, is_visible)
values
  ('20000000-0000-4000-8000-000000000001', 'dynamic_a_test', 'Dynamic A', 'dominant', 'Aalborg', true),
  ('20000000-0000-4000-8000-000000000002', 'dynamic_b_test', 'Dynamic B', 'sub', 'Aarhus', true);

insert into public.likes (sender_id, recipient_id)
values
  ('20000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000002'),
  ('20000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000001');

-- The invitee is the only party allowed to activate an invitation.
set local role authenticated;
select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);

insert into public.relationships (id, initiator_id, invitee_id)
values (
  '30000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000002'
);

select extensions.is(
  (select status from public.relationships where id='30000000-0000-4000-8000-000000000001'),
  'pending',
  'relationship starts pending'
);

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000003', true);
select extensions.is(
  (select count(*)::int from public.relationships where id='30000000-0000-4000-8000-000000000001'),
  0,
  'non-participant cannot read relationship'
);

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', true);
update public.relationships set status='active'
where id='30000000-0000-4000-8000-000000000001';

select extensions.is(
  (select status from public.relationships where id='30000000-0000-4000-8000-000000000001'),
  'active',
  'invitee can accept relationship'
);

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);
insert into public.relationship_tasks (
  id, relationship_id, created_by, assigned_to, title, description, mode, intensity
) values (
  '40000000-0000-4000-8000-000000000001',
  '30000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000002',
  'Testopgave',
  'En ufarlig testopgave til automatiseret kontrol.',
  'remote',
  'low'
);

select extensions.is(
  (select status from public.relationship_tasks where id='40000000-0000-4000-8000-000000000001'),
  'proposed',
  'task starts as proposed'
);

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', true);
update public.relationship_tasks set status='accepted'
where id='40000000-0000-4000-8000-000000000001';

select extensions.is(
  (select status from public.relationship_tasks where id='40000000-0000-4000-8000-000000000001'),
  'accepted',
  'assignee can accept task'
);

update public.relationship_tasks set status='completed'
where id='40000000-0000-4000-8000-000000000001';

select extensions.is(
  (select status from public.relationship_tasks where id='40000000-0000-4000-8000-000000000001'),
  'completed',
  'assignee can complete accepted task'
);

select extensions.ok(
  has_table_privilege('authenticated','public.relationship_tasks','select')
  and has_table_privilege('authenticated','public.relationship_tasks','insert')
  and has_table_privilege('authenticated','public.relationships','select')
  and not has_table_privilege('anon','public.relationships','select'),
  'DYNAMIC grants are limited to authenticated users'
);

reset role;
select * from extensions.finish();
rollback;
