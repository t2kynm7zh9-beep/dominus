begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(12);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('86200000-0000-4000-8000-000000000001','authenticated','authenticated','boundary-filter-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('86200000-0000-4000-8000-000000000002','authenticated','authenticated','boundary-filter-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('86200000-0000-4000-8000-000000000001','self_declaration','verified',now()),
 ('86200000-0000-4000-8000-000000000002','self_declaration','verified',now());

insert into public.participant_boundary_consents(user_id,consent_text_version)
values
 ('86200000-0000-4000-8000-000000000001','dominus-boundaries-2026-12-v1'),
 ('86200000-0000-4000-8000-000000000002','dominus-boundaries-2026-12-v1');

-- Active profiles are required for BOTH participants; an empty active profile
-- means the participant explicitly confirmed that no catalog limits apply.
set local role authenticated;
select set_config('request.jwt.claim.sub','86200000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.save_my_boundary_profile('[]'::jsonb,true),1,
 'participant A can activate an explicitly empty current-catalog profile'
);
select set_config('request.jwt.claim.sub','86200000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.save_my_boundary_profile('[]'::jsonb,true),1,
 'participant B can activate an explicitly empty current-catalog profile'
);

reset role;
select extensions.ok(
 public.is_roulette_activity_allowed(
   (select id from public.roulette_activity_pool where active order by created_at limit 1),
   '86200000-0000-4000-8000-000000000001',
   '86200000-0000-4000-8000-000000000002'
 ),
 'a reviewed baseline activity is eligible when both current profiles are active and empty'
);

insert into public.roulette_activity_pool
 (category,title,description,duration_minutes,intensity,mode,completion_criteria,boundary_reviewed_at)
values
 ('challenge','Boundary filter fixture','A reviewed fixture used only by automated boundary tests.',10,'low','remote',
  'The fixture is used only to verify server-side boundary filtering.',clock_timestamp())
returning id \gset

insert into public.roulette_activity_boundary_requirements
 (activity_id,catalog_version,attribute_key,required_value)
select :'id',1,c.attribute_key,
       case when c.attribute_key='physical_contact' then 'intimate'
            when c.attribute_key='public_setting' then 'private'
            else 'none' end
from public.boundary_attribute_catalog c
where c.catalog_version=1 and c.is_active;

select extensions.ok(
 public.is_roulette_activity_allowed(
   :'id','86200000-0000-4000-8000-000000000001','86200000-0000-4000-8000-000000000002'
 ),
 'an empty active profile permits activities within the reviewed catalog'
);

set local role authenticated;
select set_config('request.jwt.claim.sub','86200000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.save_my_boundary_profile(
  '[{"attribute_key":"physical_contact","value":"none","severity":"hard"}]'::jsonb,true
 ),2,'participant A can set a hard no-contact limit'
);
reset role;

select extensions.ok(
 not public.is_roulette_activity_allowed(
   :'id','86200000-0000-4000-8000-000000000001','86200000-0000-4000-8000-000000000002'
 ),
 'one participant hard boundary is sufficient to block the activity'
);

set local role authenticated;
select set_config('request.jwt.claim.sub','86200000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.save_my_boundary_profile(
  '[{"attribute_key":"physical_contact","value":"none","severity":"soft"}]'::jsonb,true
 ),3,'participant A can record the same limit as soft'
);
reset role;

select extensions.ok(
 not public.is_roulette_activity_allowed(
   :'id','86200000-0000-4000-8000-000000000001','86200000-0000-4000-8000-000000000002'
 ),
 'a soft boundary remains blocked from automatic eligibility until each participant independently approves'
);

select extensions.ok(
 public.is_roulette_activity_hard_allowed(
   :'id','86200000-0000-4000-8000-000000000001','86200000-0000-4000-8000-000000000002'
 ),
 'a soft conflict may be revealed for independent review, while hard conflicts remain blocked'
);

select extensions.ok(
 not public.is_roulette_activity_allowed(
   gen_random_uuid(),'86200000-0000-4000-8000-000000000001','86200000-0000-4000-8000-000000000002'
 ),
 'unknown activities fail closed'
);

select extensions.ok(
 not public.is_roulette_activity_allowed(
   :'id','86200000-0000-4000-8000-000000000001','86200000-0000-4000-8000-000000000099'
 ),
 'missing participant profiles fail closed'
);

select extensions.ok(
 not exists (
   select 1 from public.roulette_activity_pool p
   where p.active and p.boundary_reviewed_at is null
 ),
 'all active catalog activities have an explicit reviewed classification'
);

select * from extensions.finish();
rollback;
