begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(74);

create function pg_temp.try_update_top_control_settings() returns integer
language plpgsql
as $test$
declare affected integer:=0;
begin
  update public.relationship_rulesets
    set control_settings=jsonb_set(control_settings,'{points,enabled}','false'::jsonb)
    where relationship_id='67000000-0000-4000-8000-000000000001' and version=1;
  get diagnostics affected = row_count;
  return affected;
exception when insufficient_privilege or raise_exception then
  return 0;
end;
$test$;

-- The hardened postgres default no longer grants PUBLIC EXECUTE to new functions.
-- This test-only helper is deliberately callable by the authenticated test role.
grant execute on function pg_temp.try_update_top_control_settings() to authenticated;

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('66000000-0000-4000-8000-000000000001','authenticated','authenticated','points-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('66000000-0000-4000-8000-000000000002','authenticated','authenticated','points-sub@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('66000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('66000000-0000-4000-8000-000000000002','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('66000000-0000-4000-8000-000000000001','sensitive_profile','points-ask-v1'),
 ('66000000-0000-4000-8000-000000000002','sensitive_profile','points-ask-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('66000000-0000-4000-8000-000000000001','points_top','Top','dominant',true),
 ('66000000-0000-4000-8000-000000000002','points_sub','Sub','slave',true);
insert into public.likes(sender_id,recipient_id)
values
 ('66000000-0000-4000-8000-000000000001','66000000-0000-4000-8000-000000000002'),
 ('66000000-0000-4000-8000-000000000002','66000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('67000000-0000-4000-8000-000000000001',
 '66000000-0000-4000-8000-000000000001','66000000-0000-4000-8000-000000000002',
 'pending','dominant','slave');

select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='67000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
insert into public.relationship_rulesets(
 relationship_id,version,created_by,assigned_to,title,answers,document,status,
 mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules,control_settings
) values (
 '67000000-0000-4000-8000-000000000001',1,
 '66000000-0000-4000-8000-000000000001','66000000-0000-4000-8000-000000000002',
 'Points and ask controls',
 '{"purpose":"Purpose","communication":"Communication","expectations":"Expectations","boundaries":"Boundaries","routines":"Routines","responsibilities":"Responsibilities","privacy":"Privacy","checkins":"Check-ins","review":"Review","stop_signal":"Stop"}'::jsonb,
 'DOMINUS test ruleset document with enough text to satisfy the existing minimum length requirement. It records a consensual test configuration.',
 'draft','remote','{}'::jsonb,false,'{}'::jsonb,'[{"id":"communication-1","category":"communication","label":"Aftalt kommunikation","value":"Vi bruger klare aftaler og spørger ved tvivl.","scope":"remote"}]'::jsonb,
 '{
   "points":{"enabled":true,"reset_period":"day","timezone":"Europe/Copenhagen","punishment_threshold":-10,"reward_threshold":100,"punishments":["skammekrog","write_list","extra_roulette","lower_message_limit","hide_online","lock_gallery","apology_letter","recovery_task"],"rewards":["extra_messages","gallery_access_offer","special_task"]},
   "ask_permission":{"enabled":true,"request_expiry_hours":24,"cooldown_minutes":15}
 }'::jsonb
);
update public.relationship_rulesets set status='proposed'
where relationship_id='67000000-0000-4000-8000-000000000001' and version=1;

select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.respond_relationship_ruleset(
   (select id from public.relationship_rulesets where relationship_id='67000000-0000-4000-8000-000000000001'),
   'accepted'
 ),
 'accepted',
 'the Sub explicitly accepts the ruleset before control settings become active'
);

select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (public.get_relationship_control_settings('67000000-0000-4000-8000-000000000001')#>>'{ask_permission,enabled}')::boolean,
 true,
 'accepted permission-to-ask setting is visible to Top'
);
select extensions.is(
 (public.get_relationship_points_state('67000000-0000-4000-8000-000000000001')->>'enabled')::boolean,
 true,
 'accepted point system is enabled'
);
select extensions.is(
 public.add_relationship_points('67000000-0000-4000-8000-000000000001',-10,'Aftalt pointbegrundelse')->>'balance',
 '-10',
 'Top can append a reasoned point deduction'
);
select extensions.is(
 (select count(*)::integer from public.relationship_point_threshold_events
  where relationship_id='67000000-0000-4000-8000-000000000001' and threshold_kind='punishment'),
 1,
 'crossing the punishment threshold creates one event'
);
select extensions.is(
 (select count(*)::integer from public.notifications
  where relationship_id='67000000-0000-4000-8000-000000000001' and event_type='points_threshold'),
 1,
 'Top receives one threshold notification'
);
select extensions.throws_ok(
 $$select public.add_relationship_points('67000000-0000-4000-8000-000000000001',1,'')$$,
 'P0001',null,
 'point changes require a non-empty reason'
);
select extensions.is(
 public.add_relationship_points('67000000-0000-4000-8000-000000000001',20,'Korrigerende ny post')->>'balance',
 '10',
 'point corrections are recorded as a new entry rather than editing history'
);
select extensions.is(
 public.add_relationship_points('67000000-0000-4000-8000-000000000001',-20,'Ny begrundet regulering')->>'balance',
 '-10',
 'crossing the same threshold again in the same period does not create another event'
);
select extensions.is(
 (select count(*)::integer from public.relationship_point_threshold_events
  where relationship_id='67000000-0000-4000-8000-000000000001' and threshold_kind='punishment'),
 1,
 'each threshold is notified at most once in a reset period'
);
select extensions.throws_ok(
 $q$update public.relationship_point_entries set reason='Edited history'
   where relationship_id='67000000-0000-4000-8000-000000000001'$q$,
 '42501',null,
 'Top cannot edit an existing point entry'
);
select extensions.throws_ok(
 $q$delete from public.relationship_point_entries
   where relationship_id='67000000-0000-4000-8000-000000000001'$q$,
 '42501',null,
 'Top cannot delete point history'
);

select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::integer from public.notifications
  where relationship_id='67000000-0000-4000-8000-000000000001' and event_type='points_threshold'),
 1,
 'the Sub receives one separate neutral threshold notification'
);
select extensions.is(
 (select count(*)::integer from public.relationship_point_entries
  where relationship_id='67000000-0000-4000-8000-000000000001'),
 3,
 'the Sub can read the complete point history'
);
select extensions.throws_ok(
 $$select public.add_relationship_points('67000000-0000-4000-8000-000000000001',5,'Unauthorized')$$,
 'P0001','Only Top may award or deduct points',
 'the Sub cannot add or deduct points through the RPC'
);
select extensions.throws_ok(
 $$insert into public.relationship_point_entries(relationship_id,actor_id,subject_id,delta,reason,period_key)
   values('67000000-0000-4000-8000-000000000001','66000000-0000-4000-8000-000000000002','66000000-0000-4000-8000-000000000002',5,'Direct insert','test')$$,
 '42501',null,
 'the Sub cannot insert point ledger rows directly'
);
select extensions.is(pg_temp.try_update_top_control_settings(),0,
 'RLS or the database trigger prevents the Sub from changing Top control settings');

