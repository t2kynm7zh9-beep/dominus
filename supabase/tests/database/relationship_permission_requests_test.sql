begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(26);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('88000000-0000-4000-8000-000000000001','authenticated','authenticated','permission-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('88000000-0000-4000-8000-000000000002','authenticated','authenticated','permission-slave@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('88000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('88000000-0000-4000-8000-000000000002','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('88000000-0000-4000-8000-000000000001','sensitive_profile','permission-test-v1'),
 ('88000000-0000-4000-8000-000000000002','sensitive_profile','permission-test-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('88000000-0000-4000-8000-000000000001','permission_top','Permission Top','dominant',true),
 ('88000000-0000-4000-8000-000000000002','permission_slave','Permission Slave','slave',true);
insert into public.likes(sender_id,recipient_id)
values
 ('88000000-0000-4000-8000-000000000001','88000000-0000-4000-8000-000000000002'),
 ('88000000-0000-4000-8000-000000000002','88000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('89000000-0000-4000-8000-000000000001',
 '88000000-0000-4000-8000-000000000001','88000000-0000-4000-8000-000000000002',
 'pending','dominant','slave');

select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='89000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $$select public.request_relationship_permission('89000000-0000-4000-8000-000000000001','activity','Test','Details')$$,
 'P0001','Only the Sub/Slave can submit a permission request',
 'the assigned Top cannot submit a Sub/Slave permission request'
);

select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000002',true);
select set_config('test.permission_request',
 public.request_relationship_permission('89000000-0000-4000-8000-000000000001','activity','Planlagt aktivitet','Jeg vil gerne forespørge om en aftalt aktivitet.')::text,true);
select extensions.is(
 (select status from public.relationship_permission_requests where id=current_setting('test.permission_request')::uuid),
 'pending','the Sub/Slave can submit a pending permission request'
);
select extensions.ok(
 has_table_privilege('authenticated','public.relationship_permission_requests','SELECT')
 and not has_table_privilege('authenticated','public.relationship_permission_requests','INSERT')
 and not has_table_privilege('authenticated','public.relationship_permission_requests','UPDATE')
 and not has_table_privilege('authenticated','public.relationship_permission_requests','DELETE'),
 'clients can read participant requests but cannot write them directly'
);
select extensions.is(
 (select count(*)::integer from public.relationship_permission_requests
  where id=current_setting('test.permission_request')::uuid),
 1,'the request is visible to its participants'
);
select extensions.throws_ok(
 $$select public.respond_relationship_permission(current_setting('test.permission_request')::uuid,'approve',null)$$,
 'P0001','Only the assigned Top or an undecided participant can decide this request',
 'the requester cannot approve their own request'
);

select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.respond_relationship_permission(current_setting('test.permission_request')::uuid,'clarification','Please clarify the timing.'),
 'clarification_requested','the Top can request clarification'
);
select extensions.is(
 (select response_note from public.relationship_permission_requests where id=current_setting('test.permission_request')::uuid),
 'Please clarify the timing.','the clarification note is stored with the request'
);
select extensions.throws_ok(
 $q$select public.revise_relationship_permission_request(current_setting('test.permission_request')::uuid,'I am trying to answer on behalf of the requester.')$q$,
 'P0001','This request is not awaiting your clarification',
 'the governing participant cannot submit clarification on behalf of the requester'
);

select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.revise_relationship_permission_request(current_setting('test.permission_request')::uuid,'I would like to plan this for Saturday afternoon.'),
 'pending','the requester can provide clarification and resubmit'
);
select extensions.is(
 (select requester_follow_up from public.relationship_permission_requests where id=current_setting('test.permission_request')::uuid),
 'I would like to plan this for Saturday afternoon.','the follow-up is retained in the request history'
);

select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.respond_relationship_permission(current_setting('test.permission_request')::uuid,'approve','Approved within our agreed boundaries.'),
 'approved','the assigned Top can approve the clarified request'
);
select extensions.is(
 (select responded_by from public.relationship_permission_requests where id=current_setting('test.permission_request')::uuid),
 '88000000-0000-4000-8000-000000000001'::uuid,'the final decision records the Top who responded'
);
select extensions.throws_ok(
 $$select public.withdraw_relationship_permission_request(current_setting('test.permission_request')::uuid)$$,
 'P0001','Only your open permission request can be withdrawn',
 'a completed request cannot be withdrawn'
);

-- A permission request awaiting clarification is closed when the participants
-- explicitly change their role pairing. It remains in history, but cannot be
-- revised or decided under the new authority model.
select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000002',true);
select set_config('test.permission_undecided_request',
 public.request_relationship_permission('89000000-0000-4000-8000-000000000001',
 'activity','Uafklaret fase','En forespørgsel oprettet før rolleafklaringen.')::text,true);
