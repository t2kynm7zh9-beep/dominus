begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(20);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('21000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'chat-a@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
  ('21000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'chat-b@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
  ('21000000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'chat-c@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now());

insert into public.age_assurance (user_id, provider, status, verified_at)
values
  ('21000000-0000-4000-8000-000000000001', 'test-fixture', 'verified', now()),
  ('21000000-0000-4000-8000-000000000002', 'test-fixture', 'verified', now()),
  ('21000000-0000-4000-8000-000000000003', 'test-fixture', 'verified', now());

insert into public.profile_consents (user_id, purpose, consent_text_version)
values
  ('21000000-0000-4000-8000-000000000001', 'sensitive_profile', 'chat-test-v1'),
  ('21000000-0000-4000-8000-000000000002', 'sensitive_profile', 'chat-test-v1'),
  ('21000000-0000-4000-8000-000000000003', 'sensitive_profile', 'chat-test-v1');

insert into public.profiles (id, handle, display_name, role, city, is_visible)
values
  ('21000000-0000-4000-8000-000000000001', 'chat_a_test', 'Chat A', 'dominant', 'Aalborg', true),
  ('21000000-0000-4000-8000-000000000002', 'chat_b_test', 'Chat B', 'sub', 'Aarhus', true),
  ('21000000-0000-4000-8000-000000000003', 'chat_c_test', 'Chat C', 'switch', 'Odense', true);

insert into public.likes (sender_id, recipient_id)
values
  ('21000000-0000-4000-8000-000000000001', '21000000-0000-4000-8000-000000000002'),
  ('21000000-0000-4000-8000-000000000002', '21000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub', '21000000-0000-4000-8000-000000000001', true);
insert into public.relationships (id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('23000000-0000-4000-8000-000000000001','21000000-0000-4000-8000-000000000001','21000000-0000-4000-8000-000000000002','pending','dominant','sub');
select set_config('request.jwt.claim.sub', '21000000-0000-4000-8000-000000000002', true);
update public.relationships set status='active'
where id='23000000-0000-4000-8000-000000000001';
select set_config('request.jwt.claim.sub', '21000000-0000-4000-8000-000000000001', true);

create temp table chat_fixture_ids (conversation_id uuid not null);
insert into chat_fixture_ids
select id from public.chat_conversations
where relationship_id='23000000-0000-4000-8000-000000000001';

select extensions.is(
  (select status from public.chat_conversations where id=(select conversation_id from chat_fixture_ids limit 1)),
  'active',
  'an accepted relationship automatically opens the chat'
);

select extensions.throws_ok(
  $fn$insert into public.chat_conversations (requester_id,recipient_id,relationship_id)
      values ('21000000-0000-4000-8000-000000000001','21000000-0000-4000-8000-000000000002','23000000-0000-4000-8000-000000000001')$fn$,
  '23505',
  null,
  'a pair cannot create a duplicate pending or active conversation'
);

select extensions.throws_ok(
  $fn$update public.chat_conversations
      set requester_id='21000000-0000-4000-8000-000000000002'
      where id=(select conversation_id from chat_fixture_ids limit 1)$fn$,
  'P0001',
  'Conversation identity is immutable',
  'a participant cannot rewrite conversation ownership'
);

select set_config('request.jwt.claim.sub', '21000000-0000-4000-8000-000000000002', true);
update public.chat_conversations set status='active'
where id=(select conversation_id from chat_fixture_ids limit 1);

select extensions.is(
  (select status from public.chat_conversations where id=(select conversation_id from chat_fixture_ids limit 1)),
  'active',
  'the chat remains open after the invitee accepts the relationship'
);

insert into public.chat_messages (conversation_id,sender_id,body)
values (
  (select conversation_id from chat_fixture_ids limit 1),
  '21000000-0000-4000-8000-000000000002',
  'Hej, dette er en testbesked.'
);

select extensions.is(
  (select body from public.chat_messages
   where conversation_id=(select conversation_id from chat_fixture_ids limit 1)),
  'Hej, dette er en testbesked.',
  'an accepted participant can send a text message'
);

select extensions.throws_ok(
  $fn$insert into public.chat_messages (conversation_id,sender_id,body)
      values ((select conversation_id from chat_fixture_ids limit 1),
              '21000000-0000-4000-8000-000000000001','spoofed sender')$fn$,
  'P0001',
  'Messages must be sent by the authenticated participant',
  'a participant cannot spoof the other sender identity'
);

select set_config('request.jwt.claim.sub', '21000000-0000-4000-8000-000000000001', true);
update public.profiles set is_visible=false
where id='21000000-0000-4000-8000-000000000001';

select extensions.is(
  (select status from public.chat_conversations where id=(select conversation_id from chat_fixture_ids limit 1)),
  'active',
  'hiding a public profile does not close an established relationship chat'
);

select extensions.ok(
  public.can_chat_with('21000000-0000-4000-8000-000000000002'),
  'hiding a public profile does not disable eligibility for an established relationship chat'
);

insert into public.chat_messages (conversation_id,sender_id,body)
values (
  (select conversation_id from chat_fixture_ids limit 1),
  '21000000-0000-4000-8000-000000000001',
  'Besked sendt mens profilen er skjult.'
);

select extensions.is(
  (select count(*)::int from public.chat_messages
   where conversation_id=(select conversation_id from chat_fixture_ids limit 1)),
  2,
  'participants can continue sending messages in an established chat while a profile is hidden'
);

update public.profiles set is_visible=true
where id='21000000-0000-4000-8000-000000000001';

select set_config('request.jwt.claim.sub', '21000000-0000-4000-8000-000000000003', true);
select extensions.is(
  (select count(*)::int from public.chat_conversations
   where id=(select conversation_id from chat_fixture_ids limit 1)),
  0,
  'a non-participant cannot read a conversation'
);

select extensions.is(
  (select count(*)::int from public.chat_messages
   where conversation_id=(select conversation_id from chat_fixture_ids limit 1)),
  0,
  'a non-participant cannot read private messages'
);

select extensions.throws_ok(
  $fn$insert into public.chat_conversations (requester_id,recipient_id)
      values ('21000000-0000-4000-8000-000000000003','21000000-0000-4000-8000-000000000001')$fn$,
  'P0001',
  'A chat invitation requires an eligible mutual match and an accepted relationship',
  'age verification and consent alone do not permit chat without a mutual match'
);

reset role;
select extensions.ok(
  not has_table_privilege('authenticated','public.chat_messages','update')
  and not has_table_privilege('authenticated','public.chat_messages','delete'),
  'authenticated clients cannot edit or hard-delete sent messages'
);

select extensions.ok(
  not has_table_privilege('anon','public.chat_conversations','select')
  and not has_table_privilege('anon','public.chat_messages','select'),
  'anonymous clients cannot read conversations or messages'
);

set local role authenticated;
select set_config('request.jwt.claim.sub', '21000000-0000-4000-8000-000000000001', true);
update public.chat_conversations set status='closed'
where id=(select conversation_id from chat_fixture_ids limit 1);

select extensions.is(
  (select status from public.chat_conversations where id=(select conversation_id from chat_fixture_ids limit 1)),
  'closed',
  'either participant can close an active conversation'
);

select extensions.ok(
  (select closed_at is not null from public.chat_conversations
   where id=(select conversation_id from chat_fixture_ids limit 1)),
  'closing an active conversation records its closure time'
);

select extensions.is(
  (select count(*)::int from public.chat_messages
   where conversation_id=(select conversation_id from chat_fixture_ids limit 1)),
  0,
  'messages are no longer readable after a conversation is closed'
);

insert into public.chat_conversations (
  id, requester_id, recipient_id, relationship_id
) values (
  '22000000-0000-4000-8000-000000000002',
  '21000000-0000-4000-8000-000000000001',
  '21000000-0000-4000-8000-000000000002',
  '23000000-0000-4000-8000-000000000001'
);

select extensions.is(
  (select status from public.chat_conversations where id='22000000-0000-4000-8000-000000000002'),
  'pending',
  'a new invitation can be created after the previous conversation is closed'
);

select set_config('request.jwt.claim.sub', '21000000-0000-4000-8000-000000000002', true);
update public.chat_conversations set status='declined'
where id='22000000-0000-4000-8000-000000000002';

select extensions.is(
  (select status from public.chat_conversations where id='22000000-0000-4000-8000-000000000002'),
  'declined',
  'the recipient can decline a new pending invitation'
);

select extensions.ok(
  (select responded_at is not null and closed_at is not null
   from public.chat_conversations where id='22000000-0000-4000-8000-000000000002'),
  'declining records response and closure timestamps'
);

reset role;
select * from extensions.finish();
rollback;
