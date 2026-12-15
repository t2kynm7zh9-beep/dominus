begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(3);

insert into auth.users (
 id,aud,role,email,encrypted_password,email_confirmed_at,
 raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('91000000-0000-4000-8000-000000000001','authenticated','authenticated','safe-decline-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('91000000-0000-4000-8000-000000000002','authenticated','authenticated','safe-decline-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('91000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('91000000-0000-4000-8000-000000000002','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('91000000-0000-4000-8000-000000000001','sensitive_profile','safe-decline-v1'),
 ('91000000-0000-4000-8000-000000000002','sensitive_profile','safe-decline-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('91000000-0000-4000-8000-000000000001','safe_decline_a','Safe Decline A','dominant',true),
 ('91000000-0000-4000-8000-000000000002','safe_decline_b','Safe Decline B','slave',true);
insert into public.likes(sender_id,recipient_id)
values
 ('91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000002'),
 ('91000000-0000-4000-8000-000000000002','91000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);
insert into public.relationships(
 id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role
) values (
 '92000000-0000-4000-8000-000000000001',
 '91000000-0000-4000-8000-000000000001',
 '91000000-0000-4000-8000-000000000002',
 'pending','dominant','slave'
);
select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='92000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);
insert into public.relationship_rulesets(
 id,relationship_id,version,created_by,assigned_to,title,answers,document,status,
 mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules
) values
 (
 '93000000-0000-4000-8000-000000000001',
 '92000000-0000-4000-8000-000000000001',1,
 '91000000-0000-4000-8000-000000000001',
 '91000000-0000-4000-8000-000000000002',
 'Ruleset safe decline',
 '{"purpose":"Purpose","communication":"Communication","expectations":"Expectations","boundaries":"Boundaries","routines":"Routines","responsibilities":"Responsibilities","privacy":"Privacy","checkins":"Check-ins","review":"Review","stop_signal":"Stop"}'::jsonb,
 'DOMINUS safe-decline test ruleset document. This fixture is long enough to satisfy document validation and is not a real agreement.',
 'draft','remote','{}'::jsonb,false,
 '{"remote_first_message":"A mutually agreed greeting"}'::jsonb,
 '[{"id":"remote_first_message","category":"Greeting","label":"Remote greeting","value":"A mutually agreed greeting","scope":"remote"}]'::jsonb
 ),
 (
 '93000000-0000-4000-8000-000000000002',
 '92000000-0000-4000-8000-000000000001',2,
 '91000000-0000-4000-8000-000000000001',
 '91000000-0000-4000-8000-000000000002',
 'Ruleset acceptance must remain blocked',
 '{"purpose":"Purpose","communication":"Communication","expectations":"Expectations","boundaries":"Boundaries","routines":"Routines","responsibilities":"Responsibilities","privacy":"Privacy","checkins":"Check-ins","review":"Review","stop_signal":"Stop"}'::jsonb,
 'DOMINUS safe-decline test ruleset document. This fixture is long enough to satisfy document validation and is not a real agreement.',
 'draft','remote','{}'::jsonb,false,
 '{"remote_first_message":"A mutually agreed greeting"}'::jsonb,
 '[{"id":"remote_first_message","category":"Greeting","label":"Remote greeting","value":"A mutually agreed greeting","scope":"remote"}]'::jsonb
);
update public.relationship_rulesets set status='proposed'
where relationship_id='92000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);
insert into public.blocks(blocker_id,blocked_id)
values ('91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000002');

select set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.respond_relationship_ruleset('93000000-0000-4000-8000-000000000001','declined'),
 'declined',
 'assigned recipient can safely decline a pending ruleset after the other participant blocks them'
);
select extensions.throws_ok(
 $$select public.respond_relationship_ruleset('93000000-0000-4000-8000-000000000002','accepted')$$,
 'P0001',
 'An active relationship with current age assurance for both participants is required',
 'block still prevents accepting a pending ruleset'
);

reset role;
select extensions.is(
 (select status from public.relationship_rulesets where id='93000000-0000-4000-8000-000000000001'),
 'declined',
 'safe refusal is persisted as a terminal declined state'
);
select * from extensions.finish();
rollback;
