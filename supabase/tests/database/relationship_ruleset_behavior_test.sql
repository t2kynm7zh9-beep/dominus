begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(27);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('71000000-0000-4000-8000-000000000001','authenticated','authenticated','ruleset-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('71000000-0000-4000-8000-000000000002','authenticated','authenticated','ruleset-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('71000000-0000-4000-8000-000000000003','authenticated','authenticated','ruleset-c@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('71000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('71000000-0000-4000-8000-000000000002','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('71000000-0000-4000-8000-000000000001','sensitive_profile','ruleset-test-v1'),
 ('71000000-0000-4000-8000-000000000002','sensitive_profile','ruleset-test-v1');

insert into public.profiles(id,handle,display_name,role,city,is_visible)
values
 ('71000000-0000-4000-8000-000000000001','ruleset_dom_test','Ruleset Dominant','dominant','Aalborg',true),
 ('71000000-0000-4000-8000-000000000002','ruleset_sub_test','Ruleset Sub','sub','Aarhus',true);

insert into public.likes(sender_id,recipient_id)
values
 ('71000000-0000-4000-8000-000000000001','71000000-0000-4000-8000-000000000002'),
 ('71000000-0000-4000-8000-000000000002','71000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000001',true);

insert into public.relationships(id,initiator_id,invitee_id,initiator_relation_role,invitee_relation_role)
values ('72000000-0000-4000-8000-000000000001',
        '71000000-0000-4000-8000-000000000001',
        '71000000-0000-4000-8000-000000000002','dominant','sub');

select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='72000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000001',true);
insert into public.relationship_rulesets(
 id,relationship_id,version,created_by,assigned_to,title,answers,document,status,
 proposed_at,mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules
) values (
 '73000000-0000-4000-8000-000000000001',
 '72000000-0000-4000-8000-000000000001',
 1,
 '71000000-0000-4000-8000-000000000001',
 '71000000-0000-4000-8000-000000000002',
 'Physical ruleset test',
 '{
   "purpose":"A mutually agreed test purpose",
   "communication":"Clear and respectful communication",
   "expectations":"No assumed obligations",
   "boundaries":"No activity beyond explicit agreement",
   "routines":"A mutually agreed routine",
   "responsibilities":"Each person owns their own choices",
   "privacy":"Do not share private details",
   "checkins":"Check in before and after",
   "review":"Review together regularly",
   "stop_signal":"Either person can stop immediately"
 }'::jsonb,
 'DOMINUS test ruleset document. This document contains the required details for a valid ruleset and is only a fixture for database behavior tests.',
 'draft',
 null,
 'in_person',
 '{
   "greeting":"A greeting chosen together",
   "form_of_address":"An agreed title",
   "posture":"No required posture",
   "checkin":"A verbal check-in",
   "task_scope":"Only individually accepted activities"
 }'::jsonb,
 true,
 '{"physical_greeting":"Kysser fødder efter udtrykkeligt ja"}'::jsonb,
 '[{"id":"physical_greeting","category":"Hilsen","label":"Hvordan skal Sub/Slave hilse?","value":"Kysser fødder efter udtrykkeligt ja","scope":"in_person"}]'::jsonb
);

update public.relationship_rulesets set status='proposed'
where id='73000000-0000-4000-8000-000000000001';

select extensions.is(
 (select status from public.relationship_rulesets where id='73000000-0000-4000-8000-000000000001'),
 'proposed',
 'author can submit a physical ruleset proposal'
);

select extensions.is(
 (select structured_rules->0->>'scope' from public.relationship_rulesets where id='73000000-0000-4000-8000-000000000001'),
 'in_person',
 'physical questionnaire answers are stored as physical structured rules'
);

select extensions.throws_ok(
 $fn$insert into public.relationship_rulesets(
   relationship_id,version,created_by,assigned_to,title,answers,document,status,
   mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules
 ) values (
   '72000000-0000-4000-8000-000000000001',2,
   '71000000-0000-4000-8000-000000000001',
   '71000000-0000-4000-8000-000000000002',
   'Invalid Remote ruleset',
   '{"purpose":"Purpose","communication":"Communication","expectations":"Expectations","boundaries":"Boundaries","routines":"Routines","responsibilities":"Responsibilities","privacy":"Privacy","checkins":"Check-ins","review":"Review","stop_signal":"Stop"}'::jsonb,
   'DOMINUS invalid fixture document long enough to satisfy the database document length constraint.',
   'draft','remote','{}'::jsonb,false,
   '{"remote_first_message":"Aftalt titel og hilsen"}'::jsonb,
   '[{"id":"remote_first_message","category":"Første hilsen","label":"Remote greeting","value":"Aftalt titel og hilsen","scope":"in_person"}]'::jsonb
 )$fn$,
 'P0001',
 'Invalid structured rule or mismatched ruleset context',
 'database rejects a physical questionnaire rule in a Remote ruleset'
);

