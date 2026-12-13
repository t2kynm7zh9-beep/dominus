begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(63);
select extensions.ok(
 exists (
   select 1 from storage.buckets
   where id='relationship-task-evidence'
     and public=false
     and file_size_limit=10485760
     and allowed_mime_types=array['image/jpeg','image/png','image/webp','application/pdf']::text[]
 ),
 'private evidence bucket enforces a 10 MB limit and an explicit safe MIME allowlist'
);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('81000000-0000-4000-8000-000000000001','authenticated','authenticated','task-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('81000000-0000-4000-8000-000000000002','authenticated','authenticated','task-bottom@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('81000000-0000-4000-8000-000000000003','authenticated','authenticated','task-outsider@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('81000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('81000000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('81000000-0000-4000-8000-000000000003','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('81000000-0000-4000-8000-000000000001','sensitive_profile','task-approval-test-v1'),
 ('81000000-0000-4000-8000-000000000002','sensitive_profile','task-approval-test-v1'),
 ('81000000-0000-4000-8000-000000000003','sensitive_profile','task-approval-test-v1');

insert into public.profiles(id,handle,display_name,role,city,is_visible)
values
 ('81000000-0000-4000-8000-000000000001','task_top_test','Task Top','dominant','Aalborg',true),
 ('81000000-0000-4000-8000-000000000002','task_bottom_test','Task Bottom','slave','Aarhus',true),
 ('81000000-0000-4000-8000-000000000003','task_outsider_test','Task Outsider','other','Odense',true);

set local role authenticated;
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
insert into public.relationships(
 id,initiator_id,invitee_id,initiator_relation_role,invitee_relation_role
) values (
 '82000000-0000-4000-8000-000000000001',
 '81000000-0000-4000-8000-000000000001',
 '81000000-0000-4000-8000-000000000002',
 'dominant','slave'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select public.respond_to_relationship_invitation(
 '82000000-0000-4000-8000-000000000001','accept'
);
select extensions.is(
 (select status from public.relationships where id='82000000-0000-4000-8000-000000000001'),
 'active','two authenticated users establish an active relationship'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $fn$insert into public.relationship_tasks(
   id,relationship_id,created_by,assigned_to,title,description,mode,intensity,approval_required
 ) values (
   '83000000-0000-4000-8000-000000000099',
   '82000000-0000-4000-8000-000000000001',
   '81000000-0000-4000-8000-000000000001',
   '81000000-0000-4000-8000-000000000002',
   'Legacy bypass','This must be rejected.','remote','low',false
 )$fn$,
 'P0001','New tasks must use the approval workflow',
 'authenticated clients cannot opt out of Top approval when creating a new task'
);
insert into public.relationship_tasks(
 id,relationship_id,created_by,assigned_to,title,description,mode,intensity,
 approval_required,evidence_required
) values (
 '83000000-0000-4000-8000-000000000001',
 '82000000-0000-4000-8000-000000000001',
 '81000000-0000-4000-8000-000000000001',
 '81000000-0000-4000-8000-000000000002',
 'Approvalstest','En ufarlig test med tydeligt færdigkriterium.','remote','low',true,false
);

select extensions.is(
 (select status from public.relationship_tasks where id='83000000-0000-4000-8000-000000000001'),
 'proposed','approval task starts proposed'
);
select extensions.is(
 (select count(*)::int from public.relationship_task_events
  where task_id='83000000-0000-4000-8000-000000000001' and event_type='proposed'),
 1,'proposal is recorded in immutable event history'
);
select extensions.throws_ok(
 $fn$select public.approve_relationship_task('83000000-0000-4000-8000-000000000001')$fn$,
 'P0001','Only a submitted task can be approved',
 'Top cannot approve a task before the assignee submits it'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select extensions.throws_ok(
 $fn$select public.submit_relationship_task('83000000-0000-4000-8000-000000000001','not assigned',null)$fn$,
 'P0001','Task not found or not assigned to this user',
 'non-participant cannot submit another user task'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
update public.relationship_tasks set status='accepted'
where id='83000000-0000-4000-8000-000000000001';
select extensions.is(
 (select status from public.relationship_tasks where id='83000000-0000-4000-8000-000000000001'),
 'accepted','assignee can accept the task'
);
select extensions.throws_ok(
 $fn$update public.relationship_tasks set status='submitted' where id='83000000-0000-4000-8000-000000000001'$fn$,
 'P0001','This task transition requires its authorized RPC',
 'assignee cannot bypass the submission RPC with a direct UPDATE'
);

select public.submit_relationship_task(
 '83000000-0000-4000-8000-000000000001','Færdigkriteriet er opfyldt.',null
);
select extensions.is(
 (select status from public.relationship_tasks where id='83000000-0000-4000-8000-000000000001'),
 'submitted','assignee can submit after acceptance without optional evidence'
);
select extensions.is(
 (select count(*)::int from public.relationship_task_submissions
  where task_id='83000000-0000-4000-8000-000000000001'),
 1,'first submission is stored as a separate immutable record'
);
select extensions.throws_ok(
 $fn$select public.approve_relationship_task('83000000-0000-4000-8000-000000000001')$fn$,
 'P0001','Only the assigned Top can approve this task',
 'assignee cannot approve their own submission'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select extensions.throws_ok(
 $fn$select public.approve_relationship_task('83000000-0000-4000-8000-000000000001')$fn$,
 'P0001','Only the assigned Top can approve this task',
 'non-participant cannot approve a submitted task'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $fn$select public.request_relationship_task_revision('83000000-0000-4000-8000-000000000001','   ')$fn$,
 'P0001','A revision reason is required',
 'revision request rejects an empty reason'
);
select extensions.throws_ok(
 $fn$update public.relationship_tasks set status='approved' where id='83000000-0000-4000-8000-000000000001'$fn$,
 'P0001','This task transition requires its authorized RPC',
 'direct UPDATE cannot approve a submitted task without the authorized RPC metadata'
);
select extensions.is(
 public.request_relationship_task_revision(
  '83000000-0000-4000-8000-000000000001','Tilføj en kort, konkret status på resultatet.'
 ),
 true,'Top can request a revision with a reason'
);
select extensions.is(
 (select status from public.relationship_tasks where id='83000000-0000-4000-8000-000000000001'),
 'revision_requested','revision request moves task to revision_requested'
);
select extensions.is(
 (select revision_reason from public.relationship_tasks where id='83000000-0000-4000-8000-000000000001'),
 'Tilføj en kort, konkret status på resultatet.','revision reason is persisted'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select public.submit_relationship_task(
 '83000000-0000-4000-8000-000000000001','Suppleret status: resultatet er gemt.',null
);
select extensions.is(
 (select count(*)::int from public.relationship_task_submissions
  where task_id='83000000-0000-4000-8000-000000000001'),
 2,'resubmission creates a second immutable submission rather than overwriting the first'
);
select extensions.is(
 (select status from public.relationship_tasks where id='83000000-0000-4000-8000-000000000001'),
 'submitted','resubmission returns task to submitted'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.approve_relationship_task('83000000-0000-4000-8000-000000000001'),
 true,'assigned Top approves only through the authenticated RPC'
);
select extensions.is(
 (select status from public.relationship_tasks where id='83000000-0000-4000-8000-000000000001'),
 'approved','approved is the terminal successful state'
);
select extensions.ok(
 (select approved_at is not null from public.relationship_tasks where id='83000000-0000-4000-8000-000000000001'),
 'approval timestamp is server-managed and persisted'
);
select extensions.throws_ok(
 $fn$select public.approve_relationship_task('83000000-0000-4000-8000-000000000001')$fn$,
 'P0001','Only a submitted task can be approved',
 'a second approval attempt cannot alter the terminal state'
);
select extensions.is(
 (select actor_id from public.relationship_task_events
  where task_id='83000000-0000-4000-8000-000000000001' and event_type='approved'),
 '81000000-0000-4000-8000-000000000001'::uuid,'approval actor is recorded in immutable event history'
);
select extensions.is(
 (select count(*)::int from public.relationship_task_events
  where task_id='83000000-0000-4000-8000-000000000001'),
 6,'proposal, acceptance, both submissions, revision and approval are all retained'
);
select extensions.is(
 (select count(*)::int from public.relationship_task_events
  where task_id='83000000-0000-4000-8000-000000000001'
    and event_type='revision_requested'
    and reason='Tilføj en kort, konkret status på resultatet.'),
 1,'revision reason is preserved in append-only event history'
);
select extensions.is(
 (select count(*)::int from public.relationship_task_events
  where task_id='83000000-0000-4000-8000-000000000001'
    and event_type='submitted' and submission_id is not null),
 2,'each submission event references its own immutable submission'
);

-- A proposed task can be declined only through the reasoned RPC.
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
insert into public.relationship_tasks(
 id,relationship_id,created_by,assigned_to,title,description,mode,intensity,
 approval_required,evidence_required
) values (
 '83000000-0000-4000-8000-000000000003',
 '82000000-0000-4000-8000-000000000001',
 '81000000-0000-4000-8000-000000000001',
 '81000000-0000-4000-8000-000000000002',
 'Decline reason','A test task that may be declined with a reason.','remote','low',true,false
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $$select public.decline_relationship_task('83000000-0000-4000-8000-000000000003','   ')$$,
 'P0001','A decline reason is required',
 'assignee cannot decline an approval task without a reason'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $$select public.decline_relationship_task('83000000-0000-4000-8000-000000000003','Not the assignee')$$,
 'P0001','Only the assignee can decline this task',
 'task creator cannot decline the task on behalf of the assignee'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $$update public.relationship_tasks set status='declined'
   where id='83000000-0000-4000-8000-000000000003'$$,
 'P0001','This task transition requires its authorized RPC',
 'direct table update cannot decline an approval task'
);
select extensions.is(
 public.decline_relationship_task(
  '83000000-0000-4000-8000-000000000003','Opgaven passer ikke til de aftalte rammer.'
 ),
 true,'assignee can decline through the reasoned RPC'
);
select extensions.is(
 (select status from public.relationship_tasks where id='83000000-0000-4000-8000-000000000003'),
 'declined','reasoned decline moves the task to declined'
);
select extensions.is(
 (select reason from public.relationship_task_events
  where task_id='83000000-0000-4000-8000-000000000003' and event_type='declined'),
 'Opgaven passer ikke til de aftalte rammer.','decline reason is preserved in append-only history'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
insert into public.relationship_tasks(
 id,relationship_id,created_by,assigned_to,title,description,mode,intensity,
 approval_required,evidence_required
) values (
 '83000000-0000-4000-8000-000000000002',
 '82000000-0000-4000-8000-000000000001',
 '81000000-0000-4000-8000-000000000001',
 '81000000-0000-4000-8000-000000000002',
 'Evidence task','En ufarlig testopgave med frivilligt aftalt dokumentation.','remote','low',true,true
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
update public.relationship_tasks set status='accepted'
where id='83000000-0000-4000-8000-000000000002';
select extensions.throws_ok(
 $fn$select public.submit_relationship_task('83000000-0000-4000-8000-000000000002','Udført',null)$fn$,
 'P0001','Evidence is required for this task',
 'task-specific required evidence is enforced by the submission RPC'
);

reset role;
insert into storage.objects(bucket_id,name)
values (
 'relationship-task-evidence',
 '82000000-0000-4000-8000-000000000001/83000000-0000-4000-8000-000000000002/81000000-0000-4000-8000-000000000002/proof.txt'
);
set local role authenticated;
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select public.submit_relationship_task(
 '83000000-0000-4000-8000-000000000002',
 'Dokumentation vedhæftet.',
 '82000000-0000-4000-8000-000000000001/83000000-0000-4000-8000-000000000002/81000000-0000-4000-8000-000000000002/proof.txt'
);
select extensions.ok(
 exists (
   select 1 from pg_policies
   where schemaname='storage'
     and tablename='objects'
     and policyname='Task evidence owner delete'
     and qual ilike '%relationship_task_submissions%'
 ),
 'Storage delete policy prevents removal of evidence attached to an immutable submission'
);
select extensions.throws_ok(
 $fn$delete from storage.objects
 where bucket_id='relationship-task-evidence'
   and name='82000000-0000-4000-8000-000000000001/83000000-0000-4000-8000-000000000002/81000000-0000-4000-8000-000000000002/proof.txt'$fn$,
 '42501','Direct deletion from storage tables is not allowed. Use the Storage API instead.',
 'SQL cannot bypass Storage lifecycle; the attached-evidence RLS delete guard is separately asserted above'
);
update public.relationship_tasks set status='cancelled'
where id='83000000-0000-4000-8000-000000000002';
select extensions.is(
 (select status from public.relationship_tasks where id='83000000-0000-4000-8000-000000000002'),
 'cancelled','assignee can stop a submitted task while it awaits review'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::int from storage.objects
  where bucket_id='relationship-task-evidence'
   and name='82000000-0000-4000-8000-000000000001/83000000-0000-4000-8000-000000000002/81000000-0000-4000-8000-000000000002/proof.txt'),
 1,'Top can read submitted evidence for the active relationship'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from storage.objects
  where bucket_id='relationship-task-evidence'
   and name='82000000-0000-4000-8000-000000000001/83000000-0000-4000-8000-000000000002/81000000-0000-4000-8000-000000000002/proof.txt'),
 1,'assignee can read their own submitted evidence'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select count(*)::int from storage.objects
  where bucket_id='relationship-task-evidence'
   and name='82000000-0000-4000-8000-000000000001/83000000-0000-4000-8000-000000000002/81000000-0000-4000-8000-000000000002/proof.txt'),
 0,'non-participant cannot read private task evidence'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
update public.relationships set status='paused'
where id='82000000-0000-4000-8000-000000000001';
select extensions.is(
 (select count(*)::int from storage.objects
  where bucket_id='relationship-task-evidence'
   and name='82000000-0000-4000-8000-000000000001/83000000-0000-4000-8000-000000000002/81000000-0000-4000-8000-000000000002/proof.txt'),
 0,'private evidence is unavailable while the relationship is paused'
);
select extensions.is(
 (select count(*)::int from public.relationship_task_events
  where task_id='83000000-0000-4000-8000-000000000002'),
 4,'task history remains readable during pause'
);

update public.relationships set status='active'
where id='82000000-0000-4000-8000-000000000001';
select extensions.is(
 (select count(*)::int from storage.objects
  where bucket_id='relationship-task-evidence'
   and name='82000000-0000-4000-8000-000000000001/83000000-0000-4000-8000-000000000002/81000000-0000-4000-8000-000000000002/proof.txt'),
 1,'evidence access resumes after a permitted relationship resume'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
update public.relationships set status='ended'
where id='82000000-0000-4000-8000-000000000001';
select extensions.is(
 (select count(*)::int from storage.objects
  where bucket_id='relationship-task-evidence'
   and name='82000000-0000-4000-8000-000000000001/83000000-0000-4000-8000-000000000002/81000000-0000-4000-8000-000000000002/proof.txt'),
 0,'private evidence is unavailable after relationship end'
);
select extensions.is(
 (select count(*)::int from public.relationship_task_events
  where task_id='83000000-0000-4000-8000-000000000002'),
 4,'append-only task history remains readable after relationship end'
);
select extensions.is(
 (select count(*)::int from public.relationship_task_submissions
  where task_id='83000000-0000-4000-8000-000000000002'),
 1,'submission text history remains readable after relationship end while evidence stays private'
);

insert into public.blocks(blocker_id,blocked_id)
values ('81000000-0000-4000-8000-000000000002','81000000-0000-4000-8000-000000000001');
select extensions.is(
 (select count(*)::int from public.relationship_task_events
  where task_id='83000000-0000-4000-8000-000000000002'),
 0,'blocking revokes shared task history access'
);
delete from public.blocks
where blocker_id='81000000-0000-4000-8000-000000000002'
  and blocked_id='81000000-0000-4000-8000-000000000001';
select extensions.is(
 (select count(*)::int from public.relationship_task_events
  where task_id='83000000-0000-4000-8000-000000000002'),
 0,'unblocking does not restore durable-revoked task history access'
);


-- Ubestemt retains Top-equivalent task authority until roles are explicitly set.
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
insert into public.relationships(
 id,initiator_id,invitee_id,initiator_relation_role,invitee_relation_role
) values (
 '82000000-0000-4000-8000-000000000002',
 '81000000-0000-4000-8000-000000000003',
 '81000000-0000-4000-8000-000000000002',
 'undefined','undefined'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select public.respond_to_relationship_invitation(
 '82000000-0000-4000-8000-000000000002','accept'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
insert into public.relationship_tasks(
 id,relationship_id,created_by,assigned_to,title,description,mode,intensity,approval_required
) values (
 '83000000-0000-4000-8000-000000000004',
 '82000000-0000-4000-8000-000000000002',
 '81000000-0000-4000-8000-000000000003',
 '81000000-0000-4000-8000-000000000002',
 'Ubestemt authority','Task authority must follow the temporary Top-equivalent rule.',
 'remote','low',true
);
select extensions.is(
 public.can_review_relationship_task('83000000-0000-4000-8000-000000000004'),
 true,'Ubestemt creator retains Top-equivalent review authority while both roles are unspecified'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
update public.relationship_tasks set status='accepted'
where id='83000000-0000-4000-8000-000000000004';
select extensions.is(
 public.can_submit_relationship_task('83000000-0000-4000-8000-000000000004'),
 true,'Ubestemt partner can submit a task assigned by the other Ubestemt participant'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select extensions.is(
 public.can_review_relationship_task('83000000-0000-4000-8000-000000000004'),
 true,'Ubestemt creator remains eligible to review before roles are explicitly assigned'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);

select public.submit_relationship_task(
 '83000000-0000-4000-8000-000000000004','Opgaven er udført.',null
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select extensions.is(
 public.approve_relationship_task('83000000-0000-4000-8000-000000000004'),
 true,'Ubestemt creator can approve the submitted task while roles remain unspecified'
);
select extensions.is(
 (select status from public.relationship_tasks where id='83000000-0000-4000-8000-000000000004'),
 'approved','Ubestemt approval completes the same protected state transition'
);

-- Consent withdrawal and relationship exit remain available while task history exists.
update public.profile_consents
set withdrawn_at=now()
where user_id='81000000-0000-4000-8000-000000000003'
  and purpose='sensitive_profile'
  and withdrawn_at is null;
select extensions.is(
 (select count(*)::int from public.profile_consents
  where user_id='81000000-0000-4000-8000-000000000003'
    and purpose='sensitive_profile' and withdrawn_at is null),
 0,'participant can withdraw profile consent while task history exists'
);
select extensions.is(
 public.can_read_relationship_task_history('82000000-0000-4000-8000-000000000002'),
 false,'withdrawn consent immediately revokes shared task history access'
);
select extensions.is(
 (select status from public.relationship_tasks where id='83000000-0000-4000-8000-000000000004'),
 'approved','consent withdrawal does not rewrite or erase task state'
);
update public.relationships set status='ended'
where id='82000000-0000-4000-8000-000000000002';
select extensions.is(
 (select status from public.relationships where id='82000000-0000-4000-8000-000000000002'),
 'ended','participant can end the relationship after withdrawing consent with task history present'
);

reset role;
do $retention$
declare
  task_delete_blocked boolean := false;
  relationship_delete_blocked boolean := false;
begin
  begin
    delete from public.relationship_tasks
    where id='83000000-0000-4000-8000-000000000001';
  exception when others then
    task_delete_blocked := true;
  end;
  begin
    delete from public.relationships
    where id='82000000-0000-4000-8000-000000000001';
  exception when others then
    relationship_delete_blocked := true;
  end;
  if not task_delete_blocked or not relationship_delete_blocked then
    raise exception 'task or relationship hard deletion unexpectedly succeeded';
  end if;
end;
$retention$;
select extensions.is(
 (select count(*)::int from public.relationship_task_events
  where task_id='83000000-0000-4000-8000-000000000004'),
 4,'task event history remains append-only after consent withdrawal and relationship end'
);
select extensions.ok(
 exists(select 1 from public.relationship_tasks where id='83000000-0000-4000-8000-000000000001')
 and exists(select 1 from public.relationships where id='82000000-0000-4000-8000-000000000001'),
 'task and relationship hard deletion is restricted while append-only history exists'
);

select extensions.ok(
 not has_column_privilege('authenticated','public.relationship_tasks','approved_at','UPDATE')
 and not has_column_privilege('authenticated','public.relationship_tasks','submission_count','UPDATE')
 and not has_column_privilege('authenticated','public.relationship_tasks','revision_reason','UPDATE')
 and not has_column_privilege('authenticated','public.relationship_tasks','decline_reason','UPDATE')
 and not has_table_privilege('authenticated','public.relationship_tasks','DELETE'),
 'authenticated clients cannot forge review metadata, submission counters or decline reasons, or hard-delete tasks'
);
select extensions.ok(
 not has_table_privilege('authenticated','public.relationship_task_submissions','INSERT')
 and not has_table_privilege('authenticated','public.relationship_task_submissions','UPDATE')
 and not has_table_privilege('authenticated','public.relationship_task_submissions','DELETE'),
 'clients cannot insert, update or delete submission history directly'
);
select extensions.ok(
 not has_table_privilege('authenticated','public.relationship_task_events','INSERT')
 and not has_table_privilege('authenticated','public.relationship_task_events','UPDATE')
 and not has_table_privilege('authenticated','public.relationship_task_events','DELETE'),
 'clients cannot insert, update or delete event history directly'
);

select * from extensions.finish();
rollback;
