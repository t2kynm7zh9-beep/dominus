begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(12);

insert into auth.users (
 id,aud,role,email,encrypted_password,email_confirmed_at,
 raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('78000000-0000-4000-8000-000000000001','authenticated','authenticated','photo-revoke-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('78000000-0000-4000-8000-000000000002','authenticated','authenticated','photo-revoke-sub@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at) values
 ('78000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('78000000-0000-4000-8000-000000000002','test-fixture','verified',now());

alter table public.relationships disable trigger relationships_guard_state;
insert into public.relationships(id,initiator_id,invitee_id,status,accepted_at,initiator_relation_role,invitee_relation_role)
values ('79000000-0000-4000-8000-000000000001',
 '78000000-0000-4000-8000-000000000001',
 '78000000-0000-4000-8000-000000000002','active',now(),'dominant','slave');
alter table public.relationships enable trigger relationships_guard_state;

insert into public.private_gallery_items(id,owner_id,object_path,caption,content_type,byte_size)
values ('7a000000-0000-4000-8000-000000000001',
 '78000000-0000-4000-8000-000000000002',
 '78000000-0000-4000-8000-000000000002/7a000000-0000-4000-8000-000000000001.jpg',
 'Relationship image','image/jpeg',1024);
insert into storage.objects(bucket_id,name)
values ('private-galleries','78000000-0000-4000-8000-000000000002/7a000000-0000-4000-8000-000000000001.jpg');

set local role authenticated;
select set_config('request.jwt.claim.sub','78000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.set_relationship_private_profile_photo(
  '79000000-0000-4000-8000-000000000001',
  '7a000000-0000-4000-8000-000000000001'
 ),true,'the governing participant can select the relationship-only image');
select extensions.ok(
 public.can_read_relationship_private_profile_photo(
  '79000000-0000-4000-8000-000000000001',
  '78000000-0000-4000-8000-000000000002',
  '78000000-0000-4000-8000-000000000001'
 ),'the partner can access the selected image before revocation');
select extensions.ok(
 public.can_read_private_gallery_object('78000000-0000-4000-8000-000000000002/7a000000-0000-4000-8000-000000000001.jpg'),
 'the governing participant can load the selected image before revocation');

reset role;
insert into public.blocks(blocker_id,blocked_id)
values ('78000000-0000-4000-8000-000000000001','78000000-0000-4000-8000-000000000002');

set local role authenticated;
select set_config('request.jwt.claim.sub','78000000-0000-4000-8000-000000000001',true);
select extensions.ok(
 not public.can_read_relationship_private_profile_photo(
  '79000000-0000-4000-8000-000000000001',
  '78000000-0000-4000-8000-000000000002',
  '78000000-0000-4000-8000-000000000001'
 ),'a block revokes the relationship-photo authorization helper');
select extensions.throws_ok(
 $$select public.get_my_relationship_private_profile_photo('79000000-0000-4000-8000-000000000001')$$,
 'P0001','Active relationship participant access required',
 'a block prevents the partner from reading the selected relationship photo');
select extensions.ok(
 not public.can_read_private_gallery_object('78000000-0000-4000-8000-000000000002/7a000000-0000-4000-8000-000000000001.jpg'),
 'a block prevents the partner from downloading the selected image');

reset role;
delete from public.blocks
where blocker_id='78000000-0000-4000-8000-000000000001'
  and blocked_id='78000000-0000-4000-8000-000000000002';

set local role authenticated;
select set_config('request.jwt.claim.sub','78000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $$select public.get_my_relationship_private_profile_photo('79000000-0000-4000-8000-000000000001')$$,
 'P0001','Active relationship participant access required',
 'unblocking alone does not restore access to the selected relationship photo');
select extensions.ok(
 not public.can_read_private_gallery_object('78000000-0000-4000-8000-000000000002/7a000000-0000-4000-8000-000000000001.jpg'),
 'unblocking alone does not restore private Storage access to the selected image');
select extensions.ok(
 exists (
  select 1 from pg_catalog.pg_policies
  where schemaname='storage'
    and tablename='objects'
    and policyname='Private gallery durable relationship restriction'
    and permissive='RESTRICTIVE'
    and cmd='SELECT'
 ),
 'private gallery downloads are protected by a restrictive Storage policy that cannot be bypassed by permissive policies');
select extensions.is(
 (select count(*)::integer from storage.objects
  where bucket_id='private-galleries'
    and name='78000000-0000-4000-8000-000000000002/7a000000-0000-4000-8000-000000000001.jpg'),
 0,
 'the authenticated Storage row policy also denies the old partner after unblock');
select extensions.throws_ok(
 $$select public.set_relationship_private_profile_photo(
  '79000000-0000-4000-8000-000000000001',
  '7a000000-0000-4000-8000-000000000001')$$,
 'P0001','Active relationship participant access required',
 'unblocking alone does not allow the old partner to select a relationship photo again');

select set_config('request.jwt.claim.sub','78000000-0000-4000-8000-000000000002',true);
select extensions.ok(
 public.can_read_private_gallery_object('78000000-0000-4000-8000-000000000002/7a000000-0000-4000-8000-000000000001.jpg'),
 'the image owner retains access to their own gallery object after revocation');

select * from extensions.finish();
rollback;
