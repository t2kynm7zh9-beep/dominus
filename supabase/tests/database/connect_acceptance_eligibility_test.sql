begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(11);

insert into auth.users (
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('71100000-0000-4000-8000-000000000001','authenticated','authenticated','elig-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('71100000-0000-4000-8000-000000000002','authenticated','authenticated','elig-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('71100000-0000-4000-8000-000000000003','authenticated','authenticated','elig-c@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('71100000-0000-4000-8000-000000000004','authenticated','authenticated','elig-d@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('71100000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('71100000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('71100000-0000-4000-8000-000000000003','test-fixture','verified',now()),
 ('71100000-0000-4000-8000-000000000004','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('71100000-0000-4000-8000-000000000001','sensitive_profile','connect-accept-v1'),
 ('71100000-0000-4000-8000-000000000002','sensitive_profile','connect-accept-v1'),
 ('71100000-0000-4000-8000-000000000003','sensitive_profile','connect-accept-v1'),
 ('71100000-0000-4000-8000-000000000004','sensitive_profile','connect-accept-v1');

insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('71100000-0000-4000-8000-000000000001','elig_a','Eligibility A','dominant',false),
 ('71100000-0000-4000-8000-000000000002','elig_b','Eligibility B','slave',false),
 ('71100000-0000-4000-8000-000000000003','elig_c','Eligibility C','dominant',false),
 ('71100000-0000-4000-8000-000000000004','elig_d','Eligibility D','slave',false);

select set_config(
 'test.elig_b_public_id',
 (select public_id from public.profiles where id='71100000-0000-4000-8000-000000000002'),true
);
select set_config(
 'test.elig_d_public_id',
 (select public_id from public.profiles where id='71100000-0000-4000-8000-000000000004'),true
);

set local role authenticated;
select set_config('request.jwt.claim.sub','71100000-0000-4000-8000-000000000001',true);
select set_config(
 'test.consent_relationship',
 public.create_connect_invitation_by_public_id(current_setting('test.elig_b_public_id'),'dominant')::text,
 true
);

select set_config('request.jwt.claim.sub','71100000-0000-4000-8000-000000000003',true);
select set_config(
 'test.block_relationship',
 public.create_connect_invitation_by_public_id(current_setting('test.elig_d_public_id'),'dominant')::text,
 true
);

-- The invitee withdraws profile consent after the invitation was created.
select set_config('request.jwt.claim.sub','71100000-0000-4000-8000-000000000002',true);
update public.profile_consents
set withdrawn_at=clock_timestamp()
where user_id=auth.uid() and purpose='sensitive_profile' and withdrawn_at is null;

select extensions.throws_ok(
 $sql$update public.relationships set status='active' where id=current_setting('test.consent_relationship')::uuid$sql$,
 'P0001',
 'Both participants must remain age-verified, consenting and unblocked',
 'direct table updates cannot activate an invitation after profile consent is withdrawn'
);

select extensions.throws_ok(
 $sql$update public.relationships set status='counter_proposed' where id=current_setting('test.consent_relationship')::uuid$sql$,
 'P0001',
 'Both participants must remain age-verified, consenting and unblocked',
 'direct table updates cannot create a counterproposal after profile consent is withdrawn'
);

select extensions.throws_ok(
 $sql$select public.respond_to_relationship_invitation(current_setting('test.consent_relationship')::uuid,'accept')$sql$,
 'P0001',
 'Both participants must remain age-verified, consenting and unblocked',
 'an invitation cannot be accepted after the recipient withdraws profile consent'
);

select extensions.throws_ok(
 $sql$select public.respond_to_relationship_invitation(current_setting('test.consent_relationship')::uuid,'counter','slave','dominant')$sql$,
 'P0001',
 'Both participants must remain age-verified, consenting and unblocked',
 'a counterproposal cannot proceed after either participant withdraws profile consent'
);

select extensions.lives_ok(
 $sql$select public.respond_to_relationship_invitation(current_setting('test.consent_relationship')::uuid,'decline')$sql$,
 'declining remains available after consent withdrawal'
);

-- A block created after the invitation must also prevent activation.
select set_config('request.jwt.claim.sub','71100000-0000-4000-8000-000000000004',true);
insert into public.blocks(blocker_id,blocked_id)
values(auth.uid(),'71100000-0000-4000-8000-000000000003');

select extensions.throws_ok(
 $sql$update public.relationships set status='active' where id=current_setting('test.block_relationship')::uuid$sql$,
 'P0001',
 'Both participants must remain age-verified, consenting and unblocked',
 'direct table updates cannot activate an invitation after a block'
);

select extensions.throws_ok(
 $sql$select public.respond_to_relationship_invitation(current_setting('test.block_relationship')::uuid,'accept')$sql$,
 'P0001',
 'Both participants must remain age-verified, consenting and unblocked',
 'an invitation cannot be accepted after either participant blocks the other'
);

-- Removing the block must not erase the durable relationship revocation.
delete from public.blocks
where blocker_id=auth.uid()
  and blocked_id='71100000-0000-4000-8000-000000000003';

select extensions.throws_ok(
 $sql$select public.respond_to_relationship_invitation(current_setting('test.block_relationship')::uuid,'accept')$sql$,
 'P0001',
 'Both participants must remain age-verified, consenting and unblocked',
 'unblocking alone does not restore eligibility for the old pending relationship'
);


-- Age assurance must be revalidated for both sides at acceptance time, not
-- only when the invitation is created.
reset role;
insert into auth.users (
 id,aud,role,email,encrypted_password,email_confirmed_at,
 raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('71100000-0000-4000-8000-000000000005','authenticated','authenticated','elig-e@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('71100000-0000-4000-8000-000000000006','authenticated','authenticated','elig-f@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('71100000-0000-4000-8000-000000000007','authenticated','authenticated','elig-g@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('71100000-0000-4000-8000-000000000008','authenticated','authenticated','elig-h@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('71100000-0000-4000-8000-000000000005','test-fixture','verified',now()),
 ('71100000-0000-4000-8000-000000000006','test-fixture','verified',now()),
 ('71100000-0000-4000-8000-000000000007','test-fixture','verified',now()),
 ('71100000-0000-4000-8000-000000000008','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('71100000-0000-4000-8000-000000000005','sensitive_profile','connect-accept-v1'),
 ('71100000-0000-4000-8000-000000000006','sensitive_profile','connect-accept-v1'),
 ('71100000-0000-4000-8000-000000000007','sensitive_profile','connect-accept-v1'),
 ('71100000-0000-4000-8000-000000000008','sensitive_profile','connect-accept-v1');

insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('71100000-0000-4000-8000-000000000005','elig_e','Eligibility E','dominant',false),
 ('71100000-0000-4000-8000-000000000006','elig_f','Eligibility F','slave',false),
 ('71100000-0000-4000-8000-000000000007','elig_g','Eligibility G','dominant',false),
 ('71100000-0000-4000-8000-000000000008','elig_h','Eligibility H','slave',false);

select set_config('test.elig_f_public_id',
 (select public_id from public.profiles where id='71100000-0000-4000-8000-000000000006'),true);
select set_config('test.elig_h_public_id',
 (select public_id from public.profiles where id='71100000-0000-4000-8000-000000000008'),true);

set local role authenticated;
select set_config('request.jwt.claim.sub','71100000-0000-4000-8000-000000000005',true);
select set_config('test.initiator_age_relationship',
 public.create_connect_invitation_by_public_id(current_setting('test.elig_f_public_id'),'dominant')::text,true);
select set_config('request.jwt.claim.sub','71100000-0000-4000-8000-000000000007',true);
select set_config('test.invitee_age_relationship',
 public.create_connect_invitation_by_public_id(current_setting('test.elig_h_public_id'),'dominant')::text,true);

-- Revoke the original initiator's age assurance after invitation creation.
reset role;
delete from public.age_assurance where user_id='71100000-0000-4000-8000-000000000005';
set local role authenticated;
select set_config('request.jwt.claim.sub','71100000-0000-4000-8000-000000000006',true);
select extensions.throws_ok(
 $sql$select public.respond_to_relationship_invitation(current_setting('test.initiator_age_relationship')::uuid,'accept')$sql$,
 'P0001',
 'Both participants must remain age-verified, consenting and unblocked',
 'an invitation cannot be accepted after the original initiator loses age assurance'
);

-- Revoke the invitee's age assurance after invitation creation.
reset role;
delete from public.age_assurance where user_id='71100000-0000-4000-8000-000000000008';
set local role authenticated;
select set_config('request.jwt.claim.sub','71100000-0000-4000-8000-000000000008',true);
select extensions.throws_ok(
 $sql$select public.respond_to_relationship_invitation(current_setting('test.invitee_age_relationship')::uuid,'accept')$sql$,
 'P0001',
 'Both participants must remain age-verified, consenting and unblocked',
 'an invitation cannot be accepted after the invitee loses age assurance'
);


-- Accepting a counterproposal is also a transition into an active relationship.
-- Revalidate consent after the counterproposal has been created.
reset role;
insert into auth.users (
 id,aud,role,email,encrypted_password,email_confirmed_at,
 raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('71100000-0000-4000-8000-000000000009','authenticated','authenticated','elig-i@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('71100000-0000-4000-8000-000000000010','authenticated','authenticated','elig-j@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('71100000-0000-4000-8000-000000000009','test-fixture','verified',now()),
 ('71100000-0000-4000-8000-000000000010','test-fixture','verified',now());

insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('71100000-0000-4000-8000-000000000009','sensitive_profile','connect-accept-counter-v1'),
 ('71100000-0000-4000-8000-000000000010','sensitive_profile','connect-accept-counter-v1');

insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('71100000-0000-4000-8000-000000000009','elig_i','Eligibility I','dominant',false),
 ('71100000-0000-4000-8000-000000000010','elig_j','Eligibility J','slave',false);

select set_config('test.elig_j_public_id',
 (select public_id from public.profiles where id='71100000-0000-4000-8000-000000000010'),true);

set local role authenticated;
select set_config('request.jwt.claim.sub','71100000-0000-4000-8000-000000000009',true);
select set_config('test.counter_relationship',
 public.create_connect_invitation_by_public_id(current_setting('test.elig_j_public_id'),'dominant')::text,true);
select set_config('request.jwt.claim.sub','71100000-0000-4000-8000-000000000010',true);
select public.respond_to_relationship_invitation(
 current_setting('test.counter_relationship')::uuid,'counter','slave','dominant'
);

reset role;
update public.profile_consents
set withdrawn_at=clock_timestamp()
where user_id='71100000-0000-4000-8000-000000000010'
  and purpose='sensitive_profile' and withdrawn_at is null;

set local role authenticated;
select set_config('request.jwt.claim.sub','71100000-0000-4000-8000-000000000009',true);
select extensions.throws_ok(
 $sql$select public.respond_to_relationship_invitation(current_setting('test.counter_relationship')::uuid,'accept_counter')$sql$,
 'P0001',
 'Both participants must remain age-verified, consenting and unblocked',
 'accepting a counterproposal is rejected after either participant withdraws profile consent'
);

reset role;
select * from extensions.finish();
rollback;
