begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(18);

select extensions.ok(
  exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='profiles'
      and column_name='public_id' and is_nullable='NO'
  ),
  'every profile has a required public ID'
);

select extensions.ok(
  exists (
    select 1 from pg_indexes
    where schemaname='public' and tablename='profiles'
      and indexname='profiles_public_id_unique' and indexdef ilike '%unique%'
  ),
  'public profile IDs are unique'
);

select extensions.ok(
  exists (
    select 1 from pg_attribute a
    join pg_class c on c.oid=a.attrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='profiles'
      and a.attname='public_id' and pg_get_expr(
        (select d.adbin from pg_attrdef d where d.adrelid=c.oid and d.adnum=a.attnum),
        c.oid
      ) ilike '%gen_random_uuid%'
  ),
  'public profile IDs are generated from random UUIDs'
);

select extensions.ok(
  exists (
    select 1 from pg_trigger t
    join pg_class c on c.oid=t.tgrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='profiles'
      and t.tgname='profiles_guard_public_id' and not t.tgisinternal
  ),
  'public profile IDs are protected by an immutability trigger'
);

select extensions.ok(
  not has_function_privilege('authenticated','public.guard_profile_public_id()','execute'),
  'authenticated users cannot call the internal public ID trigger function'
);


insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('91000000-0000-4000-8000-000000000001','authenticated','authenticated','public-id-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('91000000-0000-4000-8000-000000000002','authenticated','authenticated','public-id-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('91000000-0000-4000-8000-000000000003','authenticated','authenticated','public-id-c@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('91000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('91000000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('91000000-0000-4000-8000-000000000003','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('91000000-0000-4000-8000-000000000001','sensitive_profile','public-id-v1'),
 ('91000000-0000-4000-8000-000000000002','sensitive_profile','public-id-v1'),
 ('91000000-0000-4000-8000-000000000003','sensitive_profile','public-id-v1');

insert into public.profiles(id,handle,display_name,role,city,bio,is_visible)
values
 ('91000000-0000-4000-8000-000000000001','public_id_a','Public ID A','dominant','Aalborg','Test profile A',true),
 ('91000000-0000-4000-8000-000000000002','public_id_b','Public ID B','sub','Aarhus','Test profile B',true),
 ('91000000-0000-4000-8000-000000000003','public_id_c','Public ID C','slave','Odense','Test profile C',false);

-- Capture test IDs while running as the migration owner. The authenticated
-- role intentionally has no direct SELECT access to profiles.public_id.
create temporary table public_id_test_ids (
  user_id uuid primary key,
  public_id text not null
) on commit drop;
insert into public_id_test_ids(user_id,public_id)
select id,public_id from public.profiles
where id in (
 '91000000-0000-4000-8000-000000000002',
 '91000000-0000-4000-8000-000000000003'
);
grant select on public_id_test_ids to authenticated;
create temporary table private_id_invite_result (relationship_id uuid not null) on commit drop;
grant select,insert on private_id_invite_result to authenticated;

set local role authenticated;
select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);

select extensions.ok(
  public.get_my_public_id() ~ '^DOM-[0-9A-F]{32}$',
  'authenticated users can retrieve their own public ID'
);
select extensions.is(
  length(public.get_my_public_id()),
  36,
  'public ID uses the expected fixed-length DOMINUS format'
);
select extensions.is(
  (select count(*)::int from public.lookup_profile_by_public_id(
    (select public_id from public_id_test_ids where user_id='91000000-0000-4000-8000-000000000002')
  )),
  1,
  'an eligible user can resolve an exact shared public ID'
);
select extensions.is(
  (select count(*)::int from public.lookup_profile_by_public_id('DOM-NOT-A-VALID-ID')),
  0,
  'malformed identifiers never resolve a profile'
);
select extensions.is(
  (select count(*)::int from public.lookup_profile_by_public_id(lower(
    (select public_id from public_id_test_ids where user_id='91000000-0000-4000-8000-000000000002')
  ))),
  0,
  'lookup requires the exact canonical public ID'
);
select extensions.is(
  (select count(*)::int from public.lookup_profile_by_public_id(
    (select public_id from public_id_test_ids where user_id='91000000-0000-4000-8000-000000000003')
  )),
  1,
  'a hidden profile can be resolved by its exact shared DOMINUS ID'
);
select extensions.ok(
  not has_column_privilege('authenticated','public.profiles','public_id','SELECT'),
  'public IDs cannot be enumerated through direct profile reads'
);
select extensions.ok(
  not has_column_privilege('authenticated','public.profiles','public_id','INSERT')
  and not has_column_privilege('authenticated','public.profiles','public_id','UPDATE'),
  'users cannot choose or change their public ID through profile writes'
);

-- Exact private-ID matching is allowed between two hidden profiles.
-- Public discovery remains separate and continues to require visibility.
update public.profiles set is_visible=false
where id='91000000-0000-4000-8000-000000000001';
select extensions.lives_ok(
  $fn$select public.create_connect_invitation_by_public_id(
    (select public_id from public_id_test_ids where user_id='91000000-0000-4000-8000-000000000003'),
    'slave'
  )$fn$,
  'two hidden, consenting and age-verified users can connect through an exact shared DOMINUS ID'
);
select extensions.is(
  (select count(*)::int from public.relationships
   where initiator_id='91000000-0000-4000-8000-000000000001'
     and invitee_id='91000000-0000-4000-8000-000000000003'),
  1,
  'a private-ID invitation is created even when both profiles are hidden'
);
update public.profiles set is_visible=true
where id='91000000-0000-4000-8000-000000000001';

insert into public.blocks(blocker_id,blocked_id)
values ('91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000002');
select extensions.throws_ok(
  $fn$select public.create_connect_invitation_by_public_id(
    (select public_id from public_id_test_ids where user_id='91000000-0000-4000-8000-000000000002'),
    'undefined'
  )$fn$,
  'P0001',
  'This profile is not available for Connect',
  'a block prevents Connect even when the exact private ID is known'
);
select extensions.is(
  (select count(*)::int from public.lookup_profile_by_public_id(
    (select public_id from public_id_test_ids where user_id='91000000-0000-4000-8000-000000000002')
  )),
  0,
  'blocking a profile immediately prevents public ID lookup'
);

-- A user who has withdrawn their own profile consent cannot use a private ID
-- lookup to continue discovering other members.
select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000003',true);
update public.profile_consents
set withdrawn_at=clock_timestamp()
where user_id=auth.uid()
  and purpose='sensitive_profile'
  and withdrawn_at is null;
select extensions.is(
  (select count(*)::int from public.lookup_profile_by_public_id(
    (select public_id from public_id_test_ids where user_id='91000000-0000-4000-8000-000000000002')
  )),
  0,
  'private ID lookup is denied after the caller withdraws profile consent'
);

reset role;
select * from extensions.finish();
rollback;