select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from public.relationship_rulesets where id='73000000-0000-4000-8000-000000000001'),
 1,
 'recipient can read the proposal before accepting it'
);

select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select count(*)::int from public.relationship_rulesets where id='73000000-0000-4000-8000-000000000001'),
 0,
 'unrelated account cannot read another relationship ruleset'
);

select extensions.ok(
 has_function_privilege('authenticated','public.respond_relationship_ruleset(uuid,text)','execute')
 and not has_function_privilege('anon','public.respond_relationship_ruleset(uuid,text)','execute'),
 'only authenticated users can invoke the ruleset response RPC'
);
select extensions.ok(
 exists (
   select 1 from pg_proc
   where oid='public.respond_relationship_ruleset(uuid,text)'::regprocedure
     and prosecdef
     and coalesce(proconfig,'{}'::text[]) @> array['search_path=""']
 ),
 'ruleset response RPC is security definer with an empty search_path'
);
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000003',true);
select extensions.throws_ok(
 $$select public.respond_relationship_ruleset('73000000-0000-4000-8000-000000000001','accepted')$$,
 'Proposed ruleset not found',
 'unassigned account cannot accept another user’s proposal'
);
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $$select public.respond_relationship_ruleset('73000000-0000-4000-8000-000000000001','invalid')$$,
 'Invalid ruleset response',
 'RPC rejects unsupported response values'
);
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000002',true);
-- Direct PostgREST updates must enforce the same active relationship and age checks.
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000001',true);
update public.relationships set status='paused'
where id='72000000-0000-4000-8000-000000000001';
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $fn$update public.relationship_rulesets set status='accepted'
   where id='73000000-0000-4000-8000-000000000001'$fn$,
 'P0001',
 'Rulesets can only be accepted in an active, age-verified relationship',
 'recipient cannot bypass acceptance checks with a direct table update while paused'
);
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000001',true);
update public.relationships set status='active'
where id='72000000-0000-4000-8000-000000000001';
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000002',true);

select extensions.is(
 public.respond_relationship_ruleset('73000000-0000-4000-8000-000000000001','accepted'),
 'accepted',
 'assigned recipient accepts through the guarded response RPC'
);

select extensions.is(
 (select count(*)::int from public.relationship_rulesets where id='73000000-0000-4000-8000-000000000001'),
 0,
 'recipient cannot read a physical ruleset after agreeing to top-only visibility'
);

select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select status from public.relationship_rulesets where id='73000000-0000-4000-8000-000000000001'),
 'accepted',
 'accepted ruleset state is stored after recipient response'
);
select extensions.throws_ok(
 $ruleset_update$update public.relationship_rulesets
   set structured_rules='[{"id":"tampered","category":"Test","label":"Tampered","value":"Changed after acceptance","scope":"in_person"}]'::jsonb
   where id='73000000-0000-4000-8000-000000000001'$ruleset_update$,
 'P0001',
 'Only the author may edit a draft or requested changes',
 'accepted structured rules cannot be altered after both participants agreed'
);
select extensions.throws_ok(
 $ruleset_identity$update public.relationship_rulesets set mode='remote'
   where id='73000000-0000-4000-8000-000000000001'$ruleset_identity$,
 'P0001',
 'Only the author may edit context and concrete rules before resubmission',
 'a ruleset context cannot be changed after creation'
);
select extensions.is(
 (select count(*)::int from public.relationship_rulesets where id='73000000-0000-4000-8000-000000000001'),
 1,
 'author retains access to the accepted top-only ruleset'
);

