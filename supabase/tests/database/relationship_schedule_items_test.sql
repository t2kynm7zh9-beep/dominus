begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(28);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('90000000-0000-4000-8000-000000000001','authenticated','authenticated','schedule-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('90000000-0000-4000-8000-000000000002','authenticated','authenticated','schedule-slave@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('90000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('90000000-0000-4000-8000-000000000002','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('90000000-0000-4000-8000-000000000001','sensitive_profile','schedule-test-v1'),
 ('90000000-0000-4000-8000-000000000002','sensitive_profile','schedule-test-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('90000000-0000-4000-8000-000000000001','schedule_top','Schedule Top','dominant',true),
 ('90000000-0000-4000-8000-000000000002','schedule_slave','Schedule Slave','slave',true);
insert into public.likes(sender_id,recipient_id)
values
 ('90000000-0000-4000-8000-000000000001','90000000-0000-4000-8000-000000000002'),
 ('90000000-0000-4000-8000-000000000002','90000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('91000000-0000-4000-8000-000000000001',
 '90000000-0000-4000-8000-000000000001','90000000-0000-4000-8000-000000000002',
 'pending','dominant','slave');

select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='91000000-0000-4000-8000-000000000001';

select set_config('test.schedule_item',
 public.propose_relationship_schedule_item(
  '91000000-0000-4000-8000-000000000001','routine','Ugentlig check-in',
  'Et fælles check-in om planer og trivsel.',now()+interval '2 days',null,
  'weekly',now()+interval '60 days'
 )::text,true);
select extensions.is(
 (select status from public.relationship_schedule_items where id=current_setting('test.schedule_item')::uuid),
 'pending','a participant can propose a schedule item'
);
select extensions.is(
 (select recurrence from public.relationship_schedule_items where id=current_setting('test.schedule_item')::uuid),
 'weekly','the recurring routine frequency is retained'
);
select extensions.ok(
 has_table_privilege('authenticated','public.relationship_schedule_items','SELECT')
 and not has_table_privilege('authenticated','public.relationship_schedule_items','INSERT')
 and not has_table_privilege('authenticated','public.relationship_schedule_items','UPDATE')
 and not has_table_privilege('authenticated','public.relationship_schedule_items','DELETE'),
 'clients can read schedule items but cannot change them outside the RPCs'
);
select extensions.throws_ok(
 $$select public.respond_relationship_schedule_item(current_setting('test.schedule_item')::uuid,'accept',null)$$,
 'P0001','Only the other participant can respond to a pending proposal',
 'the proposer cannot approve their own schedule proposal'
);

select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.respond_relationship_schedule_item(current_setting('test.schedule_item')::uuid,'accept','Agreed.'),
 'accepted','the other participant can accept the schedule proposal'
);
select extensions.is(
 (select status from public.relationship_schedule_items where id=current_setting('test.schedule_item')::uuid),
 'accepted','the accepted routine is visible as agreed'
);
select extensions.is(
 public.cancel_relationship_schedule_item(current_setting('test.schedule_item')::uuid),
 'cancelled','either participant can cancel an accepted routine'
);
select extensions.is(
 (select status from public.relationship_schedule_items where id=current_setting('test.schedule_item')::uuid),
 'cancelled','cancellation is recorded in the schedule'
);

select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $$select public.propose_relationship_schedule_item(
 '91000000-0000-4000-8000-000000000001','appointment','Bad date','End before start',
 now()+interval '2 days',now()+interval '1 day','none',null)$$,
 'P0001','The end time must be after the start time',
 'invalid time ranges are rejected'
);
select extensions.throws_ok(
 $$select public.propose_relationship_schedule_item(
 '91000000-0000-4000-8000-000000000001','routine','Unbounded routine','No end date',
 now()+interval '2 days',null,'weekly',null)$$,
 'P0001','A recurring routine needs an end date within one year',
 'recurring routines require a finite end date'
);

select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
select set_config('test.schedule_complete_item',
 public.propose_relationship_schedule_item(
  '91000000-0000-4000-8000-000000000001','appointment','Afsluttet aftale',
  'En enkelt aftale, der allerede er gennemført.',now()-interval '2 days',null,
  'none',null
 )::text,true);
select extensions.is(
 (select status from public.relationship_schedule_items where id=current_setting('test.schedule_complete_item')::uuid),
 'pending','a one-time appointment can be proposed'
);
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.respond_relationship_schedule_item(current_setting('test.schedule_complete_item')::uuid,'accept',null),
 'accepted','the other participant can accept a one-time appointment'
);
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.complete_relationship_schedule_item(current_setting('test.schedule_complete_item')::uuid),
 'completed','an accepted appointment can be marked completed after its start time'
);
select extensions.is(
 (select status from public.relationship_schedule_items where id=current_setting('test.schedule_complete_item')::uuid),
 'completed','completion is retained in schedule history'
);

select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
select set_config('test.schedule_paused_item',
 public.propose_relationship_schedule_item(
  '91000000-0000-4000-8000-000000000001','appointment','Aftale ved pause',
  'Denne aftale må ikke ændres, når relationen er sat på pause.',now()-interval '2 days',null,
  'none',null
 )::text,true);
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.respond_relationship_schedule_item(current_setting('test.schedule_paused_item')::uuid,'accept',null),
 'accepted','a second appointment can be accepted before pausing the relationship'
);

