begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(15);

insert into auth.users (
 id,aud,role,email,encrypted_password,email_confirmed_at,
 raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('75000000-0000-4000-8000-000000000001','authenticated','authenticated','relation-photo-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('75000000-0000-4000-8000-000000000002','authenticated','authenticated','relation-photo-sub@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('75000000-0000-4000-8000-000000000003','authenticated','authenticated','relation-photo-outsider@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at) values
 ('75000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('75000000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('75000000-0000-4000-8000-000000000003','test-fixture','verified',now());

alter table public.relationships disable trigger relationships_guard_state;
insert into public.relationships(id,initiator_id,invitee_id,status,accepted_at,initiator_relation_role,invitee_relation_role)
values ('76000000-0000-4000-8000-000000000001',
 '75000000-0000-4000-8000-000000000001',
 '75000000-0000-4000-8000-000000000002','active',now(),'dominant','slave');
alter table public.relationships enable trigger relationships_guard_state;

insert into public.private_gallery_items(id,owner_id,object_path,caption,content_type,byte_size)
values ('77000000-0000-4000-8000-000000000001',
 '75000000-0000-4000-8000-000000000002',
 '75000000-0000-4000-8000-000000000002/77000000-0000-4000-8000-000000000001.jpg',
 'Relationsfoto','image/jpeg',1024);
insert into storage.objects(bucket_id,name)
values ('private-galleries','75000000-0000-4000-8000-000000000002/77000000-0000-4000-8000-000000000001.jpg');

set local role authenticated;
select set_config('request.jwt.claim.sub','75000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.set_relationship_private_profile_photo(
  '76000000-0000-4000-8000-000000000001',
  '77000000-0000-4000-8000-000000000001'
 ),true,'the governing participant can select the partner private-gallery image');

select extensions.is(
 public.get_my_relationship_private_profile_photo('76000000-0000-4000-8000-000000000001')->>'object_path',
 '75000000-0000-4000-8000-000000000002/77000000-0000-4000-8000-000000000001.jpg',
 'the governing participant can read the selected relationship photo');

select extensions.ok(
 public.can_read_private_gallery_object('75000000-0000-4000-8000-000000000002/77000000-0000-4000-8000-000000000001.jpg'),
 'the governing participant can load the selected image through private Storage');

select set_config('request.jwt.claim.sub','75000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.get_my_relationship_private_profile_photo('76000000-0000-4000-8000-000000000001')->>'object_path',
 '75000000-0000-4000-8000-000000000002/77000000-0000-4000-8000-000000000001.jpg',
 'the profile owner can read the relationship photo');

select extensions.ok(
 public.can_read_private_gallery_object('75000000-0000-4000-8000-000000000002/77000000-0000-4000-8000-000000000001.jpg'),
 'the profile owner can still load their own image');

select extensions.is(
 public.set_relationship_gallery_access('76000000-0000-4000-8000-000000000001',false),
 true,'the gallery owner can close general gallery access after choosing a relationship photo');

select set_config('request.jwt.claim.sub','75000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.get_my_relationship_private_profile_photo('76000000-0000-4000-8000-000000000001')->>'object_path',
 '75000000-0000-4000-8000-000000000002/77000000-0000-4000-8000-000000000001.jpg',
 'the explicitly selected relationship photo remains visible after general gallery access is closed');

select extensions.ok(
 public.can_read_private_gallery_object('75000000-0000-4000-8000-000000000002/77000000-0000-4000-8000-000000000001.jpg'),
 'both relationship participants retain access to the selected photo only');

select set_config('request.jwt.claim.sub','75000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $$select public.set_relationship_private_profile_photo(
   '76000000-0000-4000-8000-000000000001',
   '77000000-0000-4000-8000-000000000001')$$,
 'P0001',null,'the subordinate cannot change the relationship profile photo');

select set_config('request.jwt.claim.sub','75000000-0000-4000-8000-000000000003',true);
select extensions.throws_ok(
 $$select public.get_my_relationship_private_profile_photo('76000000-0000-4000-8000-000000000001')$$,
 'P0001',null,'an unrelated account cannot read the relationship profile photo');

select extensions.ok(
 not public.can_read_private_gallery_object('75000000-0000-4000-8000-000000000002/77000000-0000-4000-8000-000000000001.jpg'),
 'an unrelated account cannot load the selected private image');

select set_config('request.jwt.claim.sub','75000000-0000-4000-8000-000000000001',true);
-- Re-open gallery access only to prepare the later role-change fixture.
select set_config('request.jwt.claim.sub','75000000-0000-4000-8000-000000000002',true);
select public.set_relationship_gallery_access('76000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claim.sub','75000000-0000-4000-8000-000000000001',true);

select extensions.is(
 public.set_relationship_private_profile_photo('76000000-0000-4000-8000-000000000001',null),
 true,'the governing participant can reset the relationship profile photo');

select extensions.is(
 public.get_my_relationship_private_profile_photo('76000000-0000-4000-8000-000000000001')->>'selected',
 'false','reset removes the relationship-only profile photo');

select extensions.is(
 public.set_relationship_private_profile_photo(
  '76000000-0000-4000-8000-000000000001',
  '77000000-0000-4000-8000-000000000001'
 ),true,'the governing participant can select a photo again before a role change');

reset role;
alter table public.relationships disable trigger relationships_guard_state;
update public.relationships
 set initiator_relation_role='slave',invitee_relation_role='dominant'
 where id='76000000-0000-4000-8000-000000000001';
alter table public.relationships enable trigger relationships_guard_state;

select extensions.is(
 (select count(*)::int from public.relationship_private_profile_photos
  where relationship_id='76000000-0000-4000-8000-000000000001'),
 0,'a role swap clears the old relationship profile photo');

select * from extensions.finish();
rollback;
