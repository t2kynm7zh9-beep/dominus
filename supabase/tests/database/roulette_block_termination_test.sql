begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(7);

insert into auth.users (
 id,aud,role,email,encrypted_password,email_confirmed_at,
 raw_app_meta_data,raw_user_meta_data,created_at,updated_at
) values
 ('70100000-0000-4000-8000-000000000001','authenticated','authenticated','roulette-stop-a@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('70100000-0000-4000-8000-000000000002','authenticated','authenticated','roulette-stop-b@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('70100000-0000-4000-8000-000000000003','authenticated','authenticated','roulette-stop-c@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now()),
 ('70100000-0000-4000-8000-000000000004','authenticated','authenticated','roulette-stop-d@example.test','',now(),'{"provider":"email","providers":["email"]}','{}',now(),now());

insert into public.age_assurance(user_id,provider,status,verified_at)
values
 ('70100000-0000-4000-8000-000000000001','test-fixture','verified',now()),
 ('70100000-0000-4000-8000-000000000002','test-fixture','verified',now()),
 ('70100000-0000-4000-8000-000000000003','test-fixture','verified',now()),
 ('70100000-0000-4000-8000-000000000004','test-fixture','verified',now());
insert into public.profile_consents(user_id,purpose,consent_text_version)
values
 ('70100000-0000-4000-8000-000000000001','sensitive_profile','roulette-stop-v1'),
 ('70100000-0000-4000-8000-000000000002','sensitive_profile','roulette-stop-v1'),
 ('70100000-0000-4000-8000-000000000003','sensitive_profile','roulette-stop-v1'),
 ('70100000-0000-4000-8000-000000000004','sensitive_profile','roulette-stop-v1');
insert into public.profiles(id,handle,display_name,role,is_visible)
values
 ('70100000-0000-4000-8000-000000000001','roulette_stop_a','Roulette Stop A','dominant',true),
 ('70100000-0000-4000-8000-000000000002','roulette_stop_b','Roulette Stop B','slave',true),
 ('70100000-0000-4000-8000-000000000003','roulette_stop_c','Roulette Stop C','dominant',true),
 ('70100000-0000-4000-8000-000000000004','roulette_stop_d','Roulette Stop D','slave',true);
insert into public.likes(sender_id,recipient_id)
values
 ('70100000-0000-4000-8000-000000000001','70100000-0000-4000-8000-000000000002'),
 ('70100000-0000-4000-8000-000000000002','70100000-0000-4000-8000-000000000001'),
 ('70100000-0000-4000-8000-000000000003','70100000-0000-4000-8000-000000000004'),
 ('70100000-0000-4000-8000-000000000004','70100000-0000-4000-8000-000000000003');

set local role authenticated;
select set_config('request.jwt.claim.sub','70100000-0000-4000-8000-000000000001',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('71100000-0000-4000-8000-000000000001',
 '70100000-0000-4000-8000-000000000001','70100000-0000-4000-8000-000000000002',
 'pending','dominant','slave');
select set_config('request.jwt.claim.sub','70100000-0000-4000-8000-000000000002',true);
update public.relationships set status='active'
where id='71100000-0000-4000-8000-000000000001';
select set_config('request.jwt.claim.sub','70100000-0000-4000-8000-000000000003',true);
insert into public.relationships(id,initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role)
values ('71100000-0000-4000-8000-000000000002',
 '70100000-0000-4000-8000-000000000003','70100000-0000-4000-8000-000000000004',
 'pending','dominant','slave');
select set_config('request.jwt.claim.sub','70100000-0000-4000-8000-000000000004',true);
update public.relationships set status='active'
where id='71100000-0000-4000-8000-000000000002';

reset role;
insert into public.roulette_sessions(
 id,relationship_id,created_by,category,status
) values (
 '72100000-0000-4000-8000-000000000001',
 '71100000-0000-4000-8000-000000000002',
 '70100000-0000-4000-8000-000000000003','discipline','waiting'
);

select set_config('request.jwt.claim.sub','70100000-0000-4000-8000-000000000001',true);
insert into public.roulette_sessions(
 id,relationship_id,created_by,category,status,activity_id,title,
 description,duration_minutes,intensity,mode,revealed_at,completion_criteria
)
select
 '72100000-0000-4000-8000-000000000002',
 '71100000-0000-4000-8000-000000000001',
 '70100000-0000-4000-8000-000000000001',
 p.category,'accepted',p.id,p.title,p.description,p.duration_minutes,
 p.intensity,p.mode,now(),p.completion_criteria
from public.roulette_activity_pool p
where p.active=true
order by p.id
limit 1;

set local role authenticated;
select set_config('request.jwt.claim.sub','70100000-0000-4000-8000-000000000003',true);
select extensions.ok(
 exists(select 1 from public.roulette_sessions where id='72100000-0000-4000-8000-000000000001' and status='waiting'),
 'waiting Roulette fixture exists before the block'
);
select set_config('request.jwt.claim.sub','70100000-0000-4000-8000-000000000001',true);
select extensions.ok(
 exists(select 1 from public.roulette_sessions where id='72100000-0000-4000-8000-000000000002'),
 'accepted Roulette fixture exists before the block'
);

set local role authenticated;
select set_config('request.jwt.claim.sub','70100000-0000-4000-8000-000000000002',true);
insert into public.blocks(blocker_id,blocked_id)
values ('70100000-0000-4000-8000-000000000002','70100000-0000-4000-8000-000000000001');
select set_config('request.jwt.claim.sub','70100000-0000-4000-8000-000000000004',true);
insert into public.blocks(blocker_id,blocked_id)
values ('70100000-0000-4000-8000-000000000004','70100000-0000-4000-8000-000000000003');

reset role;
select extensions.is(
 (select status from public.roulette_sessions where id='72100000-0000-4000-8000-000000000001'),
 'cancelled',
 'block immediately cancels a waiting Roulette session'
);
select extensions.is(
 (select status from public.roulette_sessions where id='72100000-0000-4000-8000-000000000002'),
 'stopped',
 'block immediately stops an accepted Roulette session'
);
select extensions.ok(
 (select resolved_at is not null from public.roulette_sessions where id='72100000-0000-4000-8000-000000000001')
 and (select resolved_at is not null from public.roulette_sessions where id='72100000-0000-4000-8000-000000000002'),
 'both Roulette sessions receive terminal timestamps'
);

set local role authenticated;
select set_config('request.jwt.claim.sub','70100000-0000-4000-8000-000000000002',true);
select extensions.is(
 public.end_relationship('71100000-0000-4000-8000-000000000001'),
 'ended',
 'participant can still end the relationship after block-triggered Roulette termination'
);
reset role;
select extensions.is(
 (select status from public.relationships where id='71100000-0000-4000-8000-000000000001'),
 'ended',
 'relationship status is persisted as ended'
);

select * from extensions.finish();
rollback;
