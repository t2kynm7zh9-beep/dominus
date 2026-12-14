begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(41);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('68100000-0000-4000-8000-000000000001','authenticated','authenticated','exit-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('68100000-0000-4000-8000-000000000002','authenticated','authenticated','exit-sub@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('68100000-0000-4000-8000-000000000003','authenticated','authenticated','exit-outsider@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('68100000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('68100000-0000-4000-8000-000000000002','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('68100000-0000-4000-8000-000000000001','sensitive_profile','exit-safety-v1'),
 ('68100000-0000-4000-8000-000000000002','sensitive_profile','exit-safety-v1');

insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('68100000-0000-4000-8000-000000000001','exit_safety_top','Exit Top','dominant',true),
 ('68100000-0000-4000-8000-000000000002','exit_safety_sub','Exit Sub','slave',true);

insert into public.likes(sender_id,recipient_id)
values
 ('68100000-0000-4000-8000-000000000001','68100000-0000-4000-8000-000000000002'),
 ('68100000-0000-4000-8000-000000000002','68100000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('69100000-0000-4000-8000-000000000001',
 '68100000-0000-4000-8000-000000000001','68100000-0000-4000-8000-000000000002',
 'pending','dominant','slave');

select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='69100000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000001',true);
insert into public.relationship_rulesets(
 id,relationship_id,version,created_by,assigned_to,title,answers,document,status,
 proposed_at,mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules,
 control_settings
) values (
 '6a100000-0000-4000-8000-000000000001',
 '69100000-0000-4000-8000-000000000001',1,
 '68100000-0000-4000-8000-000000000001',
 '68100000-0000-4000-8000-000000000002',
 'Exit safety fixture',
 '{
   "purpose":"Test the independent exit rights under active chat controls",
   "communication":"Both participants retain independent exit options",
   "expectations":"No assumed obligations",
   "boundaries":"Either participant can stop and withdraw consent",
   "routines":"No mandatory routine",
   "responsibilities":"Each participant controls their own account",
   "privacy":"Private information stays private",
   "checkins":"No required check-ins",
   "review":"Review only by mutual agreement",
   "stop_signal":"Either participant may end the relationship"
 }'::jsonb,
 'DOMINUS exit safety test ruleset document. This is a test fixture for authenticated two-party exit rights while relationship controls are enabled.',
 'draft',null,'remote','{}'::jsonb,false,
 '{"remote_first_message":"Aftalt hilsen"}'::jsonb,
 '[{"id":"remote_first_message","category":"Første hilsen","label":"Første hilsen","value":"Aftalt hilsen","scope":"remote"}]'::jsonb,
 '{
   "points":{"enabled":true,"reset_period":"never","timezone":"Europe/Copenhagen","punishment_threshold":-10,"reward_threshold":100,"punishments":["skammekrog","write_list","extra_roulette","lower_message_limit","hide_online","lock_gallery","apology_letter","recovery_task"],"rewards":["extra_messages","gallery_access_offer","special_task"]},
   "ask_permission":{"enabled":true,"request_expiry_hours":24,"cooldown_minutes":60}
 }'::jsonb
);

update public.relationship_rulesets set status='proposed'
where id='6a100000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.respond_relationship_ruleset('6a100000-0000-4000-8000-000000000001','accepted'),
 'accepted',
 'the Sub/Slave accepts the ruleset that enables Skammekrog and permission-to-ask mode'
);

select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000001',true);
select extensions.ok(
 public.apply_relationship_point_action(
  '69100000-0000-4000-8000-000000000001','punishment','skammekrog',
  'Authenticated exit-right regression test',10,'{}'::jsonb
 ) is not null,
 'Top activates Skammekrog through the accepted control catalogue'
);

select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000002',true);
select extensions.ok(
 (select submissive_silenced_until>clock_timestamp() from public.relationships
  where id='69100000-0000-4000-8000-000000000001'),
 'Skammekrog and the chat silence timer are active during the Sub/Slave exit actions'
);
select extensions.is(
 public.current_relationship_control_settings('69100000-0000-4000-8000-000000000001')
   #>> '{ask_permission,enabled}',
 'true',
 'permission-to-ask remains enabled by the accepted ruleset while silence is active'
);

select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000001',true);
select extensions.ok(
 (public.add_relationship_points('69100000-0000-4000-8000-000000000001',-10,'Threshold fixture before block')->>'entry_id') is not null,
 'Top creates point history and reaches the configured threshold before the block'
);
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000002',true);