-- A revised agreement is a new row; the accepted version is immutable history.
insert into public.relationship_rulesets(
 id,relationship_id,version,created_by,assigned_to,title,answers,document,status,
 proposed_at,mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules
) values (
 '73000000-0000-4000-8000-000000000002',
 '72000000-0000-4000-8000-000000000001',
 2,
 '71000000-0000-4000-8000-000000000001',
 '71000000-0000-4000-8000-000000000002',
 'Physical ruleset version 2',
 '{
   "purpose":"Updated mutually agreed purpose",
   "communication":"Clear and respectful communication",
   "expectations":"No assumed obligations",
   "boundaries":"No activity beyond explicit agreement",
   "routines":"A mutually agreed routine",
   "responsibilities":"Each person owns their own choices",
   "privacy":"Do not share private details",
   "checkins":"Check in before and after",
   "review":"Review together regularly",
   "stop_signal":"Either person can stop immediately"
 }'::jsonb,
 'DOMINUS revised ruleset document. This second version is a separate proposal and does not replace the first accepted version until explicitly accepted by the recipient.',
 'draft',
 null,
 'in_person',
 '{
   "greeting":"A newly proposed greeting",
   "form_of_address":"An agreed title",
   "posture":"No required posture",
   "checkin":"A verbal check-in",
   "task_scope":"Only individually accepted activities"
 }'::jsonb,
 false,
 '{"physical_greeting":"En ny hilsen aftales først"}'::jsonb,
 '[{"id":"physical_greeting","category":"Hilsen","label":"Hvordan skal Sub/Slave hilse?","value":"En ny hilsen aftales først","scope":"in_person"}]'::jsonb
);

select extensions.is(
 (select status from public.relationship_rulesets where id='73000000-0000-4000-8000-000000000001'),
 'accepted',
 'creating a revised version does not change the previous accepted agreement'
);
select extensions.is(
 (select status from public.relationship_rulesets where id='73000000-0000-4000-8000-000000000002'),
 'draft',
 'revised ruleset starts as a separate draft awaiting proposal'
);
update public.relationship_rulesets set status='proposed'
where id='73000000-0000-4000-8000-000000000002';
select extensions.is(
 (select status from public.relationship_rulesets where id='73000000-0000-4000-8000-000000000002'),
 'proposed',
 'author can submit the revised version without overwriting accepted history'
);


-- Both undecided participants have the same ruleset authoring capability as the Top.
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000001',true);
select set_config('test.ruleset_role_change',
 public.request_relationship_role_change('72000000-0000-4000-8000-000000000001','undefined')::text,true);
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000002',true);
select public.respond_relationship_role_change(current_setting('test.ruleset_role_change')::uuid,'approve');
insert into public.relationship_rulesets(
 relationship_id,version,created_by,assigned_to,title,answers,document,status,
 mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules
) values (
 '72000000-0000-4000-8000-000000000001',3,
 '71000000-0000-4000-8000-000000000002',
 '71000000-0000-4000-8000-000000000001',
 'Undecided ruleset',
 '{"purpose":"Purpose","communication":"Communication","expectations":"Expectations","boundaries":"Boundaries","routines":"Routines","responsibilities":"Responsibilities","privacy":"Privacy","checkins":"Check-ins","review":"Review","stop_signal":"Stop"}'::jsonb,
 'DOMINUS undecided ruleset test document. A mutual draft which is only active after the other participant accepts.',
 'draft','remote','{}'::jsonb,false,
 '{"remote_first_message":"Aftalt hilsen"}'::jsonb,
 '[{"id":"remote_first_message","category":"Første hilsen","label":"Remote greeting","value":"Aftalt hilsen","scope":"remote"}]'::jsonb
);
select extensions.is(
 (select status from public.relationship_rulesets
  where relationship_id='72000000-0000-4000-8000-000000000001'
    and title='Undecided ruleset'),
 'draft',
 'an undecided participant can create a ruleset for the other participant to review'
);
insert into public.relationship_rulesets(
 relationship_id,version,created_by,assigned_to,title,answers,document,status,
 mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules
) values (
 '72000000-0000-4000-8000-000000000001',4,
 '71000000-0000-4000-8000-000000000002',
 '71000000-0000-4000-8000-000000000001',
 'Undecided proposed ruleset',
 '{"purpose":"Purpose","communication":"Communication","expectations":"Expectations","boundaries":"Boundaries","routines":"Routines","responsibilities":"Responsibilities","privacy":"Privacy","checkins":"Check-ins","review":"Review","stop_signal":"Stop"}'::jsonb,
 'DOMINUS undecided proposal test document. A proposal created before the participants finalize their roles.',
 'draft','remote','{}'::jsonb,false,
 '{"remote_first_message":"Aftalt hilsen"}'::jsonb,
 '[{"id":"remote_first_message","category":"Første hilsen","label":"Remote greeting","value":"Aftalt hilsen","scope":"remote"}]'::jsonb
);
update public.relationship_rulesets set status='proposed'
where relationship_id='72000000-0000-4000-8000-000000000001' and title='Undecided proposed ruleset';

