begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(4);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('63000000-0000-4000-8000-000000000001','authenticated','authenticated','display-undecided-a@example.test','',now(),'{ "provider":"email","providers":["email"] }','{}',now(),now()),
 ('63000000-0000-4000-8000-000000000002','authenticated','authenticated','display-undecided-b@example.test','',now(),'{ "provider":"email","providers":["email"] }','{}',now(),now()),
 ('63000000-0000-4000-8000-000000000003','authenticated','authenticated','display-fixed-a@example.test','',now(),'{ "provider":"email","providers":["email"] }','{}',now(),now()),
 ('63000000-0000-4000-8000-000000000004','authenticated','authenticated','display-fixed-b@example.test','',now(),'{ "provider":"email","providers":["email"] }','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
select id,'test-fixture','verified',now() from auth.users
where id in (
 '63000000-0000-4000-8000-000000000001',
 '63000000-0000-4000-8000-000000000002',
 '63000000-0000-4000-8000-000000000003',
 '63000000-0000-4000-8000-000000000004'
);
insert into public.profile_consents(user_id,purpose,consent_text_version)
select id,'sensitive_profile','display-name-test-v1' from auth.users
where id in (
 '63000000-0000-4000-8000-000000000001',
 '63000000-0000-4000-8000-000000000002',
 '63000000-0000-4000-8000-000000000003',
 '63000000-0000-4000-8000-000000000004'
);
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('63000000-0000-4000-8000-000000000001','display_undecided_a','Ubestemt A','other',true),
 ('63000000-0000-4000-8000-000000000002','display_undecided_b','Ubestemt B','other',true),
 ('63000000-0000-4000-8000-000000000003','display_fixed_a','Fixed Top','dominant',true),
 ('63000000-0000-4000-8000-000000000004','display_fixed_b','Fixed Sub','slave',true);
insert into public.likes(sender_id,recipient_id)
select a.id,b.id from auth.users a cross join auth.users b
where (a.id,b.id) in (
 ('63000000-0000-4000-8000-000000000001','63000000-0000-4000-8000-000000000002'),
 ('63000000-0000-4000-8000-000000000002','63000000-0000-4000-8000-000000000001'),
 ('63000000-0000-4000-8000-000000000003','63000000-0000-4000-8000-000000000004'),
 ('63000000-0000-4000-8000-000000000004','63000000-0000-4000-8000-000000000003')
);

set local role authenticated;
select set_config('request.jwt.claim.sub','63000000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('64000000-0000-4000-8000-000000000001',
 '63000000-0000-4000-8000-000000000001','63000000-0000-4000-8000-000000000002',
 'pending','undefined','undefined');

select set_config('request.jwt.claim.sub','63000000-0000-4000-8000-000000000003',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('64000000-0000-4000-8000-000000000002',
 '63000000-0000-4000-8000-000000000003','63000000-0000-4000-8000-000000000004',
 'pending','dominant','slave');

select set_config('request.jwt.claim.sub','63000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='64000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','63000000-0000-4000-8000-000000000004',true);
update public.relationships set status='active'
where id='64000000-0000-4000-8000-000000000002';

select set_config('request.jwt.claim.sub','63000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.update_relationship_display_names('64000000-0000-4000-8000-000000000001','Topnavn','Subnavn')->>'dominant_display_name',
 'Topnavn',
 'the first undecided participant can set the shared Top display name'
);
select extensions.is(
 (select submissive_display_name from public.relationships where id='64000000-0000-4000-8000-000000000001'),
 'Subnavn',
 'the shared Sub/Slave display name is saved alongside it'
);

select set_config('request.jwt.claim.sub','63000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.update_relationship_display_names('64000000-0000-4000-8000-000000000001','Topnavn 2','Subnavn 2')->>'dominant_display_name',
 'Topnavn 2',
 'the second undecided participant has the same display-name permission'
);

select set_config('request.jwt.claim.sub','63000000-0000-4000-8000-000000000004',true);
select extensions.throws_ok(
 $$select public.update_relationship_display_names('64000000-0000-4000-8000-000000000002','Top','Sub')$$,
 'P0001',
 'Only the assigned Top or a participant in an undecided relationship may change its display names',
 'a fixed Sub/Slave cannot change the Top-controlled display names'
);

reset role;
select * from extensions.finish();
rollback;