update public.profile_consents set withdrawn_at=clock_timestamp()
where user_id='68100000-0000-4000-8000-000000000002'
  and purpose='sensitive_profile' and withdrawn_at is null;
select extensions.ok(
 exists(select 1 from public.profile_consents
  where user_id='68100000-0000-4000-8000-000000000002' and withdrawn_at is not null),
 'authenticated Sub/Slave can withdraw their own profile consent while Skammekrog is active'
);

insert into public.reports(reporter_id,reported_user_id,category,details)
values ('68100000-0000-4000-8000-000000000002','68100000-0000-4000-8000-000000000001',
 'other','Authenticated exit-right regression test: report from Sub to Top.');
select extensions.ok(
 exists(select 1 from public.reports
  where reporter_id='68100000-0000-4000-8000-000000000002'
    and reported_user_id='68100000-0000-4000-8000-000000000001'),
 'authenticated Sub/Slave can report Top while Skammekrog is active'
);

select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000001',true);
select set_config(
 'test.blocked_role_change',
 public.request_relationship_role_change('69100000-0000-4000-8000-000000000001','undefined')::text,
 true
);
insert into public.relationship_rulesets(
 id,relationship_id,version,created_by,assigned_to,title,answers,document,status,
 proposed_at,mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules,control_settings
)
select
 '6a100000-0000-4000-8000-000000000002',
 relationship_id,2,'68100000-0000-4000-8000-000000000001',assigned_to,'Ruleset pending at block',
 answers,document,'draft',null,mode,concrete_rules,hide_after_acceptance,
 questionnaire_answers,structured_rules,control_settings
from public.relationship_rulesets
where id='6a100000-0000-4000-8000-000000000001';

update public.relationship_rulesets set status='proposed'
where id='6a100000-0000-4000-8000-000000000002';

select set_config(
 'test.blocked_point_action',
 (select id::text from public.relationship_point_actions
  where relationship_id='69100000-0000-4000-8000-000000000001'
    and action_code='skammekrog' and revoked_at is null
  order by created_at desc limit 1),true
);
-- Re-establish the authenticated test identity after the consent-withdrawal
-- and relationship-control RPCs. Blocking must remain available independently
-- of profile consent.
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000002',true);
select extensions.is(
 auth.uid(),'68100000-0000-4000-8000-000000000002'::uuid,
 'the participant retains their authenticated identity after withdrawing profile consent'
);
insert into public.blocks(blocker_id,blocked_id)
values ('68100000-0000-4000-8000-000000000002','68100000-0000-4000-8000-000000000001');
select extensions.ok(
 exists(select 1 from public.blocks
  where blocker_id='68100000-0000-4000-8000-000000000002'
    and blocked_id='68100000-0000-4000-8000-000000000001'),
 'authenticated Sub/Slave can block Top while Skammekrog is active'
);
select extensions.ok(
 not public.can_access_relationship_content('69100000-0000-4000-8000-000000000001'),
 'blocking Top revokes shared relationship and gallery access'
);
select extensions.is(
 (select count(*)::integer from public.relationship_rulesets
  where relationship_id='69100000-0000-4000-8000-000000000001'),
 0,
 'ruleset proposals and history are hidden after a durable block revocation'
);
select extensions.is(
 (select count(*)::integer from public.relationship_role_change_requests
  where relationship_id='69100000-0000-4000-8000-000000000001'),
 0,
 'role-change proposals and history are hidden after a durable block revocation'
);

select extensions.is(
 (select count(*)::integer from public.relationship_point_entries
  where relationship_id='69100000-0000-4000-8000-000000000001'),
 0,
 'direct point-entry history reads are hidden after a block'
);
select extensions.is(
 (select count(*)::integer from public.relationship_point_threshold_events
  where relationship_id='69100000-0000-4000-8000-000000000001'),
 0,
 'direct point-threshold history reads are hidden after a block'
);
select extensions.is(
 (select count(*)::integer from public.relationship_point_actions
  where relationship_id='69100000-0000-4000-8000-000000000001'),
 0,
 'direct point-action history reads are hidden after a block'
);