select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
update public.relationships set status='paused'
where id='91000000-0000-4000-8000-000000000001';
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $$select public.cancel_relationship_schedule_item(current_setting('test.schedule_paused_item')::uuid)$$,
 'P0001','An active relationship is required',
 'schedule cancellation is blocked while the relationship is paused'
);
select extensions.throws_ok(
 $$select public.complete_relationship_schedule_item(current_setting('test.schedule_paused_item')::uuid)$$,
 'P0001','An active relationship is required',
 'schedule completion is blocked while the relationship is paused'
);
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
update public.relationships set status='active'
where id='91000000-0000-4000-8000-000000000001';


select extensions.throws_ok(
 $$select public.propose_relationship_schedule_item(
 '91000000-0000-4000-8000-000000000001','routine','Rutine uden gentagelse','En rutine skal gentages.',
 now()+interval '2 days',null,'none',null)$$,
 'P0001','A routine must have a repeat frequency',
 'a routine must have a repeat frequency'
);


-- Current age assurance is required to create or accept schedule activity.
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
select set_config('test.schedule_age_item',
 public.propose_relationship_schedule_item(
  '91000000-0000-4000-8000-000000000001','appointment','Alderskontrol',
  'Forslag oprettet mens begge deltagere er verificeret.',now()+interval '2 days',null,
  'none',null
 )::text,true);
reset role;
delete from public.age_assurance
where user_id='90000000-0000-4000-8000-000000000002';
set local role authenticated;
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $sql$select public.propose_relationship_schedule_item(
 '91000000-0000-4000-8000-000000000001','appointment','Mangler alder','Må ikke oprettes.',
 now()+interval '2 days',null,'none',null)$sql$,
 'P0001','Both verified adults must remain in an active relationship',
 'a schedule proposal cannot be created after either participant loses age assurance'
);
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $sql$select public.respond_relationship_schedule_item(current_setting('test.schedule_age_item')::uuid,'accept',null)$sql$,
 'P0001','Both verified adults must remain in an active relationship',
 'a pending schedule proposal cannot be accepted after either participant loses age assurance'
);
select extensions.is(
 public.respond_relationship_schedule_item(current_setting('test.schedule_age_item')::uuid,'decline',null),
 'declined','declining remains available after age assurance is lost'
);

-- A bilateral block revokes shared content, but not refusal or cancellation.
reset role;
insert into public.age_assurance(user_id,provider,status,verified_at)
values ('90000000-0000-4000-8000-000000000002','test-fixture','verified',now());
set local role authenticated;
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
select set_config('test.schedule_block_decline',
 public.propose_relationship_schedule_item(
  '91000000-0000-4000-8000-000000000001','appointment','Afslag efter blokering',
  'Modtageren skal fortsat kunne afslå.',now()+interval '2 days',null,'none',null
 )::text,true);
select set_config('test.schedule_block_cancel',
 public.propose_relationship_schedule_item(
  '91000000-0000-4000-8000-000000000001','appointment','Annullering efter blokering',
  'En deltager skal fortsat kunne annullere.',now()+interval '3 days',null,'none',null
 )::text,true);
select set_config('test.schedule_block_accept',
 public.propose_relationship_schedule_item(
  '91000000-0000-4000-8000-000000000001','appointment','Accept efter blokering',
  'Et ventende forslag må ikke accepteres efter blokering.',now()+interval '4 days',null,'none',null
 )::text,true);
select set_config('test.schedule_block_complete',
 public.propose_relationship_schedule_item(
  '91000000-0000-4000-8000-000000000001','appointment','Færdiggørelse efter blokering',
  'En accepteret aftale må ikke færdiggøres efter blokering.',now()-interval '1 day',null,'none',null
 )::text,true);
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000002',true);
select public.respond_relationship_schedule_item(current_setting('test.schedule_block_complete')::uuid,'accept',null);
reset role;
insert into public.blocks(blocker_id,blocked_id)
values ('90000000-0000-4000-8000-000000000001','90000000-0000-4000-8000-000000000002');
set local role authenticated;
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.respond_relationship_schedule_item(current_setting('test.schedule_block_decline')::uuid,'decline',null),
 'declined','the recipient can decline a pending proposal after a block'
);
select extensions.is(
 public.cancel_relationship_schedule_item(current_setting('test.schedule_block_cancel')::uuid),
 'cancelled','either participant can cancel a pending schedule item after a block'
);
select extensions.throws_ok(
 $$select public.propose_relationship_schedule_item(
 '91000000-0000-4000-8000-000000000001','appointment','Ny aftale efter blokering','Må ikke oprettes.',
 now()+interval '5 days',null,'none',null)$$,
 'P0001','Both verified adults must remain in an active relationship',
 'a new schedule proposal cannot be created after a block'
);
select extensions.throws_ok(
 $$select public.respond_relationship_schedule_item(current_setting('test.schedule_block_accept')::uuid,'accept',null)$$,
 'P0001','Both verified adults must remain in an active relationship',
 'a pending schedule proposal cannot be accepted after a block'
);
select extensions.throws_ok(
 $$select public.complete_relationship_schedule_item(current_setting('test.schedule_block_complete')::uuid)$$,
 'P0001','Both verified adults must remain in an active relationship',
 'an accepted schedule item cannot be completed after a block'
);
select extensions.is(
 (select count(*)::integer from public.relationship_schedule_items
  where relationship_id='91000000-0000-4000-8000-000000000001'),
 0,'the blocked participant cannot read shared schedule history after revocation'
);
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select count(*)::integer from public.relationship_schedule_items
  where relationship_id='91000000-0000-4000-8000-000000000001'),
 0,'the blocker also loses shared schedule history after durable revocation'
);

reset role;
select * from extensions.finish();
rollback;