select extensions.ok(
 public.request_permission_to_ask(
   (select id from public.chat_conversations where relationship_id='67000000-0000-4000-8000-000000000001' and status='active')
 ) is not null,
 'the Sub can create one permission-to-ask request'
);
select extensions.throws_ok(
 $$select public.request_permission_to_ask((select id from public.chat_conversations where relationship_id='67000000-0000-4000-8000-000000000001' and status='active'))$$,
 'P0001','An ask request is already pending',
 'a second open request is rejected'
);
select extensions.throws_ok(
 $$insert into public.chat_messages(conversation_id,sender_id,body)
   select id,'66000000-0000-4000-8000-000000000002','Fri tekst uden tilladelse'
   from public.chat_conversations where relationship_id='67000000-0000-4000-8000-000000000001' and status='active'$$,
 'P0001','Anmod om tilladelse til at spørge, før du sender fri tekst',
 'the database chat trigger blocks Sub free text while ask mode is active'
);

select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.respond_permission_to_ask(
   (select id from public.relationship_ask_requests where relationship_id='67000000-0000-4000-8000-000000000001' and status='pending'),
   'allow','single_message',1,null
 ),
 'allowed',
 'Top can grant exactly one message'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
insert into public.chat_messages(conversation_id,sender_id,body)
select id,'66000000-0000-4000-8000-000000000002','Besked med engangstilladelse'
from public.chat_conversations where relationship_id='67000000-0000-4000-8000-000000000001' and status='active';
select extensions.is(
 (select status from public.relationship_ask_requests where relationship_id='67000000-0000-4000-8000-000000000001'),
 'consumed',
 'single-message permission is consumed by exactly one successful chat message'
);
select extensions.throws_ok(
 $$insert into public.chat_messages(conversation_id,sender_id,body)
   select id,'66000000-0000-4000-8000-000000000002','Anden fri besked'
   from public.chat_conversations where relationship_id='67000000-0000-4000-8000-000000000001' and status='active'$$,
 'P0001','Anmod om tilladelse til at spørge, før du sender fri tekst',
 'a consumed one-message grant cannot be reused'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::integer from public.notifications
  where relationship_id='67000000-0000-4000-8000-000000000001' and event_type='ask_permission_request'),
 1,
 'one ask request creates exactly one notification for Top'
);