-- Relationship-control SECURITY DEFINER RPCs must also stop after a block.
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $query$select public.set_relationship_online_visibility('69100000-0000-4000-8000-000000000001',true)$query$,
 'P0001','Relationship access is unavailable',
 'Top cannot change online visibility after the relationship is blocked'
);
select extensions.throws_ok(
 $query$select public.set_submissive_chat_silence('69100000-0000-4000-8000-000000000001',10)$query$,
 'P0001','Only the assigned Top or a participant in an undecided relationship may set chat silence',
 'Top cannot change chat silence after the relationship is blocked'
);
select extensions.throws_ok(
 $query$select public.update_submissive_chat_controls('69100000-0000-4000-8000-000000000001',2::smallint)$query$,
 'P0001','Only the assigned Top or a participant in an undecided relationship may set chat controls',
 'Top cannot change chat limits after the relationship is blocked'
);
select extensions.throws_ok(
 $query$select public.update_relationship_display_names('69100000-0000-4000-8000-000000000001','Top label','Sub label')$query$,
 'P0001','Only the assigned Top or a participant in an undecided relationship may change its display names',
 'Top cannot change relationship display names after the relationship is blocked'
);

-- SECURITY DEFINER point RPCs must enforce the same durable revocation as RLS.
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $query$select public.get_relationship_points_state('69100000-0000-4000-8000-000000000001')$query$,
 'P0001','Relationship access is unavailable',
 'Top cannot read point balances after the relationship is blocked'
);
select extensions.throws_ok(
 $query$select public.add_relationship_points('69100000-0000-4000-8000-000000000001',1,'Blocked relationship test')$query$,
 'P0001','Relationship access is unavailable',
 'Top cannot add points after the relationship is blocked'
);
select extensions.throws_ok(
 $query$select public.apply_relationship_point_action('69100000-0000-4000-8000-000000000001','punishment','hide_online','Blocked relationship test',10,'{}'::jsonb)$query$,
 'P0001','Relationship access is unavailable',
 'Top cannot apply a point action after the relationship is blocked'
);
select extensions.throws_ok(
 $query$select public.revoke_relationship_point_action(current_setting('test.blocked_point_action')::uuid)$query$,
 'P0001','Relationship access is unavailable',
 'Top cannot mutate an existing point action after the relationship is blocked'
);

select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $query$select public.respond_relationship_role_change(current_setting('test.blocked_role_change')::uuid,'approve')$query$,
 'P0001','An active relationship is required',
 'a pending role change cannot be approved after a block'
);
select extensions.throws_ok(
 $query$select public.respond_relationship_ruleset('6a100000-0000-4000-8000-000000000002','accepted')$query$,
 'P0001','An active relationship with current age assurance for both participants is required',
 'a proposed ruleset cannot be accepted after a block'
);

select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $query$select public.set_relationship_gallery_access('69100000-0000-4000-8000-000000000001',false)$query$,
 'P0001','Relationship access is unavailable',
 'gallery permission cannot be changed after a durable block revocation'
);
select extensions.throws_ok(
 $query$select public.set_relationship_online_visibility('69100000-0000-4000-8000-000000000001',true)$query$,
 'P0001','Relationship access is unavailable',
 'online visibility cannot be changed after a durable block revocation'
);
select extensions.throws_ok(
 $query$select public.update_submissive_chat_controls('69100000-0000-4000-8000-000000000001',2::smallint)$query$,
 'P0001','Only the assigned Top or a participant in an undecided relationship may set chat controls',
 'chat message limits cannot be changed after a durable block revocation'
);
select extensions.throws_ok(
 $query$select public.set_submissive_chat_silence('69100000-0000-4000-8000-000000000001',5)$query$,
 'P0001','Only the assigned Top or a participant in an undecided relationship may set chat silence',
 'chat silence cannot be changed after a durable block revocation'
);
select extensions.throws_ok(
 $query$select public.update_relationship_display_names('69100000-0000-4000-8000-000000000001','Top','Sub')$query$,
 'P0001','Only the assigned Top or a participant in an undecided relationship may change its display names',
 'relationship display names cannot be changed after a durable block revocation'
);
select extensions.throws_ok(
 $query$select public.current_relationship_control_settings('69100000-0000-4000-8000-000000000001')$query$,
 'P0001','Relationship participant access required',
 'relationship control settings are not readable after a durable block revocation'
);

select extensions.is(
 public.respond_relationship_role_change(current_setting('test.blocked_role_change')::uuid,'cancel'),
 'cancelled',
 'the requester can still cancel their own pending role change after a block'
);
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000002',true);

