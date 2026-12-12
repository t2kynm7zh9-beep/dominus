begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(24);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('86100000-0000-4000-8000-000000000001','authenticated','authenticated','boundary-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('86100000-0000-4000-8000-000000000002','authenticated','authenticated','boundary-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('86100000-0000-4000-8000-000000000001','self_declaration','verified',now()),
 ('86100000-0000-4000-8000-000000000002','self_declaration','verified',now());

-- Catalog fixtures are inserted as the migration/test owner. Authenticated users
-- have read-only access and cannot define or broaden the vocabulary.
insert into public.boundary_attribute_catalog(catalog_version,attribute_key,allowed_values,is_active)
values
 (2,'physical_contact',array['none','non_intimate','intimate'],true),
 (2,'public_setting',array['private','public'],true);

set local role authenticated;
select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $$select public.save_my_boundary_profile('[]'::jsonb,true)$$,
 'P0001','Active verified-adult boundary consent required',
 'a boundary profile cannot be created without explicit consent'
);
insert into public.participant_boundary_consents(user_id,consent_text_version)
values ('86100000-0000-4000-8000-000000000001','dominus-boundaries-2026-12-v1');

select extensions.is(
 public.save_my_boundary_profile(
  '[{"attribute_key":"physical_contact","value":"intimate"},{"attribute_key":"public_setting","value":"public"}]'::jsonb,
  true
 ),1,'participant A creates and activates version one'
);
select extensions.is(
 (select status from public.participant_boundary_profiles where user_id='86100000-0000-4000-8000-000000000001'),
 'active','participant A profile is active'
);
select extensions.is(
 (select count(*)::int from public.participant_boundary_items),
 2,'participant A can read their own two boundary items'
);
select extensions.is(
 (select count(*)::int from public.participant_boundary_profiles where user_id='86100000-0000-4000-8000-000000000002'),
 0,'participant A cannot read participant B profile'
);
select extensions.is(
 (select count(*)::int from public.participant_boundary_items where profile_user_id='86100000-0000-4000-8000-000000000002'),
 0,'participant A cannot read participant B boundary items'
);

select extensions.throws_ok(
 $$select public.save_my_boundary_profile('[{"attribute_key":"not_reviewed","value":"avoid"}]'::jsonb,true)$$,
 'P0001','Unknown or unsupported boundary attribute value',
 'unknown catalog keys fail closed'
);
select extensions.throws_ok(
 $$select public.save_my_boundary_profile('[{"attribute_key":"physical_contact","value":"unknown_level"}]'::jsonb,true)$$,
 'P0001','Unknown or unsupported boundary attribute value',
 'values outside the reviewed catalog fail closed'
);
select extensions.throws_ok(
 $$select public.save_my_boundary_profile(null,true)$$,
 'P0001','Boundary items must be a JSON array',
 'SQL null payloads cannot be mistaken for an empty boundary profile'
);
select extensions.throws_ok(
 $$select public.save_my_boundary_profile('[{"attribute_key":"physical_contact","value":"none","extra":"not-allowed"}]'::jsonb,true)$$,
 'P0001','Invalid boundary item',
 'unsupported boundary fields are rejected'
);
select extensions.throws_ok(
 $$select public.save_my_boundary_profile('[{"attribute_key":"physical_contact","value":"none"},{"attribute_key":"physical_contact","value":"non_intimate"}]'::jsonb,true)$$,
 'P0001','Duplicate boundary attribute',
 'duplicate attribute keys are rejected'
);
select extensions.throws_ok(
 $$select public.save_my_boundary_profile('{"attribute_key":"physical_contact"}'::jsonb,true)$$,
 'P0001','Boundary items must be a JSON array',
 'non-array payload is rejected'
);

select extensions.is(
 public.save_my_boundary_profile(
  '[{"attribute_key":"physical_contact","value":"non_intimate"}]'::jsonb,
  false
 ),2,'replacing a profile increments its version'
);
select extensions.is(
 (select status from public.participant_boundary_profiles where user_id='86100000-0000-4000-8000-000000000001'),
 'draft','saving without activation leaves profile in draft'
);
select extensions.is(
 (select count(*)::int from public.participant_boundary_items),
 1,'profile replacement removes stale items atomically'
);

select extensions.throws_ok(
 $$insert into public.participant_boundary_profiles(user_id) values ('86100000-0000-4000-8000-000000000002')$$,
 '42501',null,'authenticated users cannot write profile rows directly'
);
select extensions.throws_ok(
 $$insert into public.boundary_attribute_catalog(catalog_version,attribute_key,allowed_values) values (1,'client_added',array['avoid'])$$,
 '42501',null,'authenticated users cannot modify the server catalog'
);

select extensions.is(
 public.withdraw_my_boundary_profile(),true,
 'participant can withdraw their own profile'
);
select extensions.is(
 (select status from public.participant_boundary_profiles where user_id='86100000-0000-4000-8000-000000000001'),
 'withdrawn','withdrawal changes profile status'
);
select extensions.is(
 (select count(*)::int from public.participant_boundary_items),
 0,'withdrawal physically removes the caller boundary items'
);

select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000002',true);
insert into public.participant_boundary_consents(user_id,consent_text_version)
values ('86100000-0000-4000-8000-000000000002','dominus-boundaries-2026-12-v1');
select extensions.is(
 public.save_my_boundary_profile('[]'::jsonb,true),1,
 'participant B can independently activate an explicitly empty profile'
);

update public.participant_boundary_consents
set withdrawn_at=clock_timestamp()
where user_id='86100000-0000-4000-8000-000000000002' and withdrawn_at is null;
select extensions.is(
 (select status from public.participant_boundary_profiles where user_id='86100000-0000-4000-8000-000000000002'),
 'withdrawn','withdrawing consent also withdraws the boundary profile'
);
select extensions.is(
 (select count(*)::int from public.participant_boundary_items),
 0,'withdrawing consent deletes all boundary selections'
);

-- Active consent alone is insufficient if 18+ assurance is withdrawn.
reset role;
delete from public.age_assurance
where user_id='86100000-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.sub','86100000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $q$select public.save_my_boundary_profile('[]'::jsonb,true)$q$,
 'P0001','Active verified-adult boundary consent required',
 'the database rejects boundary profile saves when adult assurance is no longer active'
);
reset role;
select * from extensions.finish();
reset role;
rollback;
