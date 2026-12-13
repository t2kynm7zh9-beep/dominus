begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(3);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('92000000-0000-4000-8000-000000000001','authenticated','authenticated','block-backfill-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('92000000-0000-4000-8000-000000000002','authenticated','authenticated','block-backfill-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
  ('92000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
  ('92000000-0000-4000-8000-000000000002','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
  ('92000000-0000-4000-8000-000000000001','sensitive_profile','block-backfill-v1'),
  ('92000000-0000-4000-8000-000000000002','sensitive_profile','block-backfill-v1');

insert into public.profiles(id,handle,display_name,role,is_visible)
values
  ('92000000-0000-4000-8000-000000000001','block_backfill_a','Block Backfill A','dominant',true),
  ('92000000-0000-4000-8000-000000000002','block_backfill_b','Block Backfill B','slave',true);

insert into public.likes(sender_id,recipient_id)
values
  ('92000000-0000-4000-8000-000000000001','92000000-0000-4000-8000-000000000002'),
  ('92000000-0000-4000-8000-000000000002','92000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000001',true);
insert into public.relationships (
  id, initiator_id, invitee_id, status
) values (
  '92000000-0000-4000-8000-000000000010',
  '92000000-0000-4000-8000-000000000001',
  '92000000-0000-4000-8000-000000000002',
  'pending'
);

select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='92000000-0000-4000-8000-000000000010';

-- Model a historical block inserted before the durable-revocation trigger
-- existed. Fixture setup runs as the database owner, then the test applies
-- the exact backfill statement from the migration.
reset role;
insert into public.blocks(blocker_id, blocked_id)
values (
  '92000000-0000-4000-8000-000000000001',
  '92000000-0000-4000-8000-000000000002'
);

-- The installed trigger records the block in this test database. Remove only
-- that record to reproduce the pre-trigger historical state before backfill.
delete from public.relationship_access_revocations
where relationship_id='92000000-0000-4000-8000-000000000010';

-- Execute the same idempotent backfill statement as the migration.
insert into public.relationship_access_revocations (
  relationship_id, revoked_by, revoked_at
)
select r.id, b.blocker_id, coalesce(b.created_at, now())
from public.blocks b
join public.relationships r
  on (r.initiator_id=b.blocker_id and r.invitee_id=b.blocked_id)
  or (r.initiator_id=b.blocked_id and r.invitee_id=b.blocker_id)
on conflict (relationship_id) do nothing;

select extensions.is(
  (select count(*)::integer from public.relationship_access_revocations
   where relationship_id='92000000-0000-4000-8000-000000000010'),
  1,
  'backfill records a durable revocation for a pre-existing block'
);

-- Removing the block row (unblocking) must not restore shared access.
delete from public.blocks
where blocker_id='92000000-0000-4000-8000-000000000001'
  and blocked_id='92000000-0000-4000-8000-000000000002';

set local role authenticated;
select set_config('request.jwt.claim.sub','92000000-0000-4000-8000-000000000001',true);

select extensions.is(
  public.can_access_relationship_content('92000000-0000-4000-8000-000000000010'),
  false,
  'unblocking does not restore shared relationship content access'
);

-- Inspect the private revocation ledger as the database owner. The
-- authenticated role deliberately has no direct table privileges.
reset role;
select extensions.is(
  (select count(*)::integer from public.relationship_access_revocations
   where relationship_id='92000000-0000-4000-8000-000000000010'),
  1,
  'the durable revocation remains after the original block row is removed'
);

select * from extensions.finish();
rollback;