select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.respond_relationship_permission(current_setting('test.permission_undecided_request')::uuid,'clarification','Please clarify the request before we revisit our roles.'),
 'clarification_requested','the assigned Top can request clarification before roles change'
);
select extensions.throws_ok(
 $q$select public.revise_relationship_permission_request(current_setting('test.permission_undecided_request')::uuid,'I am not the original requester.')$q$,
 'P0001','This request is not awaiting your clarification',
 'the other participant cannot impersonate the requester while clarification is pending'
);
select set_config('test.permission_role_change',
 public.request_relationship_role_change('89000000-0000-4000-8000-000000000001','undefined')::text,true);
select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000002',true);
select public.respond_relationship_role_change(current_setting('test.permission_role_change')::uuid,'approve');
select extensions.is(
 (select status from public.relationship_permission_requests where id=current_setting('test.permission_undecided_request')::uuid),
 'superseded','an open permission request is marked superseded after a role change'
);
select extensions.is(
 (select status from public.relationship_permission_requests where id=current_setting('test.permission_request')::uuid),
 'approved','previously completed permission requests remain unchanged'
);
select extensions.throws_ok(
 $q$select public.revise_relationship_permission_request(current_setting('test.permission_undecided_request')::uuid,'Please reconsider this under the new roles.')$q$,
 'P0001','This request is not awaiting your clarification',
 'the original requester cannot revise a superseded request'
);
select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $q$select public.respond_relationship_permission(current_setting('test.permission_undecided_request')::uuid,'approve',null)$q$,
 'P0001','Permission request is no longer pending',
 'neither participant can decide a superseded request'
);

-- The other undecided participant has the same decision authority as well.
reset role;
insert into public.relationship_permission_requests(
 relationship_id,requested_by,request_category,title,details
) values (
 '89000000-0000-4000-8000-000000000001',
 '88000000-0000-4000-8000-000000000001',
 'activity','Anden Uafklaret forespørgsel','Oprettet som test af den anden parts beslutningsret.'
) returning id;
set local role authenticated;
select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.respond_relationship_permission((
   select id from public.relationship_permission_requests
   where title='Anden Uafklaret forespørgsel'
 ),'decline','Afslået efter fælles vurdering.'),
 'declined','the other undecided participant has the same permission decision authority'
);

reset role;
insert into public.relationship_permission_requests(
 relationship_id,requested_by,request_category,title,details,status
) values
 ('89000000-0000-4000-8000-000000000001',
  '88000000-0000-4000-8000-000000000001',
  'activity','Blocked pending request','Pending request used to verify block revocation.','pending'),
 ('89000000-0000-4000-8000-000000000001',
  '88000000-0000-4000-8000-000000000001',
  'activity','Blocked clarification request','Clarification request used to verify block revocation.','clarification_requested');

select set_config(
 'test.blocked_pending_request',
 (select id::text from public.relationship_permission_requests where title='Blocked pending request'),true
);
select set_config(
 'test.blocked_clarification_request',
 (select id::text from public.relationship_permission_requests where title='Blocked clarification request'),true
);
set local role authenticated;
select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000001',true);
insert into public.blocks(blocker_id,blocked_id)
values(auth.uid(),'88000000-0000-4000-8000-000000000002');

select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $q$select public.respond_relationship_permission((select id from public.relationship_permission_requests where title='Blocked pending request'),'approve',null)$q$,
 'P0001','Permission request is no longer pending',
 'a pending permission request cannot be approved after a participant blocks the relationship'
);
select extensions.throws_ok(
 $q$select public.request_relationship_permission('89000000-0000-4000-8000-000000000001','activity','Blocked request','This should not be accepted.')$q$,
 'P0001','An active relationship is required',
 'a new permission request cannot be created after the relationship is blocked'
);

select set_config('request.jwt.claim.sub','88000000-0000-4000-8000-000000000001',true);
select extensions.throws_ok(
 $q$select public.revise_relationship_permission_request((select id from public.relationship_permission_requests where title='Blocked clarification request'),'Trying to revise after block.')$q$,
 'P0001','This request is not awaiting your clarification',
 'a permission request cannot be revised after the relationship is blocked'
);
select extensions.is(
 public.withdraw_relationship_permission_request(current_setting('test.blocked_pending_request')::uuid),
 'withdrawn',
 'the requester can still withdraw their own open request after a block'
);
select extensions.is(
 (select count(*)::integer from public.relationship_permission_requests),
 0,
 'permission request history is no longer visible after durable relationship revocation'
);
select extensions.ok(
 not has_table_privilege('authenticated','public.relationship_ask_requests','UPDATE')
 and not exists (
   select 1 from pg_policies
   where schemaname='public' and tablename='relationship_ask_requests'
     and policyname='relationship_ask_requests_update' and cmd='UPDATE'
 ),
 'clients cannot directly update ask grants; the fixed-search-path message trigger consumes grants internally'
);

reset role;
select * from extensions.finish();
rollback;
