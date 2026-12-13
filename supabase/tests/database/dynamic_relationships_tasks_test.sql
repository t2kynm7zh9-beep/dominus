begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(50);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('20000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'dynamic-a@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
  ('20000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'dynamic-b@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
  ('20000000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'dynamic-c@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now());

insert into public.age_assurance (user_id, provider, status, verified_at)
values
  ('20000000-0000-4000-8000-000000000001', 'test-fixture', 'verified', now()),
  ('20000000-0000-4000-8000-000000000002', 'test-fixture', 'verified', now()),
  ('20000000-0000-4000-8000-000000000003', 'test-fixture', 'verified', now());

insert into public.profile_consents (user_id, purpose, consent_text_version)
values
  ('20000000-0000-4000-8000-000000000001', 'sensitive_profile', 'dynamic-test-v1'),
  ('20000000-0000-4000-8000-000000000002', 'sensitive_profile', 'dynamic-test-v1'),
  ('20000000-0000-4000-8000-000000000003', 'sensitive_profile', 'dynamic-test-v1');

insert into public.profiles (id, handle, display_name, role, city, is_visible)
values
  ('20000000-0000-4000-8000-000000000001', 'dynamic_a_test', 'Dynamic A', 'dominant', 'Aalborg', true),
  ('20000000-0000-4000-8000-000000000002', 'dynamic_b_test', 'Dynamic B', 'sub', 'Aarhus', true),
  ('20000000-0000-4000-8000-000000000003', 'dynamic_c_test', 'Dynamic C', 'switch', 'Odense', true);

insert into public.likes (sender_id, recipient_id)
values
  ('20000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000002'),
  ('20000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000001');

-- The invitee is the only party allowed to activate an invitation.
set local role authenticated;
select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);

insert into public.relationships (id, initiator_id, invitee_id, initiator_relation_role, invitee_relation_role)
values (
  '30000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000002',
  'dominant',
  'slave'
);

select extensions.is(
  (select status from public.relationships where id='30000000-0000-4000-8000-000000000001'),
  'pending',
  'relationship starts pending'
);

-- Counterproposal role fields must reject NULL explicitly (SQL NULL is not caught by NOT IN).
select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);
insert into public.relationships (id, initiator_id, invitee_id, initiator_relation_role, invitee_relation_role)
values (
  '30000000-0000-4000-8000-000000000004',
  '20000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000003',
  'dominant',
  'slave'
);
select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000003', true);
select extensions.throws_ok(
  $fn$select public.respond_to_relationship_invitation(
    '30000000-0000-4000-8000-000000000004','counter',null,null
  )$fn$,
  'P0001','Invalid role selection',
  'counterproposal rejects both role fields being NULL'
);
select extensions.throws_ok(
  $fn$select public.respond_to_relationship_invitation(
    '30000000-0000-4000-8000-000000000004','counter','dominant',null
  )$fn$,
  'P0001','Invalid role selection',
  'counterproposal rejects one missing role field'
);

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000003', true);
select extensions.is(
  (select count(*)::int from public.relationships where id='30000000-0000-4000-8000-000000000001'),
  0,
  'non-participant cannot read relationship'
);

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', true);
select public.respond_to_relationship_invitation(
  '30000000-0000-4000-8000-000000000001','accept'
);

select extensions.is(
  (select status from public.relationships where id='30000000-0000-4000-8000-000000000001'),
  'active',
  'invitee can accept relationship'
);

select extensions.is(
  (select initiator_relation_role from public.relationships where id='30000000-0000-4000-8000-000000000001'),
  'dominant',
  'initiator role proposal remains unchanged when invitee accepts'
);
select extensions.is(
  (select invitee_relation_role from public.relationships where id='30000000-0000-4000-8000-000000000001'),
  'slave',
  'invitee acceptance preserves the explicitly proposed complementary role'
);
select extensions.throws_ok(
  $fn$update public.relationships set initiator_relation_role='slave' where id='30000000-0000-4000-8000-000000000001'$fn$,
  'P0001','A role change requires explicit approval by the other participant',
  'invitee cannot change the initiator role'
);

