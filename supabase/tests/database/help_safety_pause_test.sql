begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(18);

select extensions.ok(
  not has_column_privilege('authenticated','public.relationships','safety_pause_by','UPDATE')
  and not has_column_privilege('authenticated','public.relationships','safety_pause_resume_requested_by','UPDATE'),
  'clients cannot directly write Help safety-pause authority metadata'
);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('94100000-0000-4000-8000-000000000001','authenticated','authenticated','help-pause-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('94100000-0000-4000-8000-000000000002','authenticated','authenticated','help-pause-sub@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('94100000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('94100000-0000-4000-8000-000000000002','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('94100000-0000-4000-8000-000000000001','sensitive_profile','help-safety-pause-v1'),
 ('94100000-0000-4000-8000-000000000002','sensitive_profile','help-safety-pause-v1');

insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('94100000-0000-4000-8000-000000000001','help_pause_top','Help Pause Top','dominant',true),
 ('94100000-0000-4000-8000-000000000002','help_pause_sub','Help Pause Sub','slave',true);

insert into public.likes(sender_id,recipient_id)
values
 ('94100000-0000-4000-8000-000000000001','94100000-0000-4000-8000-000000000002'),
 ('94100000-0000-4000-8000-000000000002','94100000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','94100000-0000-4000-8000-000000000001',true);
insert into public.relationships(
 id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role
) values (
 '95100000-0000-4000-8000-000000000001',
 '94100000-0000-4000-8000-000000000001',
 '94100000-0000-4000-8000-000000000002',
 'pending','dominant','slave'
);

select set_config('request.jwt.claim.sub','94100000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='95100000-0000-4000-8000-000000000001';

-- Fixed-role Sub/Slave can initiate the independent safety pause through Help.
select extensions.is(
 public.activate_relationship_safety_pause('95100000-0000-4000-8000-000000000001'),
 'paused','Sub/Slave can activate the independent Help safety pause'
);
select extensions.is(
 (select status from public.relationships where id='95100000-0000-4000-8000-000000000001'),
 'paused','safety pause immediately changes the relationship to paused'
);
select extensions.is(
 (select safety_pause_by from public.relationships where id='95100000-0000-4000-8000-000000000001'),
 '94100000-0000-4000-8000-000000000002'::uuid,'the safety-pause initiator is recorded'
);

-- Ordinary direct resume remains forbidden until the other participant asks
-- for resumption and the initiator explicitly confirms it.
select set_config('request.jwt.claim.sub','94100000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $q$update public.relationships set status='active' where id='95100000-0000-4000-8000-000000000001'$q$,
 'P0001',
 'A safety pause can only end after the other participant confirms resumption',
 'Top cannot unilaterally resume a safety-paused relationship'
);
select extensions.is(
 public.request_relationship_safety_resume('95100000-0000-4000-8000-000000000001'),
 'awaiting_other_participant','one participant can request resumption'
);
select extensions.is(
 public.cancel_relationship_safety_resume_request('95100000-0000-4000-8000-000000000001'),
 'cancelled','the requester can withdraw their own resumption request'
);
select extensions.is(
 (select safety_pause_resume_requested_by from public.relationships where id='95100000-0000-4000-8000-000000000001'),
 null::uuid,'withdrawing the request leaves the safety pause active without a pending approval'
);
select public.request_relationship_safety_resume('95100000-0000-4000-8000-000000000001');
select extensions.throws_ok(
 $q$select public.confirm_relationship_safety_resume('95100000-0000-4000-8000-000000000001')$q$,
 'P0001',
 'The other participant must request resumption first',
 'the requester cannot approve their own resumption request'
);

select set_config('request.jwt.claim.sub','94100000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.confirm_relationship_safety_resume('95100000-0000-4000-8000-000000000001'),
 'active','the other participant can explicitly confirm resumption'
);
select extensions.is(
 (select status from public.relationships where id='95100000-0000-4000-8000-000000000001'),
 'active','mutual confirmation restores the active relationship'
);
select extensions.is(
 (select safety_pause_by from public.relationships where id='95100000-0000-4000-8000-000000000001'),
 null::uuid,'resuming clears the active safety-pause marker'
);

-- Either participant can initiate the Help pause. Independent safety
-- actions must remain usable while it is active, including for the fixed-role
-- Sub/Slave participant. Blocking/consent withdrawal must not remove exit.
select set_config('request.jwt.claim.sub','94100000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.activate_relationship_safety_pause('95100000-0000-4000-8000-000000000001'),
 'paused','Top can also activate the independent Help safety pause'
);

select set_config('request.jwt.claim.sub','94100000-0000-4000-8000-000000000002',true);
insert into public.reports(reporter_id,reported_user_id,category,details,status)
values (
 '94100000-0000-4000-8000-000000000002',
 '94100000-0000-4000-8000-000000000001',
 'other','Safety report submitted while the relationship is paused.','received'
);
select extensions.is(
 (select count(*)::integer from public.reports
  where reporter_id='94100000-0000-4000-8000-000000000002'
    and reported_user_id='94100000-0000-4000-8000-000000000001'
    and details='Safety report submitted while the relationship is paused.'),
 1,'Sub/Slave can report the other participant during a safety pause'
);

insert into public.blocks(blocker_id,blocked_id)
values ('94100000-0000-4000-8000-000000000002','94100000-0000-4000-8000-000000000001');
select extensions.is(
 (select count(*)::integer from public.blocks
  where blocker_id='94100000-0000-4000-8000-000000000002'
    and blocked_id='94100000-0000-4000-8000-000000000001'),
 1,'Sub/Slave can block the other participant during a safety pause'
);

update public.profile_consents
set withdrawn_at=now()
where user_id='94100000-0000-4000-8000-000000000002'
  and purpose='sensitive_profile' and withdrawn_at is null;
select extensions.is(
 (select count(*)::integer from public.profile_consents
  where user_id='94100000-0000-4000-8000-000000000002'
    and purpose='sensitive_profile' and withdrawn_at is not null),
 1,'Sub/Slave can withdraw profile consent during a safety pause'
);
select extensions.is(
 (select status from public.relationships where id='95100000-0000-4000-8000-000000000001'),
 'paused','reporting, blocking and consent withdrawal do not silently resume the safety-paused relationship'
);

update public.relationships set status='ended'
where id='95100000-0000-4000-8000-000000000001';

reset role;
select extensions.is(
 (select status from public.relationships where id='95100000-0000-4000-8000-000000000001'),
 'ended','either participant can still end a safety-paused relationship after blocking and consent withdrawal'
);

select * from extensions.finish();
rollback;
