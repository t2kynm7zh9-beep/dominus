begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(31);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('84100000-0000-4000-8000-000000000001','authenticated','authenticated','presence-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('84100000-0000-4000-8000-000000000002','authenticated','authenticated','presence-slave@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('84100000-0000-4000-8000-000000000003','authenticated','authenticated','presence-undecided-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('84100000-0000-4000-8000-000000000004','authenticated','authenticated','presence-undecided-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('84100000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('84100000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('84100000-0000-4000-8000-000000000003','test-fixture','verified',now()),
 ('84100000-0000-4000-8000-000000000004','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('84100000-0000-4000-8000-000000000001','sensitive_profile','presence-test-v1'),
 ('84100000-0000-4000-8000-000000000002','sensitive_profile','presence-test-v1'),
 ('84100000-0000-4000-8000-000000000003','sensitive_profile','presence-test-v1'),
 ('84100000-0000-4000-8000-000000000004','sensitive_profile','presence-test-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('84100000-0000-4000-8000-000000000001','presence_top','Presence Top','dominant',true),
 ('84100000-0000-4000-8000-000000000002','presence_slave','Presence Slave','slave',true),
 ('84100000-0000-4000-8000-000000000003','presence_undecided_a','Presence A','switch',true),
 ('84100000-0000-4000-8000-000000000004','presence_undecided_b','Presence B','switch',true);

set local role authenticated;
select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('85100000-0000-4000-8000-000000000001',
 '84100000-0000-4000-8000-000000000001','84100000-0000-4000-8000-000000000002',
 'pending','dominant','slave');

select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='85100000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.set_relationship_online_visibility('85100000-0000-4000-8000-000000000001',true),
 true,'the assigned Top can opt into online visibility for this relationship'
);
select extensions.is(
 public.set_my_online_presence(),true,'an opted-in Top can publish an expiring heartbeat'
);

select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from public.get_online_status(array['84100000-0000-4000-8000-000000000001'::uuid])),
 1,'the assigned Sub/Slave can see the opted-in Top while the relationship is active'
);
select extensions.throws_ok(
 $$select public.set_relationship_online_visibility('85100000-0000-4000-8000-000000000001',true)$$,
 'P0001','Only a Dominant or Undefined participant may control their own online visibility',
 'the assigned Sub/Slave cannot opt into publishing their own online status'
);
select extensions.is(
 public.set_my_online_presence(),false,'the assigned Sub/Slave cannot publish an online heartbeat'
);

select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000003',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('85100000-0000-4000-8000-000000000002',
 '84100000-0000-4000-8000-000000000003','84100000-0000-4000-8000-000000000004',
 'pending','undefined','undefined');

select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000004',true);
update public.relationships set status='active'
where id='85100000-0000-4000-8000-000000000002';

select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000003',true);
select extensions.is(
 public.set_relationship_online_visibility('85100000-0000-4000-8000-000000000002',true),
 true,'the first Ubestemt participant can opt into visibility'
);
select extensions.is(
 public.set_my_online_presence(),true,'the first Ubestemt participant can publish a heartbeat'
);

select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000004',true);
select extensions.is(
 (select count(*)::int from public.get_online_status(array['84100000-0000-4000-8000-000000000003'::uuid])),
 1,'one Ubestemt participant can see the other after the latter opts in'
);
select extensions.is(
 public.set_relationship_online_visibility('85100000-0000-4000-8000-000000000002',true),
 true,'the second Ubestemt participant has the same visibility controls'
);
select extensions.is(
 public.set_my_online_presence(),true,'the second Ubestemt participant can publish a heartbeat'
);

select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select count(*)::int from public.get_online_status(array['84100000-0000-4000-8000-000000000004'::uuid])),
 1,'both Ubestemt participants can see each other after opting in'
);
select extensions.is(
 public.clear_my_online_presence(),true,'a participant can immediately clear their online heartbeat'
);

select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000004',true);
select extensions.is(
 (select count(*)::int from public.get_online_status(array['84100000-0000-4000-8000-000000000003'::uuid])),
 0,'clearing the heartbeat immediately removes the online indicator'
);
select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000003',true);
select extensions.is(
 public.set_relationship_online_visibility('85100000-0000-4000-8000-000000000002',true),
 true,'the first Ubestemt participant can opt in again after clearing presence'
);
select extensions.is(
 public.set_my_online_presence(),true,'the first Ubestemt participant can publish a fresh heartbeat'
);