-- Global profile roles deliberately contradict the agreed roles in this relationship.
reset role;
update public.profiles set role='sub' where id='20000000-0000-4000-8000-000000000001';
update public.profiles set role='dominant' where id='20000000-0000-4000-8000-000000000002';
set local role authenticated;

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', true);
select extensions.throws_ok(
  $fn$insert into public.relationship_tasks (relationship_id,created_by,assigned_to,title,description,mode,intensity)
      values ('30000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000001','Ugyldig opgave','Denne opgave skal afvises af relationsrollerne.','remote','low')$fn$,
  'P0001','Only the relationship Dominant can assign a task to its Sub or Slave',
  'profile Dominant cannot assign a task when the relationship assigns Sub'
);
select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);
insert into public.relationship_tasks (
  id, relationship_id, created_by, assigned_to, title, description, mode, intensity
) values (
  '40000000-0000-4000-8000-000000000001',
  '30000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000002',
  'Testopgave',
  'En ufarlig testopgave til automatiseret kontrol.',
  'remote',
  'low'
);

select extensions.is(
  (select status from public.relationship_tasks where id='40000000-0000-4000-8000-000000000001'),
  'proposed',
  'task starts as proposed'
);

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000003', true);
select extensions.is(
  (select count(*)::int from public.relationship_tasks where id='40000000-0000-4000-8000-000000000001'),
  0,
  'non-participant cannot read a relationship task'
);
select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);
select extensions.is(
  (select created_by from public.relationship_tasks where id='40000000-0000-4000-8000-000000000001'),
  '20000000-0000-4000-8000-000000000001'::uuid,
  'profile Sub can assign the task when they are Dominant in this relationship'
);

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', true);
update public.relationship_tasks set status='accepted'
where id='40000000-0000-4000-8000-000000000001';

select extensions.is(
  (select status from public.relationship_tasks where id='40000000-0000-4000-8000-000000000001'),
  'accepted',
  'assignee can accept task'
);

update public.relationship_tasks set status='completed'
where id='40000000-0000-4000-8000-000000000001';

select extensions.is(
  (select status from public.relationship_tasks where id='40000000-0000-4000-8000-000000000001'),
  'completed',
  'assignee can complete accepted task'
);

-- Both participants may stop an accepted task, and the database records the stop time.
select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);
insert into public.relationship_tasks (
  id, relationship_id, created_by, assigned_to, title, description, mode, intensity
) values (
  '40000000-0000-4000-8000-000000000002',
  '30000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000002',
  'Stoptest fra modtager',
  'Test af modtagerens ret til at stoppe en accepteret opgave.',
  'remote',
  'low'
);
select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', true);
update public.relationship_tasks set status='accepted'
where id='40000000-0000-4000-8000-000000000002';
update public.relationship_tasks set status='cancelled'
where id='40000000-0000-4000-8000-000000000002';
select extensions.is(
  (select status from public.relationship_tasks where id='40000000-0000-4000-8000-000000000002'),
  'cancelled',
  'assignee can stop an accepted task'
);
select extensions.ok(
  (select cancelled_at is not null from public.relationship_tasks where id='40000000-0000-4000-8000-000000000002'),
  'assignee stop records cancellation timestamp'
);

select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);
insert into public.relationship_tasks (
  id, relationship_id, created_by, assigned_to, title, description, mode, intensity
) values (
  '40000000-0000-4000-8000-000000000003',
  '30000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000002',
  'Stoptest fra opretter',
  'Test af opretterens ret til at annullere en accepteret opgave.',
  'remote',
  'low'
);
select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', true);
update public.relationship_tasks set status='accepted'
where id='40000000-0000-4000-8000-000000000003';
select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', true);
update public.relationship_tasks set status='cancelled'
where id='40000000-0000-4000-8000-000000000003';
select extensions.is(
  (select status from public.relationship_tasks where id='40000000-0000-4000-8000-000000000003'),
  'cancelled',
  'task creator can cancel an accepted task'
);
select extensions.ok(
  (select cancelled_at is not null from public.relationship_tasks where id='40000000-0000-4000-8000-000000000003'),
  'creator cancellation records timestamp'
);

select extensions.ok(
  has_table_privilege('authenticated','public.relationship_tasks','select')
  and has_table_privilege('authenticated','public.relationship_tasks','insert')
  and has_table_privilege('authenticated','public.relationships','select')
  and not has_table_privilege('anon','public.relationships','select'),
  'DYNAMIC grants are limited to authenticated users'
);


-- Invitation decline and cancellation are limited to the correct participant.
reset role;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
insert into public.relationships (id,initiator_id,invitee_id) values
 ('30000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000003');
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
insert into public.relationships (id,initiator_id,invitee_id) values
 ('30000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000003');

