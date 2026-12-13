begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(35);

insert into auth.users (
 id,aud,role,email,encrypted_password,email_confirmed_at,
 raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('70000000-0000-4000-8000-000000000001','authenticated','authenticated','gallery-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('70000000-0000-4000-8000-000000000002','authenticated','authenticated','gallery-sub@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('70000000-0000-4000-8000-000000000003','authenticated','authenticated','gallery-outsider@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at) values
 ('70000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('70000000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('70000000-0000-4000-8000-000000000003','test-fixture','verified',now());

alter table public.relationships disable trigger relationships_guard_state;
insert into public.relationships(id,initiator_id,invitee_id,status,accepted_at,initiator_relation_role,invitee_relation_role)
values ('73000000-0000-4000-8000-000000000001',
 '70000000-0000-4000-8000-000000000001',
 '70000000-0000-4000-8000-000000000002','active',now(),'dominant','sub');
alter table public.relationships enable trigger relationships_guard_state;

insert into public.private_gallery_items(id,owner_id,object_path,caption,content_type,byte_size)
values ('74000000-0000-4000-8000-000000000001',
 '70000000-0000-4000-8000-000000000002',
 '70000000-0000-4000-8000-000000000002/74000000-0000-4000-8000-000000000001.jpg',
 'Private test image','image/jpeg',1024);
insert into storage.objects(bucket_id,name)
values ('private-galleries','70000000-0000-4000-8000-000000000002/74000000-0000-4000-8000-000000000001.jpg');

-- Simulate a stale legacy permission row that attempts to deny the governing
-- participant access to the Sub/Slave gallery. The current asymmetric rule
-- must override this row: Top always retains access to the Sub/Slave gallery.
insert into public.relationship_gallery_permissions(
 relationship_id,owner_id,viewer_id,enabled,updated_at
) values (
 '73000000-0000-4000-8000-000000000001',
 '70000000-0000-4000-8000-000000000002',
 '70000000-0000-4000-8000-000000000001',
 false,now()
);

set local role authenticated;
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000001',true);
select extensions.ok(public.can_upload_private_gallery(),
 'a signed-in adult can pass the private gallery upload age gate');
select extensions.ok(public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000002','73000000-0000-4000-8000-000000000001'),
 'the assigned dominant can view the submissive member gallery by default');
select extensions.ok(public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000002','73000000-0000-4000-8000-000000000001'),
 'a stale disabled permission row cannot revoke Top access to the Sub/Slave gallery');
select extensions.is(
 (select count(*)::int from storage.objects where bucket_id='private-galleries'),1,
 'the dominant can download the submissive gallery object through authenticated Storage');

select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000002',true);
select extensions.ok(not public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000001','73000000-0000-4000-8000-000000000001'),
 'the submissive cannot view the dominant gallery unless explicitly granted access');
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000001',true);
select extensions.is(public.set_relationship_gallery_access(
 '73000000-0000-4000-8000-000000000001',true),true,
 'the dominant can explicitly grant access to their own gallery');
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000002',true);
select extensions.ok(public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000001','73000000-0000-4000-8000-000000000001'),
 'the submissive can view the dominant gallery after explicit permission');

-- A Top-only gallery lock affects the Sub's access to Top's gallery, never
-- the Top's access to the Sub/Slave gallery.
reset role;
insert into public.relationship_point_actions(
 id,relationship_id,created_by,subject_id,action_type,action_code,reason,action_config,created_at,expires_at
) values (
 '75000000-0000-4000-8000-000000000001',
 '73000000-0000-4000-8000-000000000001',
 '70000000-0000-4000-8000-000000000001',
 '70000000-0000-4000-8000-000000000002',
 'punishment','lock_gallery','Temporary gallery lock test','{}'::jsonb,now(),now()+interval '1 hour'
);
set local role authenticated;
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000002',true);
select extensions.ok(not public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000001','73000000-0000-4000-8000-000000000001'),
 'an active Top gallery lock restricts the Sub/Slave view of Top gallery');
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000001',true);
select extensions.ok(public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000002','73000000-0000-4000-8000-000000000001'),
 'a Top gallery lock never blocks Top access to the Sub/Slave gallery');
reset role;
delete from public.relationship_point_actions
where id='75000000-0000-4000-8000-000000000001';

set local role authenticated;
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $$select public.set_relationship_gallery_access(
   '73000000-0000-4000-8000-000000000001',false)$$,
 'P0001',
 'Only the governing or undecided participant can manage their own gallery access',
 'the Sub/Slave cannot change gallery-sharing permission for their own gallery');
select extensions.throws_ok(
 $sql$select public.set_relationship_gallery_access(
   '73000000-0000-4000-8000-000000000001',true)$sql$,
 'P0001',
 'Only the governing or undecided participant can manage their own gallery access',
 'the Sub/Slave cannot enable partner access to their own gallery');
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000001',true);
select extensions.ok(public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000002','73000000-0000-4000-8000-000000000001'),
 'the governing participant always retains access to the Sub/Slave gallery');
select extensions.is(
 (select count(*)::int from storage.objects where bucket_id='private-galleries'),1,
 'the governing participant retains authenticated Storage download access');

select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000003',true);
select extensions.ok(not public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000002','73000000-0000-4000-8000-000000000001'),
 'a non-participant cannot view a private gallery');

reset role;
alter table public.relationships disable trigger relationships_guard_state;
update public.relationships
 set initiator_relation_role='sub',invitee_relation_role='dominant'
 where id='73000000-0000-4000-8000-000000000001';
alter table public.relationships enable trigger relationships_guard_state;
set local role authenticated;
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000002',true);
select extensions.ok(public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000001','73000000-0000-4000-8000-000000000001'),
 'after a role swap, the new dominant receives default access to the new submissive gallery');
reset role;

-- Both participants marked Ubestemt have the same authority to manage
-- their own gallery access until roles are assigned.
alter table public.relationships disable trigger relationships_guard_state;
update public.relationships
 set initiator_relation_role='undefined',invitee_relation_role='undefined'
 where id='73000000-0000-4000-8000-000000000001';
alter table public.relationships enable trigger relationships_guard_state;
set local role authenticated;
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000001',true);
select extensions.is(public.set_relationship_gallery_access(
 '73000000-0000-4000-8000-000000000001',true),true,
 'an Ubestemt participant can manage access to their own gallery');
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000002',true);
select extensions.ok(public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000001','73000000-0000-4000-8000-000000000001'),
 'the other Ubestemt participant can view the gallery when explicitly granted');
select extensions.is(public.set_relationship_gallery_access(
 '73000000-0000-4000-8000-000000000001',true),true,
 'the second Ubestemt participant can independently manage access to their own gallery');
reset role;

-- Return to the original dominant/Sub pairing; the role-change trigger must
-- clear the temporary Ubestemt permission decision.
alter table public.relationships disable trigger relationships_guard_state;
update public.relationships
 set initiator_relation_role='dominant',invitee_relation_role='sub'
 where id='73000000-0000-4000-8000-000000000001';
alter table public.relationships enable trigger relationships_guard_state;

set local role authenticated;
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000002',true);
select extensions.ok(not public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000001','73000000-0000-4000-8000-000000000001'),
 'unblocking alone does not restore access to the former partner gallery');
reset role;
-- A block immediately revokes shared gallery access and the revocation
-- survives deletion of the block row.
insert into public.blocks(blocker_id,blocked_id)
values ('70000000-0000-4000-8000-000000000001','70000000-0000-4000-8000-000000000002');
set local role authenticated;
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000002',true);
select extensions.ok(not public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000001','73000000-0000-4000-8000-000000000001'),
 'a block between relationship participants immediately revokes gallery access');
reset role;
delete from public.blocks
where blocker_id='70000000-0000-4000-8000-000000000001'
  and blocked_id='70000000-0000-4000-8000-000000000002';
set local role authenticated;
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000002',true);
select extensions.ok(not public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000001','73000000-0000-4000-8000-000000000001'),
 'unblocking does not restore automatic access to the former partner gallery');
select extensions.throws_ok(
 $q$select public.set_relationship_gallery_access(
   '73000000-0000-4000-8000-000000000001',true)$q$,
 'P0001','Relationship access is unavailable',
 'unblocking does not allow the former partner to re-enable gallery sharing');
reset role;

delete from public.age_assurance where user_id='70000000-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000001',true);
select extensions.ok(not public.can_upload_private_gallery(),
 'the upload age gate rejects an account after its 18+ assurance is withdrawn');
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000002',true);
select extensions.ok(not public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000001','73000000-0000-4000-8000-000000000001'),
 'withdrawn or missing 18+ assurance immediately revokes gallery access');
reset role;

alter table public.relationships disable trigger relationships_guard_state;
update public.relationships set status='ended',ended_at=now()
 where id='73000000-0000-4000-8000-000000000001';
alter table public.relationships enable trigger relationships_guard_state;
set local role authenticated;
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000002',true);
select extensions.ok(not public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000001','73000000-0000-4000-8000-000000000001'),
 'ending the relationship revokes the partner gallery access immediately');
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000001',true);
select extensions.ok(public.can_view_private_gallery(
 '70000000-0000-4000-8000-000000000001','73000000-0000-4000-8000-000000000001'),
 'the gallery owner retains access to their own images after relationship end');
reset role;
select extensions.ok(has_table_privilege('authenticated','public.private_gallery_items','SELECT'),
 'authenticated members can read gallery metadata subject to RLS');
select extensions.ok(has_table_privilege('authenticated','public.private_gallery_items','INSERT'),
 'authenticated members can upload their own gallery metadata subject to RLS');
select extensions.ok(has_table_privilege('authenticated','public.private_gallery_items','UPDATE'),
 'authenticated members can update their own gallery metadata subject to RLS');
select extensions.ok(has_table_privilege('authenticated','public.private_gallery_items','DELETE'),
 'authenticated members can delete their own gallery metadata subject to RLS');
select extensions.ok(has_table_privilege('authenticated','public.relationship_gallery_permissions','SELECT'),
 'authenticated members can read only their own gallery permission rows subject to RLS');
select extensions.ok(not has_table_privilege('authenticated','public.relationship_gallery_permissions','INSERT'),
 'authenticated members cannot directly create gallery permission rows');
select extensions.ok(not has_table_privilege('authenticated','public.relationship_gallery_permissions','UPDATE'),
 'authenticated members cannot directly update gallery permission rows');
select extensions.ok(not has_table_privilege('authenticated','public.relationship_gallery_permissions','DELETE'),
 'authenticated members cannot directly delete gallery permission rows');

-- Gallery owners retain an independent right to delete their own image.
set local role authenticated;
select set_config('request.jwt.claim.sub','70000000-0000-4000-8000-000000000002',true);
with removed as (
  delete from public.private_gallery_items
  where id='74000000-0000-4000-8000-000000000001'
    and owner_id='70000000-0000-4000-8000-000000000002'
  returning id
)
select extensions.is((select count(*)::int from removed),1,
 'an authenticated gallery owner can delete their own image metadata');
reset role;

select * from extensions.finish();
rollback;
