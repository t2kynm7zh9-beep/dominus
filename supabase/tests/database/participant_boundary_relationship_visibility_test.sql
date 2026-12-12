begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(17);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('86300000-0000-4000-8000-000000000001','authenticated','authenticated','boundary-share-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('86300000-0000-4000-8000-000000000002','authenticated','authenticated','boundary-share-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('86300000-0000-4000-8000-000000000003','authenticated','authenticated','boundary-share-outsider@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('86300000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('86300000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('86300000-0000-4000-8000-000000000003','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('86300000-0000-4000-8000-000000000001','sensitive_profile','boundary-share-v1'),
 ('86300000-0000-4000-8000-000000000002','sensitive_profile','boundary-share-v1'),
 ('86300000-0000-4000-8000-000000000003','sensitive_profile','boundary-share-v1');

insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('86300000-0000-4000-8000-000000000001','boundary_share_a','A','dominant',true),
 ('86300000-0000-4000-8000-000000000002','boundary_share_b','B','slave',true),
 ('86300000-0000-4000-8000-000000000003','boundary_share_outsider','Outsider','dominant',true);

insert into public.likes(sender_id,recipient_id)
values
 ('86300000-0000-4000-8000-000000000001','86300000-0000-4000-8000-000000000002'),
 ('86300000-0000-4000-8000-000000000002','86300000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','86300000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('86400000-0000-4000-8000-000000000001',
 '86300000-0000-4000-8000-000000000001','86300000-0000-4000-8000-000000000002',
 'pending','dominant','slave');

select set_config('request.jwt.claim.sub','86300000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='86400000-0000-4000-8000-000000000001';

insert into public.participant_boundary_consents(user_id,consent_text_version)
values ('86300000-0000-4000-8000-000000000002','dominus-boundaries-2026-12-v1');

select extensions.is(
 public.save_my_boundary_profile(
  '[{"attribute_key":"physical_contact","value":"none"}]'::jsonb,false
 ),1,'participant B can save a private draft'
);

select extensions.is(
 (select shared_with_partner from public.participant_boundary_profiles
  where user_id='86300000-0000-4000-8000-000000000002'),
 false,'saving a draft does not share the list'
);

select set_config('request.jwt.claim.sub','86300000-0000-4000-8000-000000000001',true);
select extensions.is(
 (public.get_my_relationship_boundary_list('86400000-0000-4000-8000-000000000001')->>'active')::boolean,
 false,'the partner cannot see a draft boundary list'
);

select set_config('request.jwt.claim.sub','86300000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.save_my_boundary_profile(
  '[{"attribute_key":"physical_contact","value":"none"}]'::jsonb,true
 ),2,'participant B can activate the list for relationship sharing'
);

select extensions.is(
 (select shared_with_partner from public.participant_boundary_profiles
  where user_id='86300000-0000-4000-8000-000000000002'),
 true,'the explicit activation action records the sharing choice'
);

select set_config('request.jwt.claim.sub','86300000-0000-4000-8000-000000000002',true);
select extensions.is(
 (public.get_my_relationship_boundary_list('86400000-0000-4000-8000-000000000001')->>'active')::boolean,
 false,'each participant sees only the other participant shared list, not their own'
);

select set_config('request.jwt.claim.sub','86300000-0000-4000-8000-000000000001',true);
select extensions.is(
 (public.get_my_relationship_boundary_list('86400000-0000-4000-8000-000000000001')->>'active')::boolean,
 true,'the active partner can see the activated list'
);
select extensions.is(
 jsonb_array_length(public.get_my_relationship_boundary_list('86400000-0000-4000-8000-000000000001')->'items'),
 1,'the partner receives the selected list entries'
);
select extensions.is(
 (public.get_my_relationship_boundary_list('86400000-0000-4000-8000-000000000001')->'items'->0->>'value'),
 'none','the returned entry contains the participant selected value'
);
select set_config('request.jwt.claim.sub','86300000-0000-4000-8000-000000000003',true);
select extensions.throws_ok(
 $q$select public.get_my_relationship_boundary_list('86400000-0000-4000-8000-000000000001')$q$,
 'P0001','Active relationship participant access required',
 'an unrelated authenticated user cannot read a relationship boundary list'
);

select set_config('request.jwt.claim.sub','86300000-0000-4000-8000-000000000002',true);
update public.participant_boundary_consents
set withdrawn_at=clock_timestamp()
where user_id='86300000-0000-4000-8000-000000000002'
  and withdrawn_at is null;

select set_config('request.jwt.claim.sub','86300000-0000-4000-8000-000000000001',true);
select extensions.is(
 (public.get_my_relationship_boundary_list('86400000-0000-4000-8000-000000000001')->>'active')::boolean,
 false,'withdrawing consent immediately removes partner visibility'
);


-- Withdrawal deletes the owner's selections and permanently disables sharing.
reset role;
select extensions.is(
 (select status from public.participant_boundary_profiles
  where user_id='86300000-0000-4000-8000-000000000002'),
 'withdrawn','withdrawal leaves an explicit withdrawn profile state'
);
select extensions.is(
 (select count(*)::int from public.participant_boundary_items
  where profile_user_id='86300000-0000-4000-8000-000000000002'),
 0,'withdrawal deletes saved boundary selections owned by the participant'
);

-- The other participant can independently activate and share their own list.
set local role authenticated;
select set_config('request.jwt.claim.sub','86300000-0000-4000-8000-000000000001',true);
insert into public.participant_boundary_consents(user_id,consent_text_version)
values ('86300000-0000-4000-8000-000000000001','dominus-boundaries-2026-12-v1');
select extensions.is(
 public.save_my_boundary_profile(
  '[{"attribute_key":"physical_contact","value":"non_intimate"}]'::jsonb,true
 ),1,'participant A can independently activate their own list'
);
select set_config('request.jwt.claim.sub','86300000-0000-4000-8000-000000000002',true);
select extensions.is(
 (public.get_my_relationship_boundary_list('86400000-0000-4000-8000-000000000001')->>'active')::boolean,
 true,'participant B can see participant A activated list in the same relationship'
);

-- Blocking revokes shared relationship content access, even if the relation
-- row itself remains active.
reset role;
insert into public.blocks(blocker_id,blocked_id)
values ('86300000-0000-4000-8000-000000000002',
        '86300000-0000-4000-8000-000000000001');
set local role authenticated;
select set_config('request.jwt.claim.sub','86300000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $q$select public.get_my_relationship_boundary_list('86400000-0000-4000-8000-000000000001')$q$,
 'P0001','Active relationship participant access required',
 'a block immediately revokes access to the partner boundary list'
);

-- The relationship RPC is not executable by anonymous/public visitors.
set local role anon;
select extensions.throws_ok(
 $q$select public.get_my_relationship_boundary_list('86400000-0000-4000-8000-000000000001')$q$,
 '42501','permission denied for function get_my_relationship_boundary_list',
 'anonymous users cannot access relationship boundary lists'
);
reset role;

select * from extensions.finish();
reset role;
rollback;