reset role;
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
insert into public.relationship_ask_requests(relationship_id,conversation_id,requester_id,expires_at)
select '67000000-0000-4000-8000-000000000001',id,'66000000-0000-4000-8000-000000000002',clock_timestamp()+interval '24 hours'
from public.chat_conversations where relationship_id='67000000-0000-4000-8000-000000000001' and status='active';
set local role authenticated;
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.respond_permission_to_ask(
   (select id from public.relationship_ask_requests where relationship_id='67000000-0000-4000-8000-000000000001' and status='pending'),
   'allow','time_window',15,null
 ),
 'allowed',
 'Top can grant the selected 15-minute message window'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $q$select public.request_permission_to_ask((select id from public.chat_conversations where relationship_id='67000000-0000-4000-8000-000000000001' and status='active'))$q$,
 'P0001','An ask permission is already active',
 'a second request cannot overlap an active time-window grant'
);
insert into public.chat_messages(conversation_id,sender_id,body)
select id,'66000000-0000-4000-8000-000000000002','Første besked i tidsvinduet'
from public.chat_conversations where relationship_id='67000000-0000-4000-8000-000000000001' and status='active';
insert into public.chat_messages(conversation_id,sender_id,body)
select id,'66000000-0000-4000-8000-000000000002','Anden besked i tidsvinduet'
from public.chat_conversations where relationship_id='67000000-0000-4000-8000-000000000001' and status='active';
select extensions.is(
 (select status from public.relationship_ask_requests where relationship_id='67000000-0000-4000-8000-000000000001' and status='allowed'),
 'allowed',
 'a time-window grant permits multiple messages without being consumed'
);
select extensions.ok(
 (select grant_expires_at>clock_timestamp() and grant_expires_at<=clock_timestamp()+interval '15 minutes'
  from public.relationship_ask_requests where relationship_id='67000000-0000-4000-8000-000000000001' and status='allowed'),
 'the permission window expires at the duration selected by Top'
);

select extensions.throws_ok(
 $$select public.update_submissive_chat_controls('67000000-0000-4000-8000-000000000001',2::smallint)$$,
 'P0001',null,
 'the Sub cannot change the existing message limit'
);
select extensions.throws_ok(
 $$select public.set_submissive_chat_silence('67000000-0000-4000-8000-000000000001',5)$$,
 'P0001',null,
 'the Sub cannot change the existing Skammekrog control'
);

