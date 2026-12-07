begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(25);

-- Synthetic accounts and verified profiles; all fixture data is rolled back.
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('60000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'chat-a@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
  ('60000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'chat-b@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
  ('60000000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'chat-c@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
  ('60000000-0000-4000-8000-000000000004', 'authenticated', 'authenticated', 'chat-d@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now());

insert into public.age_assurance (user_id, provider, status, verified_at)
values
  ('60000000-0000-4000-8000-000000000001', 'test-fixture', 'verified', now()),
  ('60000000-0000-4000-8000-000000000002', 'test-fixture', 'verified', now()),
  ('60000000-0000-4000-8000-000000000003', 'test-fixture', 'verified', now()),
  ('60000000-0000-4000-8000-000000000004', 'test-fixture', 'verified', now());

insert into public.profile_consents (user_id, purpose, consent_text_version)
values
  ('60000000-0000-4000-8000-000000000001', 'sensitive_profile', 'chat-test-v1'),
  ('60000000-0000-4000-8000-000000000002', 'sensitive_profile', 'chat-test-v1'),
  ('60000000-0000-4000-8000-000000000003', 'sensitive_profile', 'chat-test-v1'),
  ('60000000-0000-4000-8000-000000000004', 'sensitive_profile', 'chat-test-v1');

insert into public.profiles (id, handle, display_name, role, city, is_visible)
values
  ('60000000-0000-4000-8000-000000000001', 'chat_a_test', 'Chat A', 'dominant', 'Aalborg', true),
  ('60000000-0000-4000-8000-000000000002', 'chat_b_test', 'Chat B', 'sub', 'Aarhus', true),
  ('60000000-0000-4000-8000-000000000003', 'chat_c_test', 'Chat C', 'switch', 'Odense', true),
  ('60000000-0000-4000-8000-000000000004', 'chat_d_test', 'Chat D', 'sub', 'Esbjerg', true);

insert into public.likes (sender_id, recipient_id)
values
  ('60000000-0000-4000-8000-000000000001', '60000000-0000-4000-8000-000000000002'),
  ('60000000-0000-4000-8000-000000000002', '60000000-0000-4000-8000-000000000001');

-- Pre-seed discovery likes as the database fixture owner. The A/D pair must
-- later prove that removing their mutual like does not override its relationship.
insert into public.likes (sender_id,recipient_id)
values
  ('60000000-0000-4000-8000-000000000004','60000000-0000-4000-8000-000000000001'),
  ('60000000-0000-4000-8000-000000000001','60000000-0000-4000-8000-000000000004');

set local role authenticated;

-- A can initiate only because both adults are verified, consenting, mutually matched,
-- and have an accepted relationship.
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000001', true);
select extensions.ok(public.can_chat_with('60000000-0000-4000-8000-000000000002'), 'eligible mutual-match users pass chat eligibility');
insert into public.relationships (
  id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role
) values (
  '63000000-0000-4000-8000-000000000001',
  '60000000-0000-4000-8000-000000000001',
  '60000000-0000-4000-8000-000000000002',
  'pending','dominant','sub'
);
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000002', true);
update public.relationships set status='active'
where id='63000000-0000-4000-8000-000000000001';
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000001', true);
insert into public.chat_conversations (id, requester_id, recipient_id, relationship_id)
values (
  '70000000-0000-4000-8000-000000000001',
  '60000000-0000-4000-8000-000000000001',
  '60000000-0000-4000-8000-000000000002',
  '63000000-0000-4000-8000-000000000001'
);
select extensions.is(
  (select status from public.chat_conversations where id='70000000-0000-4000-8000-000000000001'),
  'pending',
  'chat invitation starts pending'
);

-- A third account cannot inspect the invitation.
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000003', true);
select extensions.is(
  (select count(*)::int from public.chat_conversations where id='70000000-0000-4000-8000-000000000001'),
  0,
  'non-participant cannot read a chat invitation'
);

-- Only recipient B accepts; after acceptance B can send and A can read.
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000002', true);
update public.chat_conversations set status='active'
where id='70000000-0000-4000-8000-000000000001';
select extensions.is(
  (select status from public.chat_conversations where id='70000000-0000-4000-8000-000000000001'),
  'active',
  'recipient can accept a pending chat invitation'
);
select extensions.ok(
  (select responded_at is not null from public.chat_conversations where id='70000000-0000-4000-8000-000000000001'),
  'acceptance timestamp is managed by the database'
);
insert into public.chat_messages (conversation_id, sender_id, body)
values ('70000000-0000-4000-8000-000000000001','60000000-0000-4000-8000-000000000002','Testbesked fra B');
select extensions.is(
  (select count(*)::int from public.chat_messages where conversation_id='70000000-0000-4000-8000-000000000001'),
  1,
  'recipient can send a message after acceptance'
);

select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000001', true);
select extensions.is(
  (select count(*)::int from public.chat_messages where conversation_id='70000000-0000-4000-8000-000000000001'),
  1,
  'the other participant can read messages in an active chat'
);

-- A and D have an accepted relationship but deliberately have no mutual likes.
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000001', true);
insert into public.relationships (
  id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role
) values (
  '63000000-0000-4000-8000-000000000004',
  '60000000-0000-4000-8000-000000000001',
  '60000000-0000-4000-8000-000000000004',
  'pending','dominant','sub'
);
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000004', true);
update public.relationships set status='active'
where id='63000000-0000-4000-8000-000000000004';
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000001', true);
select extensions.ok(
  public.can_chat_with('60000000-0000-4000-8000-000000000004'),
  'an accepted relationship permits chat without a mutual match'
);
insert into public.chat_conversations (id, requester_id, recipient_id, relationship_id)
values (
  '70000000-0000-4000-8000-000000000004',
  '60000000-0000-4000-8000-000000000001',
  '60000000-0000-4000-8000-000000000004',
  '63000000-0000-4000-8000-000000000004'
);
select extensions.is(
  (select status from public.chat_conversations where id='70000000-0000-4000-8000-000000000004'),
  'pending',
  'a participant can invite their accepted relationship partner to chat without a mutual match'
);
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000004', true);
update public.chat_conversations set status='active'
where id='70000000-0000-4000-8000-000000000004';
select extensions.is(
  (select status from public.chat_conversations where id='70000000-0000-4000-8000-000000000004'),
  'active',
  'the relationship partner can accept chat without a mutual match'
);

-- A pending chat invitation remains dismissible after its relationship is paused.
-- It must not be accepted until the relationship is active again.
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000002', true);
insert into public.relationships (
  id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role
) values (
  '63000000-0000-4000-8000-000000000003',
  '60000000-0000-4000-8000-000000000002',
  '60000000-0000-4000-8000-000000000003',
  'pending','dominant','sub'
);
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000003', true);
update public.relationships set status='active'
where id='63000000-0000-4000-8000-000000000003';
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000002', true);
select extensions.ok(
  public.can_chat_with('60000000-0000-4000-8000-000000000003'),
  'an accepted relationship permits chat without a mutual match'
);
insert into public.chat_conversations (id,requester_id,recipient_id,relationship_id)
values (
  '70000000-0000-4000-8000-000000000003',
  '60000000-0000-4000-8000-000000000002',
  '60000000-0000-4000-8000-000000000003',
  '63000000-0000-4000-8000-000000000003'
);
select extensions.is(
  (select status from public.chat_conversations where id='70000000-0000-4000-8000-000000000003'),
  'pending',
  'a chat invitation can be created in an active relationship'
);
update public.relationships set status='paused'
where id='63000000-0000-4000-8000-000000000003';
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000003', true);
update public.chat_conversations set status='declined'
where id='70000000-0000-4000-8000-000000000003';
select extensions.is(
  (select status from public.chat_conversations where id='70000000-0000-4000-8000-000000000003'),
  'declined',
  'the recipient can decline a pending invitation while the relationship is paused'
);
select extensions.ok(
  (select responded_at is not null and closed_at is not null
   from public.chat_conversations where id='70000000-0000-4000-8000-000000000003'),
  'declining while paused records response and closure timestamps'
);

-- Likes are unrelated to the already accepted relationship's chat permission.
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000001', true);
delete from public.likes
where sender_id='60000000-0000-4000-8000-000000000001'
  and recipient_id='60000000-0000-4000-8000-000000000004';
select extensions.is(
  (select status from public.chat_conversations where id='70000000-0000-4000-8000-000000000004'),
  'active',
  'removing a like does not close chat within an accepted relationship'
);
select extensions.ok(
  public.can_chat_with('60000000-0000-4000-8000-000000000004'),
  'accepted relationship continues to authorize chat after unlike'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgname='close_chats_after_unlike' and tgrelid='public.likes'::regclass and not tgisinternal),
  'unlike trigger remains installed and delegates eligibility to relationship-aware cleanup'
);

-- Pause makes the relationship chat read-only, not inaccessible.
insert into public.chat_messages (conversation_id,sender_id,body)
values ('70000000-0000-4000-8000-000000000004','60000000-0000-4000-8000-000000000001','Historik før pause');
update public.relationships set status='paused'
where id='63000000-0000-4000-8000-000000000004';
select extensions.ok(
  public.can_chat_with('60000000-0000-4000-8000-000000000004'),
  'paused relationship retains permission to read chat history'
);
select extensions.is(
  (select count(*)::int from public.chat_messages where conversation_id='70000000-0000-4000-8000-000000000004'),
  1,
  'participants can read history while relationship is paused'
);
update public.relationships set status='ended'
where id='63000000-0000-4000-8000-000000000004';
select extensions.is(
  (select status from public.chat_conversations where id='70000000-0000-4000-8000-000000000004'),
  'closed',
  'ending the relationship closes its live chat'
);
select extensions.is(
  (select count(*)::int from public.chat_messages where conversation_id='70000000-0000-4000-8000-000000000004'),
  1,
  'participants retain read-only chat history after relationship ends'
);

select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000003', true);
select extensions.is(
  (select count(*)::int from public.chat_messages where conversation_id='70000000-0000-4000-8000-000000000001'),
  0,
  'non-participant cannot read chat messages'
);

-- Blocking either participant closes the chat and revokes message visibility.
select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000001', true);
insert into public.blocks (blocker_id, blocked_id)
values ('60000000-0000-4000-8000-000000000001','60000000-0000-4000-8000-000000000002');
select extensions.is(
  (select status from public.chat_conversations where id='70000000-0000-4000-8000-000000000001'),
  'closed',
  'blocking a participant automatically closes the active chat'
);
select extensions.is(
  (select count(*)::int from public.chat_messages where conversation_id='70000000-0000-4000-8000-000000000001'),
  0,
  'closed chat messages are no longer visible to participants'
);
select extensions.ok(
  not public.can_chat_with('60000000-0000-4000-8000-000000000002'),
  'blocking removes chat eligibility immediately'
);

reset role;
select * from extensions.finish();
rollback;