-- A draft created while both participants are undecided must not preserve
-- Top-level authoring rights if its author later becomes the Sub/Slave.
select set_config('test.ruleset_role_change_from_undecided',
 public.request_relationship_role_change('72000000-0000-4000-8000-000000000001','sub')::text,true);
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000001',true);
select public.respond_relationship_role_change(current_setting('test.ruleset_role_change_from_undecided')::uuid,'approve');
select extensions.throws_ok(
 $fn$update public.relationship_rulesets set status='accepted'
   where relationship_id='72000000-0000-4000-8000-000000000001' and title='Undecided proposed ruleset'$fn$,
 'P0001',
 'Ruleset authority changed: only the assigned Top or a participant in an undecided relationship may author or approve it',
 'the new Top cannot accept a stale proposal authored by the participant who became Sub/Slave'
);
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $fn$update public.relationship_rulesets set title='Uautoriseret redigering'
   where relationship_id='72000000-0000-4000-8000-000000000001' and title='Undecided ruleset'$fn$,
 'P0001',
 'Ruleset authority changed: only the assigned Top or a participant in an undecided relationship may author or approve it',
 'an undecided author who becomes Sub/Slave cannot keep editing the draft'
);
select extensions.throws_ok(
 $fn$update public.relationship_rulesets set status='proposed'
   where relationship_id='72000000-0000-4000-8000-000000000001' and title='Undecided ruleset'$fn$,
 'P0001',
 'Ruleset authority changed: only the assigned Top or a participant in an undecided relationship may author or approve it',
 'an undecided author who becomes Sub/Slave cannot submit the stale draft'
);
update public.relationship_rulesets set status='withdrawn'
where relationship_id='72000000-0000-4000-8000-000000000001' and title='Undecided ruleset';
select extensions.is(
 (select status from public.relationship_rulesets
  where relationship_id='72000000-0000-4000-8000-000000000001' and title='Undecided ruleset'),
 'withdrawn',
 'the former author can still withdraw a stale draft after roles are assigned'
);

-- Return to the undecided phase and verify the other participant can also
-- author, submit, and receive acceptance of a ruleset.
select set_config('test.ruleset_role_change_back',
 public.request_relationship_role_change('72000000-0000-4000-8000-000000000001','undefined')::text,true);
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000001',true);
select public.respond_relationship_role_change(current_setting('test.ruleset_role_change_back')::uuid,'approve');

insert into public.relationship_rulesets(
 relationship_id,version,created_by,assigned_to,title,answers,document,status,
 mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules
) values (
 '72000000-0000-4000-8000-000000000001',5,
 '71000000-0000-4000-8000-000000000001',
 '71000000-0000-4000-8000-000000000002',
 'Second participant undecided ruleset',
 '{"purpose":"Purpose","communication":"Communication","expectations":"Expectations","boundaries":"Boundaries","routines":"Routines","responsibilities":"Responsibilities","privacy":"Privacy","checkins":"Check-ins","review":"Review","stop_signal":"Stop"}'::jsonb,
 'DOMINUS second undecided ruleset test document. A mutual draft which is only active after the other participant accepts.',
 'draft','remote','{}'::jsonb,false,
 '{"remote_first_message":"Aftalt hilsen"}'::jsonb,
 '[{"id":"remote_first_message","category":"Første hilsen","label":"Remote greeting","value":"Aftalt hilsen","scope":"remote"}]'::jsonb
);
select extensions.is(
 (select status from public.relationship_rulesets
  where relationship_id='72000000-0000-4000-8000-000000000001'
    and title='Second participant undecided ruleset'),
 'draft',
 'the other undecided participant can also author a ruleset'
);
update public.relationship_rulesets set status='proposed'
where relationship_id='72000000-0000-4000-8000-000000000001'
  and title='Second participant undecided ruleset';
select extensions.is(
 (select status from public.relationship_rulesets
  where relationship_id='72000000-0000-4000-8000-000000000001'
    and title='Second participant undecided ruleset'),
 'proposed',
 'the other undecided participant can submit their ruleset proposal'
);
select set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.respond_relationship_ruleset((
   select id from public.relationship_rulesets
   where relationship_id='72000000-0000-4000-8000-000000000001'
     and title='Second participant undecided ruleset'
 ),'accepted'),
 'accepted',
 'the other undecided participant can accept the proposal as its recipient'
);

reset role;
select * from extensions.finish();
rollback;