select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
select extensions.ok(
 public.apply_relationship_point_action('67000000-0000-4000-8000-000000000001','punishment','skammekrog','Aftalt begrundelse',1440,'{}'::jsonb) is not null,
 'Top can apply a catalogue punishment with a maximum 24-hour Skammekrog'
);
select extensions.throws_ok(
 $q$select public.apply_relationship_point_action('67000000-0000-4000-8000-000000000001','punishment','skammekrog','Aftalt begrundelse',1441,'{}'::jsonb)$q$,
 'P0001','Skammekrog must be a punishment and cannot exceed 24 hours',
 'Skammekrog cannot exceed 24 hours'
);
select extensions.throws_ok(
 $q$select public.apply_relationship_point_action('67000000-0000-4000-8000-000000000001','punishment','write_list','Aftalt begrundelse',60,'{}'::jsonb)$q$,
 'P0001','This point action is not implemented yet',
 'the database rejects a catalogue punishment until its delivery flow is implemented'
);
select extensions.throws_ok(
 $q$select public.apply_relationship_point_action('67000000-0000-4000-8000-000000000001','reward','special_task','Aftalt begrundelse',60,'{}'::jsonb)$q$,
 'P0001','This point action is not implemented yet',
 'the database rejects a catalogue reward until its delivery flow is implemented'
);
select extensions.ok(
 public.apply_relationship_point_action('67000000-0000-4000-8000-000000000001','punishment','skammekrog','En ekstra aktiv begrundelse',120,'{}'::jsonb) is not null,
 'Top can create a second overlapping Skammekrog action'
);
select extensions.ok(
 public.revoke_relationship_point_action((select id from public.relationship_point_actions
  where relationship_id='67000000-0000-4000-8000-000000000001' and action_code='skammekrog'
  order by created_at desc limit 1)),
 'Top can withdraw the newest overlapping punishment'
);
select extensions.ok(
 (select submissive_silenced_until>clock_timestamp()+interval '23 hours'
  from public.relationships where id='67000000-0000-4000-8000-000000000001'),
 'revoking the newest punishment preserves the older active Skammekrog deadline'
);
select extensions.ok(
 public.revoke_relationship_point_action((select id from public.relationship_point_actions
  where relationship_id='67000000-0000-4000-8000-000000000001' and action_code='skammekrog'
    and revoked_at is null order by created_at limit 1)),
 'Top can withdraw the remaining older punishment'
);
select extensions.is(
 (select submissive_silenced_until from public.relationships where id='67000000-0000-4000-8000-000000000001'),
 null::timestamptz,
 'revoking the final active Skammekrog clears the chat restriction'
);
select extensions.ok(
 public.apply_relationship_point_action('67000000-0000-4000-8000-000000000001','punishment','skammekrog','Ny aktiv begrundelse',60,'{}'::jsonb) is not null,
 'Top can assign a new timed punishment after withdrawing the previous ones'
);

select extensions.ok(
 public.set_relationship_online_visibility('67000000-0000-4000-8000-000000000001',true),
 'Top can opt into online visibility for this relationship'
);
select extensions.ok(
 public.set_my_online_presence(),
 'Top can publish an online heartbeat after opting in'
);
select extensions.ok(
 public.apply_relationship_point_action('67000000-0000-4000-8000-000000000001','punishment','hide_online','Skjult online-status efter aftale',60,'{}'::jsonb) is not null,
 'Top can apply the temporary hide-online consequence to the Sub'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::integer from public.get_online_status(array['66000000-0000-4000-8000-000000000001'::uuid])),
 0,
 'the punished Sub cannot see Top online while hide-online is active'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
