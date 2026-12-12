begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(9);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('61000000-0000-4000-8000-000000000001','authenticated','authenticated','controls-top@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('61000000-0000-4000-8000-000000000002','authenticated','authenticated','controls-slave@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('61000000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('61000000-0000-4000-8000-000000000002','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('61000000-0000-4000-8000-000000000001','sensitive_profile','chat-controls-v1'),
 ('61000000-0000-4000-8000-000000000002','sensitive_profile','chat-controls-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('61000000-0000-4000-8000-000000000001','controls_top','Top','dominant',true),
 ('61000000-0000-4000-8000-000000000002','controls_slave','Slave','slave',true);
insert into public.likes(sender_id,recipient_id)
values
 ('61000000-0000-4000-8000-000000000001','61000000-0000-4000-8000-000000000002'),
 ('61000000-0000-4000-8000-000000000002','61000000-0000-4000-8000-000000000001');

create temp table chat_controls_fixture(conversation_id uuid not null);
grant select,insert on chat_controls_fixture to authenticated;

set local role authenticated;
select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('63000000-0000-4000-8000-000000000010','61000000-0000-4000-8000-000000000001','61000000-0000-4000-8000-000000000002','pending','dominant','slave');

select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='63000000-0000-4000-8000-000000000010';
insert into chat_controls_fixture
select id from public.chat_conversations where relationship_id='63000000-0000-4000-8000-000000000010';

select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000001',true);
select extensions.is(
 (select submissive_message_limit from public.relationships where id='63000000-0000-4000-8000-000000000010'),
 null::smallint,
 'consecutive-message limit is unrestricted until the Dominant chooses one'
);
select extensions.is(
 public.update_submissive_chat_controls('63000000-0000-4000-8000-000000000010',1::smallint)->>'submissive_message_limit',
 '1',
 'the Dominant can set a one-message limit'
);

select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000002',true);
insert into public.chat_messages(conversation_id,sender_id,body)
select conversation_id,'61000000-0000-4000-8000-000000000002','Første besked'
from chat_controls_fixture;
select extensions.throws_ok(
 $fn$insert into public.chat_messages(conversation_id,sender_id,body)
     select conversation_id,'61000000-0000-4000-8000-000000000002','Anden besked'
     from chat_controls_fixture$fn$,
 'P0001',null,
 'the Sub/Slave cannot send a second consecutive message before a Dominant reply'
);

select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000001',true);
insert into public.chat_messages(conversation_id,sender_id,body)
select conversation_id,'61000000-0000-4000-8000-000000000001','Svar fra toppen'
from chat_controls_fixture;
select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000002',true);
insert into public.chat_messages(conversation_id,sender_id,body)
select conversation_id,'61000000-0000-4000-8000-000000000002','Ny besked efter svar'
from chat_controls_fixture;
select extensions.is(
 (select count(*)::int from public.chat_messages where sender_id='61000000-0000-4000-8000-000000000002'),
 2,
 'a Dominant reply resets the consecutive-message allowance'
);
select extensions.throws_ok(
 $fn$select public.update_submissive_chat_controls('63000000-0000-4000-8000-000000000010',3::smallint)$fn$,
 'P0001',null,
 'the Sub/Slave cannot change their own chat controls'
);

select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000001',true);
select extensions.ok(
 public.set_submissive_chat_silence('63000000-0000-4000-8000-000000000010',5) > clock_timestamp(),
 'the Dominant can activate a timed Skammekrog'
);
select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000002',true);
select extensions.throws_ok(
 $fn$insert into public.chat_messages(conversation_id,sender_id,body)
     select conversation_id,'61000000-0000-4000-8000-000000000002','Besked under Skammekrog'
     from chat_controls_fixture$fn$,
 'P0001',null,
 'the Sub/Slave cannot send messages while Skammekrog is active'
);
select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000001',true);
select extensions.is(
 public.set_submissive_chat_silence('63000000-0000-4000-8000-000000000010',0),
 null::timestamptz,
 'the Dominant can end Skammekrog early'
);
-- Removing Skammekrog does not reset the independent consecutive-message
-- allowance. The Dominant replies first, then the Sub/Slave may write again.
select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000001',true);
insert into public.chat_messages(conversation_id,sender_id,body)
select conversation_id,'61000000-0000-4000-8000-000000000001','Toppen svarer efter skammekrogen'
from chat_controls_fixture;
select set_config('request.jwt.claim.sub','61000000-0000-4000-8000-000000000002',true);
insert into public.chat_messages(conversation_id,sender_id,body)
select conversation_id,'61000000-0000-4000-8000-000000000002','Besked efter ophævelse'
from chat_controls_fixture;
select extensions.ok(
 (select submissive_silenced_until is null from public.relationships where id='63000000-0000-4000-8000-000000000010'),
 'the silence timer is cleared after the Dominant lifts it'
);

reset role;
select * from extensions.finish();
rollback;
