begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(7);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('20000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'photo-a@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
  ('20000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'photo-b@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
  ('20000000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'photo-c@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now());

insert into public.age_assurance (user_id, provider, status, verified_at)
values
  ('20000000-0000-4000-8000-000000000001', 'test-fixture', 'verified', now()),
  ('20000000-0000-4000-8000-000000000002', 'test-fixture', 'verified', now()),
  ('20000000-0000-4000-8000-000000000003', 'test-fixture', 'verified', now());

insert into public.profile_consents (user_id, purpose, consent_text_version)
values ('20000000-0000-4000-8000-000000000002', 'sensitive_profile', 'test-fixture-v1');

insert into public.profiles (id, handle, display_name, role, is_visible, avatar_path)
values ('20000000-0000-4000-8000-000000000002', 'photo_b_test', 'Photo B', 'sub', true,
        '20000000-0000-4000-8000-000000000002/avatar.jpg');

insert into storage.objects (bucket_id, name)
values ('profile-photos', '20000000-0000-4000-8000-000000000002/avatar.jpg');

insert into public.blocks (blocker_id, blocked_id)
values ('20000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000001');

set local role authenticated;

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);
select extensions.is(
  (select count(*)::int from storage.objects where bucket_id = 'profile-photos'),
  0,
  'A blocked viewer cannot read the profile photo even with its object path'
);

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000003', true);
select extensions.is(
  (select count(*)::int from storage.objects where bucket_id = 'profile-photos'),
  1,
  'An eligible unblocked adult can read the visible, consented profile photo'
);

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', true);
select extensions.is(
  (select count(*)::int from storage.objects where bucket_id = 'profile-photos'),
  1,
  'The photo owner retains access to their own private photo'
);

reset role;

-- Hiding a profile must revoke other viewers immediately without locking
-- the owner out of their own private object.
update public.profiles set is_visible = false
where id = '20000000-0000-4000-8000-000000000002';

set local role authenticated;
select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000003', true);
select extensions.is(
  (select count(*)::int from storage.objects where bucket_id = 'profile-photos'),
  0,
  'Hiding a profile immediately revokes other users photo access'
);

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', true);
select extensions.is(
  (select count(*)::int from storage.objects where bucket_id = 'profile-photos'),
  1,
  'The owner retains access to their photo while the profile is hidden'
);

reset role;
update public.profiles set is_visible = true
where id = '20000000-0000-4000-8000-000000000002';

-- Simulate a verified withdrawal. The consent-history trigger preserves the row,
-- while Storage access must disappear immediately for every other account.
update public.profile_consents
set withdrawn_at = now()
where user_id = '20000000-0000-4000-8000-000000000002'
  and purpose = 'sensitive_profile'
  and withdrawn_at is null;

set local role authenticated;
select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000003', true);
select extensions.is(
  (select count(*)::int from storage.objects where bucket_id = 'profile-photos'),
  0,
  'Withdrawing profile consent immediately revokes other users photo access'
);

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', true);
select extensions.is(
  (select count(*)::int from storage.objects where bucket_id = 'profile-photos'),
  1,
  'The owner retains access to their photo after withdrawing public profile consent'
);

reset role;
select * from extensions.finish();
rollback;