set local role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $fn$update public.relationships set status='declined' where id='30000000-0000-4000-8000-000000000002'$fn$,
 'P0001','Only the invitee can decline a relationship invitation',
 'initiator cannot decline own invitation'
);
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',true);
update public.relationships set status='declined' where id='30000000-0000-4000-8000-000000000002';
select extensions.is((select status from public.relationships where id='30000000-0000-4000-8000-000000000002'),'declined','invitee can decline pending invitation');
select extensions.ok((select ended_at is not null from public.relationships where id='30000000-0000-4000-8000-000000000002'),'decline sets end timestamp');

select extensions.throws_ok(
 $fn$update public.relationships set status='cancelled' where id='30000000-0000-4000-8000-000000000003'$fn$,
 'P0001','Only the initiator can cancel a pending relationship invitation',
 'invitee cannot cancel another user invitation'
);
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
update public.relationships set status='cancelled' where id='30000000-0000-4000-8000-000000000003';
select extensions.is((select status from public.relationships where id='30000000-0000-4000-8000-000000000003'),'cancelled','initiator can cancel pending invitation');
select extensions.ok((select ended_at is not null from public.relationships where id='30000000-0000-4000-8000-000000000003'),'cancellation sets end timestamp');

-- Only assigned Top can pause a fixed-role relationship; Sub can still exit.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
  $fn$update public.relationships set status='paused' where id='30000000-0000-4000-8000-000000000001'$fn$,
  'P0001','Only the assigned Top or a participant in an undecided relationship may pause it',
  'assigned Sub/Slave cannot pause an active relationship'
);
select extensions.is((select status from public.relationships where id='30000000-0000-4000-8000-000000000001'),'active','Sub pause denial leaves relationship active');
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
update public.relationships set status='paused' where id='30000000-0000-4000-8000-000000000001';
select extensions.is((select status from public.relationships where id='30000000-0000-4000-8000-000000000001'),'paused','assigned Top can pause active relationship');
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
  $fn$update public.relationships set status='active' where id='30000000-0000-4000-8000-000000000001'$fn$,
  'P0001','Only the assigned Top or a participant in an undecided relationship may resume it',
  'assigned Sub/Slave cannot resume a paused relationship'
);
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
update public.relationships set status='active' where id='30000000-0000-4000-8000-000000000001';
select extensions.is((select status from public.relationships where id='30000000-0000-4000-8000-000000000001'),'active','assigned Top can resume paused relationship');
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
update public.relationships set status='ended' where id='30000000-0000-4000-8000-000000000001';
select extensions.is((select status from public.relationships where id='30000000-0000-4000-8000-000000000001'),'ended','participant can end active relationship');
select extensions.ok((select ended_at is not null from public.relationships where id='30000000-0000-4000-8000-000000000001'),'ending sets end timestamp');
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $fn$update public.relationships set status='active' where id='30000000-0000-4000-8000-000000000001'$fn$,
 'P0001','Invalid relationship state transition',
 'ended relationship cannot be reactivated'
);


-- A counterproposal remains inactive until the original proposer accepts it.
reset role;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
insert into public.relationships (id,initiator_id,invitee_id,initiator_relation_role,invitee_relation_role)
values ('30000000-0000-4000-8000-000000000004',
        '20000000-0000-4000-8000-000000000001',
        '20000000-0000-4000-8000-000000000002',
        'dominant','slave');
set local role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
select public.respond_to_relationship_invitation(
  '30000000-0000-4000-8000-000000000004','counter','slave','dominant'
);
select extensions.is(
  (select status from public.relationships where id='30000000-0000-4000-8000-000000000004'),
  'counter_proposed','invitee counterproposal remains pending'
);
select extensions.is(
  (select accepted_at from public.relationships where id='30000000-0000-4000-8000-000000000004'),
  null::timestamptz,'counterproposal does not set acceptance timestamp'
);
select extensions.throws_ok(
  $fn$select public.respond_to_relationship_invitation('30000000-0000-4000-8000-000000000004','accept_counter')$fn$,
  'P0001','Only the original proposer can accept a counterproposal',
  'invitee cannot accept their own counterproposal'
);
select extensions.throws_ok(
  $fn$update public.relationships set status='active' where id='30000000-0000-4000-8000-000000000004'$fn$,
  'P0001','Only the original proposer can accept a counterproposal',
  'invitee cannot bypass counter acceptance with a direct table update'
);
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
select public.respond_to_relationship_invitation(
  '30000000-0000-4000-8000-000000000004','accept_counter'
);
select extensions.is(
  (select status from public.relationships where id='30000000-0000-4000-8000-000000000004'),
  'active','original proposer can accept counterproposal'
);
select extensions.ok(
  (select accepted_at is not null from public.relationships where id='30000000-0000-4000-8000-000000000004'),
  'accepted counterproposal records acceptance timestamp'
);


