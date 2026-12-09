begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(36);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('81000000-0000-4000-8000-000000000001','authenticated','authenticated','roulette-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('81000000-0000-4000-8000-000000000002','authenticated','authenticated','roulette-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
  ('81000000-0000-4000-8000-000000000003','authenticated','authenticated','roulette-outsider@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('81000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('81000000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('81000000-0000-4000-8000-000000000003','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('81000000-0000-4000-8000-000000000001','sensitive_profile','roulette-lifecycle-v1'),
 ('81000000-0000-4000-8000-000000000002','sensitive_profile','roulette-lifecycle-v1'),
 ('81000000-0000-4000-8000-000000000003','sensitive_profile','roulette-lifecycle-v1');

insert into public.profiles(id,handle,display_name,role,city,is_visible)
values
 ('81000000-0000-4000-8000-000000000001','roulette_dom_test','Roulette Dominant','dominant','Aalborg',true),
 ('81000000-0000-4000-8000-000000000002','roulette_sub_test','Roulette Sub','sub','Aarhus',true),
 ('81000000-0000-4000-8000-000000000003','roulette_neutral_test','Roulette Neutral','other','Odense',true);

insert into public.likes(sender_id,recipient_id)
values
 ('81000000-0000-4000-8000-000000000001','81000000-0000-4000-8000-000000000002'),
 ('81000000-0000-4000-8000-000000000002','81000000-0000-4000-8000-000000000001'),
 ('81000000-0000-4000-8000-000000000001','81000000-0000-4000-8000-000000000003'),
 ('81000000-0000-4000-8000-000000000003','81000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);

insert into public.relationships(id,initiator_id,invitee_id,initiator_relation_role,invitee_relation_role)
values ('82000000-0000-4000-8000-000000000001',
        '81000000-0000-4000-8000-000000000001',
        '81000000-0000-4000-8000-000000000002','dominant','sub');

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='82000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('82000000-0000-4000-8000-000000000002','81000000-0000-4000-8000-000000000001','81000000-0000-4000-8000-000000000003','pending','undefined','undefined');
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
update public.relationships set status='active'
where id='82000000-0000-4000-8000-000000000002';

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::int from public.relationship_rulesets where relationship_id='82000000-0000-4000-8000-000000000001'),
 0,
 'Roulette can be used without creating a DYNAMIC ruleset'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $$select public.create_roulette_session('82000000-0000-4000-8000-000000000001','challenge','remote')$$,
 'P0001',
 'Only the Dominant or an undefined role may start Roulette',
 'Sub role cannot create or spin a new Roulette round'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.ok(
 public.create_roulette_session('82000000-0000-4000-8000-000000000002','challenge','remote') is not null,
 'either verified participant can create a shared remote round'
);
select extensions.is(
 (select status from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000002' and display_mode='shared'),
 'waiting',
 'shared round starts in waiting state'
);
select extensions.is(
 (select session_status from public.mark_roulette_ready((select id from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000002' and display_mode='shared'))),
 'waiting',
 'first participant readiness does not reveal the activity'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select session_status from public.mark_roulette_ready((select id from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000002' and display_mode='shared'))),
 'revealed',
 'second participant readiness reveals the shared activity'
);
select extensions.ok(
 (select completion_criteria is not null from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000002' and display_mode='shared'),
 'revealed shared activity has a concrete completion criterion'
);
select extensions.is(
 public.respond_roulette((select id from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000002' and display_mode='shared'),'accepted'),
 'awaiting_other',
 'first acceptance does not start the activity alone'
);
select extensions.is(
 (select status from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000002' and display_mode='shared'),
 'revealed',
 'activity remains pending until both participants accept'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.respond_roulette((select id from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000002' and display_mode='shared'),'accepted'),
 'accepted',
 'second acceptance activates the shared activity'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select extensions.ok(
 public.stop_roulette_session((select id from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000002' and display_mode='shared')),
 'either participant can stop an accepted shared activity'
);
select extensions.is(
 (select status from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000002' and display_mode='shared'),
 'stopped',
 'stopped shared activity receives a terminal status'
);
select extensions.ok(
 (select completion_criteria is not null and title is not null from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000002' and display_mode='shared'),
 'stopped shared activity retains its result snapshot'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.ok(
 public.create_top_only_roulette_session('82000000-0000-4000-8000-000000000001','challenge') is not null,
 'relationship Dominant can create private physical Roulette despite a Sub profile preference'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $$select public.create_top_only_roulette_session('82000000-0000-4000-8000-000000000001','challenge')$$,
 'P0001',
 'Only the assigned Top or an undecided participant may start private top-only Roulette',
 'profile Dominant cannot start private Roulette when this relationship assigns Sub'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select status from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000001' and display_mode='top_only'),
 'revealed',
 'private physical result starts revealed only to its creator'
);
select extensions.is(
 public.confirm_top_only_roulette_session(
   (select id from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000001' and display_mode='top_only'),
   'accepted'
 ),
 'accepted',
 'Dominant records explicit verbal acceptance before starting the private activity'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select extensions.throws_ok(
 $$select public.stop_active_top_only_roulette_session('82000000-0000-4000-8000-000000000001')$$,
 'P0001',
 'Active relationship not found',
 'unrelated account cannot stop another relationship private activity'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::int from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000001' and display_mode='top_only'),
 0,
 'recipient cannot read the private physical session row'
);
select extensions.ok(
 public.stop_active_top_only_roulette_session('82000000-0000-4000-8000-000000000001'),
 'recipient can stop the private physical activity without seeing its session id'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select status from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000001' and display_mode='top_only'),
 'stopped',
 'private activity stop is stored in the shared audit history'
);
select extensions.ok(
 (select completion_criteria is not null and title is not null from public.roulette_sessions where relationship_id='82000000-0000-4000-8000-000000000001' and display_mode='top_only'),
 'stopped private activity retains its result snapshot'
);


select extensions.throws_ok(
 $fn$select public.create_roulette_session('82000000-0000-4000-8000-000000000002','challenge','invalid')$fn$,
 'P0001',
 'Invalid Roulette category or context',
 'shared Roulette rejects unsupported interaction contexts'
);

select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select set_config('test.in_person_session_id',
 public.create_roulette_session('82000000-0000-4000-8000-000000000002','challenge','in_person')::text, true);
select extensions.ok(
 current_setting('test.in_person_session_id') <> '',
 'participant can create a shared in-person round'
);
select extensions.is(
 (select interaction_mode from public.roulette_sessions
  where id=current_setting('test.in_person_session_id')::uuid),
 'in_person',
 'shared round stores the selected in-person context'
);
select extensions.is(
 (select session_status from public.mark_roulette_ready(
  (select id from public.roulette_sessions
   where id=current_setting('test.in_person_session_id')::uuid))),
 'waiting',
 'in-person round remains hidden after the first readiness response'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select extensions.is(
 (select session_status from public.mark_roulette_ready(
  (select id from public.roulette_sessions
   where relationship_id='82000000-0000-4000-8000-000000000002'
     and display_mode='shared' and status='waiting'
   order by created_at desc limit 1))),
 'revealed',
 'in-person round reveals only after both participants are ready'
);
select extensions.ok(
 (select mode in ('in_person','hybrid') from public.roulette_sessions
  where id=current_setting('test.in_person_session_id')::uuid),
 'in-person shared round only selects a physical or hybrid activity'
);


-- Relationship pause/end must close every in-flight Roulette round.
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
update public.relationships set status='paused'
where id='82000000-0000-4000-8000-000000000002';
select extensions.is(
 (select status from public.roulette_sessions where id=current_setting('test.in_person_session_id')::uuid),
 'cancelled',
 'pausing cancels the exact revealed shared round'
);
select extensions.ok(
 (select resolved_at is not null from public.roulette_sessions where id=current_setting('test.in_person_session_id')::uuid),
 'pausing timestamps the exact revealed shared round'
);

update public.relationships set status='active'
where id='82000000-0000-4000-8000-000000000002';
select set_config('test.waiting_session_id',
 public.create_roulette_session('82000000-0000-4000-8000-000000000002','challenge','remote')::text, true);
select public.mark_roulette_ready(current_setting('test.waiting_session_id')::uuid);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select public.mark_roulette_ready(current_setting('test.waiting_session_id')::uuid);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
update public.relationships set status='paused'
where id='82000000-0000-4000-8000-000000000002';
select extensions.is(
 (select status from public.roulette_sessions where id=current_setting('test.waiting_session_id')::uuid),
 'cancelled',
 'pausing cancels the exact revealed round'
);
select extensions.ok(
 (select resolved_at is not null from public.roulette_sessions where id=current_setting('test.waiting_session_id')::uuid),
 'pausing timestamps the cancelled round'
);

update public.relationships set status='active'
where id='82000000-0000-4000-8000-000000000002';
select set_config('test.accepted_session_id',
 public.create_roulette_session('82000000-0000-4000-8000-000000000002','challenge','remote')::text, true);
select public.mark_roulette_ready(current_setting('test.accepted_session_id')::uuid);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000003',true);
select public.mark_roulette_ready(current_setting('test.accepted_session_id')::uuid);
select extensions.is(
 public.respond_roulette(current_setting('test.accepted_session_id')::uuid,'accepted'),
 'awaiting_other',
 'first participant acceptance is required after resume'
);
select set_config('request.jwt.claim.sub','81000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.respond_roulette(current_setting('test.accepted_session_id')::uuid,'accepted'),
 'accepted',
 'both participants can accept a fresh round after resume'
);
update public.relationships set status='ended'
where id='82000000-0000-4000-8000-000000000002';
select extensions.is(
 (select status from public.roulette_sessions where id=current_setting('test.accepted_session_id')::uuid),
 'stopped',
 'ending a relationship stops its mutually accepted activity'
);
select extensions.ok(
 (select resolved_at is not null from public.roulette_sessions where id=current_setting('test.accepted_session_id')::uuid),
 'ending a relationship timestamps the stopped activity'
);

reset role;
select * from extensions.finish();
rollback;