select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000004',true);
insert into public.blocks(blocker_id,blocked_id)
values('84100000-0000-4000-8000-000000000004','84100000-0000-4000-8000-000000000003');
select extensions.is(
 (select count(*)::int from public.get_online_status(array['84100000-0000-4000-8000-000000000003'::uuid])),
 0,'a block in either direction immediately hides online presence'
);

-- Removing the block must not restore relationship-scoped online visibility.
select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000004',true);
delete from public.blocks
where blocker_id='84100000-0000-4000-8000-000000000004'
  and blocked_id='84100000-0000-4000-8000-000000000003';

select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select count(*)::int from public.get_online_status(array['84100000-0000-4000-8000-000000000004'::uuid])),
 0,'unblocking does not restore online visibility for the revoked relationship'
);
select extensions.is(
 (select count(*)::int from public.get_my_online_visibility()
  where relationship_id='85100000-0000-4000-8000-000000000002'),
 0,'revoked relationship online preference is no longer visible'
);
select extensions.is(
 public.set_my_online_presence(),false,
 'participant cannot publish presence using only a revoked relationship opt-in'
);
select extensions.throws_ok(
 $fn$select public.set_relationship_online_visibility('85100000-0000-4000-8000-000000000002',true)$fn$,
 'P0001','Relationship access is unavailable',
 'participant cannot re-enable online visibility on a revoked relationship'
);
select extensions.is(
 public.set_relationship_online_visibility('85100000-0000-4000-8000-000000000002',false),
 true,'participant can still withdraw online visibility after block revocation'
);

-- Withdrawing consent must also remain possible after the relationship ends.
reset role;
update public.relationships set status='ended'
where id='85100000-0000-4000-8000-000000000002';
set local role authenticated;
select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000003',true);
select extensions.is(
 public.set_relationship_online_visibility('85100000-0000-4000-8000-000000000002',false),
 true,'participant can withdraw online visibility after the relationship has ended'
);
reset role;
select extensions.is(
 (select count(*)::int from public.relationship_presence_preferences
  where relationship_id='85100000-0000-4000-8000-000000000002'
    and visible_user_id='84100000-0000-4000-8000-000000000003'),
 0,'ended relationship online visibility preference is physically removed'
);

-- A role change away from Top must revoke the previous relationship opt-in.
select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000001',true);
select set_config('test.presence_role_request',
 public.request_relationship_role_change('85100000-0000-4000-8000-000000000001','sub')::text,true);
select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.respond_relationship_role_change(current_setting('test.presence_role_request')::uuid,'approve'),
 'approved','the other participant approves the role change away from Top'
);
select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::int from public.get_my_online_visibility()
  where relationship_id='85100000-0000-4000-8000-000000000001'),
 0,'changing from Top to Sub deletes the old online visibility opt-in'
);
select extensions.is(
 public.set_my_online_presence(),false,'the former Top heartbeat is cleared after the role change'
);

-- Returning to Top does not silently restore the old consent.
select set_config('test.presence_role_request',
 public.request_relationship_role_change('85100000-0000-4000-8000-000000000001','dominant')::text,true);
select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.respond_relationship_role_change(current_setting('test.presence_role_request')::uuid,'approve'),
 'approved','the other participant approves the return to Top'
);
select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.set_my_online_presence(),false,'returning to Top requires a fresh visibility choice'
);
select extensions.is(
 public.set_relationship_online_visibility('85100000-0000-4000-8000-000000000001',true),
 true,'the returned Top can explicitly opt in again'
);
select extensions.is(
 public.set_my_online_presence(),true,'the returned Top can publish only after the new opt-in'
);

-- Expired heartbeats must disappear even if the participant remains opted in.
reset role;
update public.user_presence
set last_heartbeat_at=clock_timestamp()-interval '91 seconds'
where user_id='84100000-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.sub','84100000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from public.get_online_status(array['84100000-0000-4000-8000-000000000001'::uuid])),
 0,'a heartbeat older than 90 seconds is treated as offline'
);

select * from extensions.finish();
reset role;
rollback;