-- Both Ubestemt participants can propose tasks to one another and accept/complete them.
reset role;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
insert into public.relationships (
  id,initiator_id,invitee_id,initiator_relation_role,invitee_relation_role
) values (
  '30000000-0000-4000-8000-000000000005',
  '20000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000003',
  'undefined','undefined'
);
set local role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',true);
update public.relationships set status='active'
where id='30000000-0000-4000-8000-000000000005';

select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
insert into public.relationship_tasks (
  id,relationship_id,created_by,assigned_to,title,description,mode,intensity
) values (
  '40000000-0000-4000-8000-000000000004',
  '30000000-0000-4000-8000-000000000005',
  '20000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000003',
  'Ubestemt opgave A','Fælles udforskning med tydeligt afslutningskriterium.','remote','low'
);
select extensions.is(
  (select status from public.relationship_tasks where id='40000000-0000-4000-8000-000000000004'),
  'proposed','first Ubestemt participant can assign a task'
);

select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',true);
insert into public.relationship_tasks (
  id,relationship_id,created_by,assigned_to,title,description,mode,intensity
) values (
  '40000000-0000-4000-8000-000000000005',
  '30000000-0000-4000-8000-000000000005',
  '20000000-0000-4000-8000-000000000003',
  '20000000-0000-4000-8000-000000000001',
  'Ubestemt opgave B','Den anden deltager kan også foreslå en opgave.','remote','low'
);
select extensions.is(
  (select created_by from public.relationship_tasks where id='40000000-0000-4000-8000-000000000005'),
  '20000000-0000-4000-8000-000000000003'::uuid,'second Ubestemt participant can also assign a task'
);

update public.relationship_tasks set status='accepted'
where id='40000000-0000-4000-8000-000000000004';
update public.relationship_tasks set status='completed'
where id='40000000-0000-4000-8000-000000000004';
select extensions.is(
  (select status from public.relationship_tasks where id='40000000-0000-4000-8000-000000000004'),
  'completed','Ubestemt assignee can accept and complete a task'
);

select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
update public.relationship_tasks set status='accepted'
where id='40000000-0000-4000-8000-000000000005';
update public.relationship_tasks set status='completed'
where id='40000000-0000-4000-8000-000000000005';
select extensions.is(
  (select status from public.relationship_tasks where id='40000000-0000-4000-8000-000000000005'),
  'completed','first Ubestemt assignee can accept and complete the reverse task'
);

select extensions.ok(
  exists (
    select 1 from pg_publication_tables
    where pubname='supabase_realtime'
      and schemaname='public'
      and tablename='relationship_tasks'
  ),
  'relationship task changes are enabled for Realtime delivery'
);


-- Blocking revokes shared relationship access for both accounts. Removing the
-- block does not restore access: a future explicit reauthorization flow is required.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
insert into public.blocks(blocker_id,blocked_id)
values ('20000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000001');

select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
select extensions.is(
  (select count(*)::int from public.relationship_tasks
   where id='40000000-0000-4000-8000-000000000001'),
  0,
  'blocked participant cannot read shared relationship tasks'
);
select extensions.is(
  public.can_access_relationship_content('30000000-0000-4000-8000-000000000001'),
  false,
  'block revokes the first participant shared relationship access'
);

select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
select extensions.is(
  (select count(*)::int from public.relationship_tasks
   where id='40000000-0000-4000-8000-000000000001'),
  0,
  'the blocker also loses shared relationship task access'
);
delete from public.blocks
where blocker_id='20000000-0000-4000-8000-000000000002'
  and blocked_id='20000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
select extensions.is(
  public.can_access_relationship_content('30000000-0000-4000-8000-000000000001'),
  false,
  'unblocking alone does not silently restore relationship access'
);
select extensions.is(
  (select count(*)::int from public.relationship_tasks
   where id='40000000-0000-4000-8000-000000000001'),
  0,
  'private task history remains unavailable after unblocking'
);

select extensions.is(
  public.can_access_relationship_content('30000000-0000-4000-8000-000000000004'),
  false,
  'unblocking does not restore access to another historical relationship for the same pair'
);

reset role;
select * from extensions.finish();
rollback;