select extensions.ok(
 (select status='active' and submissive_silenced_until>clock_timestamp()
  from public.relationships where id='69100000-0000-4000-8000-000000000001'),
 'relationship remains active and Skammekrog silence remains active after report and block'
);
select extensions.is(
 public.end_relationship('69100000-0000-4000-8000-000000000001'),
 'ended',
 'authenticated Sub/Slave can end the relationship through the exit RPC after blocking Top'
);
select extensions.is(
 (select status from public.relationships where id='69100000-0000-4000-8000-000000000001'),
 'ended',
 'relationship ends while Skammekrog and chat silence are active'
);

select extensions.ok(
 (select ended_at is not null from public.relationships
  where id='69100000-0000-4000-8000-000000000001'),
 'ending the relationship records the exit timestamp'
);

select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000003',true);
select extensions.throws_ok(
 $query$select public.end_relationship('69100000-0000-4000-8000-000000000001')$query$,
 'P0001',
 'Relationship not found',
 'a non-participant cannot end another users relationship'
);


-- Separate paused relationships verify that either role can exit after a block.
-- The first scenario has Top pause the relationship; the other participant blocks,
-- then Top must still be able to leave.
reset role;
insert into auth.users (
 id,aud,role,email,encrypted_password,email_confirmed_at,
 raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values ('68100000-0000-4000-8000-000000000004','authenticated','authenticated','exit-sub-second@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());
insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('68100000-0000-4000-8000-000000000003','test-fixture','verified',now()),
 ('68100000-0000-4000-8000-000000000004','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('68100000-0000-4000-8000-000000000003','sensitive_profile','exit-safety-v1'),
 ('68100000-0000-4000-8000-000000000004','sensitive_profile','exit-safety-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('68100000-0000-4000-8000-000000000003','exit_safety_outsider','Exit Safety Other','dominant',true),
 ('68100000-0000-4000-8000-000000000004','exit_safety_sub_second','Exit Safety Second Sub','slave',true);
insert into public.likes(sender_id,recipient_id)
values
 ('68100000-0000-4000-8000-000000000003','68100000-0000-4000-8000-000000000004'),
 ('68100000-0000-4000-8000-000000000004','68100000-0000-4000-8000-000000000003');

set local role authenticated;
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values (
 '69100000-0000-4000-8000-000000000002',
 '68100000-0000-4000-8000-000000000001',
 '68100000-0000-4000-8000-000000000003',
 'pending','dominant','slave'
);
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000003',true);
update public.relationships set status='active'
where id='69100000-0000-4000-8000-000000000002';
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000001',true);
update public.relationships set status='paused'
where id='69100000-0000-4000-8000-000000000002';
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000003',true);
insert into public.blocks(blocker_id,blocked_id)
values ('68100000-0000-4000-8000-000000000003','68100000-0000-4000-8000-000000000001');
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.end_relationship('69100000-0000-4000-8000-000000000002'),
 'ended',
 'Top can end a paused relationship after the other participant blocks Top'
);
select extensions.is(
 (select status from public.relationships where id='69100000-0000-4000-8000-000000000002'),
 'ended',
 'the paused relationship is ended by Top despite the block'
);

-- The second scenario uses a fresh, fully consented participant with no
-- pre-existing block: Top pauses, then Sub/Slave blocks Top and independently exits.
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000003',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values (
 '69100000-0000-4000-8000-000000000003',
 '68100000-0000-4000-8000-000000000003',
 '68100000-0000-4000-8000-000000000004',
 'pending','dominant','slave'
);
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000004',true);
update public.relationships set status='active'
where id='69100000-0000-4000-8000-000000000003';
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000003',true);
update public.relationships set status='paused'
where id='69100000-0000-4000-8000-000000000003';
select set_config('request.jwt.claim.sub','68100000-0000-4000-8000-000000000004',true);
insert into public.blocks(blocker_id,blocked_id)
values ('68100000-0000-4000-8000-000000000004','68100000-0000-4000-8000-000000000003');
select extensions.is(
 public.end_relationship('69100000-0000-4000-8000-000000000003'),
 'ended',
 'Sub/Slave can end a paused relationship after blocking the other participant'
);
select extensions.is(
 (select status from public.relationships where id='69100000-0000-4000-8000-000000000003'),
 'ended',
 'the second paused relationship is ended by Sub/Slave despite the block'
);

reset role;
select * from extensions.finish();
rollback;