select extensions.ok(
 public.revoke_relationship_point_action((select id from public.relationship_point_actions
  where relationship_id='67000000-0000-4000-8000-000000000001' and action_code='hide_online'
  order by created_at desc limit 1)),
 'Top can revoke the hide-online consequence'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
select extensions.is(
 (select count(*)::integer from public.get_online_status(array['66000000-0000-4000-8000-000000000001'::uuid])),
 1,
 'Top online visibility returns after the hide-online consequence is revoked'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
-- Top shares their own gallery, then applies a temporary restriction
-- specifically to the Sub's access to Top's gallery.
select public.set_relationship_gallery_access('67000000-0000-4000-8000-000000000001',true);
select extensions.ok(
 public.apply_relationship_point_action('67000000-0000-4000-8000-000000000001','punishment','lock_gallery','Midlertidig gallerilås efter aftale',60,'{}'::jsonb) is not null,
 'Top can apply a time-limited gallery lock to the Sub access to Top gallery'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.can_view_private_gallery('66000000-0000-4000-8000-000000000001','67000000-0000-4000-8000-000000000001'),
 false,
 'the temporary gallery lock restricts the Sub from viewing Top gallery'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.can_view_private_gallery('66000000-0000-4000-8000-000000000002','67000000-0000-4000-8000-000000000001'),
 true,
 'a gallery lock never prevents the owner from viewing their own gallery'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
select extensions.ok(
 public.revoke_relationship_point_action((select id from public.relationship_point_actions
  where relationship_id='67000000-0000-4000-8000-000000000001' and action_code='lock_gallery'
  order by created_at desc limit 1)),
 'Top can revoke a gallery lock'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.can_view_private_gallery('66000000-0000-4000-8000-000000000001','67000000-0000-4000-8000-000000000001'),
 true,
 'the Sub can view Top gallery again after the temporary lock is revoked'
);

-- Sub retains exit rights but cannot pause a fixed-role relationship.
select extensions.throws_ok(
 $q$update public.relationships set status='paused'
   where id='67000000-0000-4000-8000-000000000001'$q$,
 'P0001','Only the assigned Top or a participant in an undecided relationship may pause it',
 'Sub cannot pause a fixed-role relationship even while control settings are active'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
update public.relationships set status='paused'
where id='67000000-0000-4000-8000-000000000001';
select extensions.is(
 (select status from public.relationships where id='67000000-0000-4000-8000-000000000001'),
 'paused',
 'Top can pause the relationship while point and ask controls are enabled'
);
select extensions.ok(
 (select paused_at is not null and expires_at is null
  from public.relationship_point_actions where relationship_id='67000000-0000-4000-8000-000000000001' and action_code='skammekrog' order by created_at desc limit 1),
 'active point actions freeze while the relationship is paused'
);
select extensions.throws_ok(
 $$select public.add_relationship_points('67000000-0000-4000-8000-000000000001',1,'While paused')$$,
 'P0001','An active, age-verified relationship is required',
 'points cannot change while the relationship is paused'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
update public.relationships set status='active'
where id='67000000-0000-4000-8000-000000000001';
select extensions.ok(
 (select paused_at is null and expires_at>clock_timestamp()
  from public.relationship_point_actions where relationship_id='67000000-0000-4000-8000-000000000001' and action_code='skammekrog' order by created_at desc limit 1),
 'Top resume restores the remaining punishment duration'
);


-- Both participants receive equal ruleset-configuration rights while both are Ubestemt.
-- Move to Ubestemt through the same two-party approval workflow used in the app.
select extensions.ok(
 public.request_relationship_role_change('67000000-0000-4000-8000-000000000001','undefined') is not null,
 'Top can propose a transition to Ubestemt'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.respond_relationship_role_change(
   (select id from public.relationship_role_change_requests
    where relationship_id='67000000-0000-4000-8000-000000000001' and status='pending'),
   'approve'
 ),
 'approved',
 'the other participant explicitly approves the transition to Ubestemt'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
select extensions.lives_ok(
 $q$
 insert into public.relationship_rulesets(
   relationship_id,version,created_by,assigned_to,title,answers,document,status,
   mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules,control_settings
 )
 select relationship_id,2,auth.uid(),'66000000-0000-4000-8000-000000000002'::uuid,'Top proposal while undecided',answers,document,'draft',
   mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules,control_settings
 from public.relationship_rulesets where relationship_id='67000000-0000-4000-8000-000000000001' and version=1
 $q$,
 'the first participant can propose control settings while both roles are Ubestemt'
);
select extensions.is(
 (select count(*)::integer from public.relationship_rulesets
  where relationship_id='67000000-0000-4000-8000-000000000001' and version=2 and created_by='66000000-0000-4000-8000-000000000001'),
 1,
 'the first participant proposal is stored as a separate draft'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
select extensions.lives_ok(
 $q$
 insert into public.relationship_rulesets(
   relationship_id,version,created_by,assigned_to,title,answers,document,status,
   mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules,control_settings
 )
 select relationship_id,3,auth.uid(),'66000000-0000-4000-8000-000000000001'::uuid,'Second proposal while undecided',answers,document,'draft',
   mode,concrete_rules,hide_after_acceptance,questionnaire_answers,structured_rules,control_settings
 from public.relationship_rulesets where relationship_id='67000000-0000-4000-8000-000000000001' and version=1
 $q$,
 'the second participant can also propose control settings while both roles are Ubestemt'
);
select extensions.is(
 (select count(*)::integer from public.relationship_rulesets
  where relationship_id='67000000-0000-4000-8000-000000000001' and version=3 and created_by='66000000-0000-4000-8000-000000000002'),
 1,
 'the second participant proposal is stored as a separate draft'
);

select extensions.lives_ok(
 $q$select public.add_relationship_points('67000000-0000-4000-8000-000000000001',2,'Exploring the other side while undecided')$q$,
 'either Ubestemt participant can award points to the other'
);
select extensions.is(
 (select subject_id from public.relationship_point_entries
  where relationship_id='67000000-0000-4000-8000-000000000001'
  order by created_at desc limit 1),
 '66000000-0000-4000-8000-000000000001'::uuid,
 'points awarded by the second participant belong to the first participant'
);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
select extensions.lives_ok(
 $q$select public.apply_relationship_point_action(
   '67000000-0000-4000-8000-000000000001','punishment','hide_online',
   'Exploring the other side while undecided',60,'{}'::jsonb
 )$q$,
 'either Ubestemt participant can apply an accepted action to the other'
);
select extensions.is(
 (select subject_id from public.relationship_point_actions
  where relationship_id='67000000-0000-4000-8000-000000000001'
  order by created_at desc limit 1),
 '66000000-0000-4000-8000-000000000002'::uuid,
 'the action is assigned to the other Ubestemt participant'
);
select extensions.lives_ok(
 $q$select public.revoke_relationship_point_action((
   select id from public.relationship_point_actions
   where relationship_id='67000000-0000-4000-8000-000000000001'
     and created_by='66000000-0000-4000-8000-000000000001'
   order by created_at desc limit 1
 ))$q$,
 'an Ubestemt participant can revoke their own exploratory punishment/action'
);


-- With the accepted points ruleset still enabled, declining a delivered Roulette
-- task is only a response; it must not write an automatic point deduction.
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000001',true);
select set_config('test.points_decline_session',
 public.create_dominant_roulette_session(
   '67000000-0000-4000-8000-000000000001','challenge','remote'
 )::text,true);
select extensions.ok(
 public.approve_roulette_and_send_task(current_setting('test.points_decline_session')::uuid) is not null,
 'an undecided participant can deliver a Roulette task under the accepted ruleset'
);
select set_config('test.points_before_roulette_decline',
 (select count(*)::text from public.relationship_point_entries
  where relationship_id='67000000-0000-4000-8000-000000000001'),true);
select set_config('request.jwt.claim.sub','66000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.respond_to_dominant_roulette_task(
   current_setting('test.points_decline_session')::uuid,'declined'
 ),
 'declined',
 'the recipient can decline the Roulette task'
);
select extensions.is(
 (select count(*)::text from public.relationship_point_entries
  where relationship_id='67000000-0000-4000-8000-000000000001'),
 current_setting('test.points_before_roulette_decline'),
 'declining Roulette under an accepted points ruleset does not automatically deduct points'
);

-- A durable block must stop both point mutations and hide historical point data.
select extensions.lives_ok(
 $q$insert into public.blocks(blocker_id,blocked_id) values(auth.uid(),'66000000-0000-4000-8000-000000000001')$q$,
 'a participant can independently block the other participant'
);
select extensions.throws_ok(
 $q$select public.add_relationship_points('67000000-0000-4000-8000-000000000001',1,'After block attempt')$q$,
 'P0001','Relationship access is unavailable',
 'point entries cannot be added after a durable relationship block'
);
select extensions.throws_ok(
 $q$select public.apply_relationship_point_action('67000000-0000-4000-8000-000000000001','punishment','hide_online','After block attempt',30,'{}'::jsonb)$q$,
 'P0001','Relationship access is unavailable',
 'point actions cannot be applied after a durable relationship block'
);
select extensions.ok(
 not exists(select 1 from public.relationship_point_entries where relationship_id='67000000-0000-4000-8000-000000000001')
 and not exists(select 1 from public.relationship_point_actions where relationship_id='67000000-0000-4000-8000-000000000001'),
 'both point history and point actions become unreadable after a durable block'
);

reset role;
select * from extensions.finish();
rollback;
