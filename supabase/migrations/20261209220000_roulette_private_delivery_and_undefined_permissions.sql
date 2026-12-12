-- Private Roulette delivery and symmetric permissions while a relationship is undecided.
alter table public.roulette_sessions
  add column if not exists delivery_mode text not null default 'chat',
  add column if not exists local_approved_at timestamptz;

alter table public.roulette_sessions
  drop constraint if exists roulette_sessions_delivery_mode_check;
alter table public.roulette_sessions
  add constraint roulette_sessions_delivery_mode_check
  check (delivery_mode in ('local','chat'));

-- Preserve only rounds that were actually delivered to chat. Every
-- undelivered result remains creator-private, regardless of its legacy status.
update public.roulette_sessions
set delivery_mode = case when task_sent_at is not null then 'chat' else 'local' end;

-- Legacy shared rounds that were still waiting for both participants have no
-- generated result to approve. Cancel them instead of leaving an unfinishable
-- local round behind after the new private-delivery rules take effect.
update public.roulette_sessions
set status='cancelled',resolved_at=coalesce(resolved_at,now())
where status='waiting' and delivery_mode='local' and task_sent_at is null;

create or replace function public.create_dominant_roulette_session(
  target_relationship_id uuid,
  target_category text,
  target_mode text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  caller_relation_role text;
  other_relation_role text;
  undecided boolean;
  chosen public.roulette_activity_pool%rowtype;
  new_session_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise')
     or target_mode not in ('remote','in_person') then
    raise exception 'Invalid Roulette category or context';
  end if;

  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;

  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;

  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  other_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.invitee_relation_role,'undefined')
    else coalesce(rel.initiator_relation_role,'undefined') end;
  undecided := coalesce(rel.initiator_relation_role,'undefined') = 'undefined'
    and coalesce(rel.invitee_relation_role,'undefined') = 'undefined';

  if not (undecided or (caller_relation_role = 'dominant'
      and other_relation_role in ('sub','slave'))) then
    raise exception 'Roulette is available to both participants while undecided, or to the assigned Top';
  end if;

  select * into chosen from public.roulette_activity_pool p
  where p.category = target_category and p.active = true
    and p.mode in (target_mode,'hybrid')
  order by random() limit 1;
  if not found then
    raise exception 'No Roulette activities available for this category and context';
  end if;

  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,
    duration_minutes,intensity,mode,completion_criteria,revealed_at,resolved_at,
    interaction_mode,display_mode,delivery_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,
    chosen.title,chosen.description,chosen.duration_minutes,chosen.intensity,
    chosen.mode,chosen.completion_criteria,now(),null,target_mode,'shared','local'
  ) returning id into new_session_id;

  return new_session_id;
end;
$$;

create or replace function public.approve_roulette_local_task(target_session_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  caller_role text;
  other_role text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.created_by <> auth.uid() or s.status <> 'revealed'
     or s.delivery_mode <> 'local' or s.task_sent_at is not null
     or s.interaction_mode <> 'in_person' or s.display_mode<>'shared' then
    raise exception 'Only the creator can approve an unsent local physical task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status <> 'active'
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  caller_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  other_role := case when auth.uid()=r.initiator_id
    then coalesce(r.invitee_relation_role,'undefined')
    else coalesce(r.initiator_relation_role,'undefined') end;

  if not (
    (coalesce(r.initiator_relation_role,'undefined')='undefined'
      and coalesce(r.invitee_relation_role,'undefined')='undefined')
    or (caller_role='dominant' and other_role in ('sub','slave'))
  ) then
    raise exception 'Only an equal undecided participant or the assigned Top may approve this task';
  end if;

  update public.roulette_sessions
  set local_approved_at=coalesce(local_approved_at,now())
  where id=target_session_id
  returning local_approved_at into s.local_approved_at;
  return s.local_approved_at;
end;
$$;

create or replace function public.approve_roulette_and_send_task(target_session_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  c public.chat_conversations%rowtype;
  caller_role text;
  other_role text;
  message_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.status <> 'revealed' or s.created_by <> auth.uid()
     or s.task_sent_at is not null or s.delivery_mode not in ('local','chat') or s.display_mode<>'shared' then
    raise exception 'Only the creator can explicitly send an unsent revealed task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status <> 'active'
     or auth.uid() not in (r.initiator_id,r.invitee_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  caller_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  other_role := case when auth.uid()=r.initiator_id
    then coalesce(r.invitee_relation_role,'undefined')
    else coalesce(r.initiator_relation_role,'undefined') end;

  if not (
    (coalesce(r.initiator_relation_role,'undefined')='undefined'
      and coalesce(r.invitee_relation_role,'undefined')='undefined')
    or (caller_role='dominant' and other_role in ('sub','slave'))
  ) then
    raise exception 'Only an equal undecided participant or the assigned Top may send this task';
  end if;

  select * into c from public.chat_conversations
  where relationship_id=s.relationship_id and status='active'
    and (requester_id=auth.uid() or recipient_id=auth.uid())
  order by created_at desc limit 1 for update;
  if not found then raise exception 'An active chat must be opened before sending a Roulette task'; end if;

  insert into public.chat_messages(conversation_id,sender_id,body,roulette_session_id)
  values (
    c.id,auth.uid(),
    'Roulette-opgave: ' || coalesce(s.title,'Aktivitet') || E'\n\n' ||
    coalesce(s.description,'') || E'\n\n' ||
    'Afslutningskriterium: ' || coalesce(s.completion_criteria,'Følg den aftalte opgave.') ||
    E'\n\n' || 'Varighed: ' || coalesce(s.duration_minutes::text,'Ikke angivet') || ' minutter.' ||
    case when nullif(s.task_options->>'clothing','') is not null
      then E'\nPåklædning: ' || (s.task_options->>'clothing') else '' end ||
    case when nullif(s.task_options->>'equipment','') is not null
      then E'\nRemedier: ' || (s.task_options->>'equipment') else '' end ||
    case when nullif(s.task_options->>'timeframe','') is not null
      then E'\nTidshorisont: ' || (s.task_options->>'timeframe') else '' end,
    s.id
  ) returning id into message_id;

  update public.roulette_sessions
  set delivery_mode='chat',dominant_approved_at=now(),task_sent_at=now()
  where id=target_session_id;

  return message_id;
end;
$$;

create or replace function public.update_dominant_roulette_options(
  target_session_id uuid,
  target_options jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  caller_role text;
  other_role text;
  normalized jsonb;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if coalesce(jsonb_typeof(target_options),'') <> 'object'
     or (target_options - array['clothing','equipment','timeframe']) <> '{}'::jsonb
     or coalesce(length(target_options->>'clothing'),0)>200
     or coalesce(length(target_options->>'equipment'),0)>200
     or coalesce(length(target_options->>'timeframe'),0)>40 then
    raise exception 'Invalid Roulette options';
  end if;

  normalized := jsonb_strip_nulls(jsonb_build_object(
    'clothing',nullif(btrim(target_options->>'clothing'),''),
    'equipment',nullif(btrim(target_options->>'equipment'),''),
    'timeframe',nullif(btrim(target_options->>'timeframe'),'')
  ));

  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.created_by<>auth.uid() or s.status<>'revealed'
     or s.task_sent_at is not null or s.delivery_mode not in ('local','chat') or s.display_mode<>'shared' then
    raise exception 'Only the creator may adjust an unsent Roulette task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status<>'active'
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  caller_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  other_role := case when auth.uid()=r.initiator_id
    then coalesce(r.invitee_relation_role,'undefined')
    else coalesce(r.initiator_relation_role,'undefined') end;

  if not (
    (coalesce(r.initiator_relation_role,'undefined')='undefined'
      and coalesce(r.invitee_relation_role,'undefined')='undefined')
    or (caller_role='dominant' and other_role in ('sub','slave'))
  ) then
    raise exception 'Only an equal undecided participant or the assigned Top may adjust this task';
  end if;

  update public.roulette_sessions set task_options=normalized where id=target_session_id;
  return normalized;
end;
$$;

-- An unapproved result is never exposed through the chat-side helper.
create or replace function public.get_my_pending_roulette_tasks(target_relationship_id uuid)
returns table(
  id uuid,title text,description text,completion_criteria text,
  duration_minutes integer,interaction_mode text,task_options jsonb,created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not public.is_relationship_participant(target_relationship_id) then
    raise exception 'Relationship participant required';
  end if;
  return;
end;
$$;

-- Local results are visible only to their creator. Chat-delivered results are
-- visible to Top/undecided participants; assigned Sub/Slave sees the chat message.
drop policy if exists "top and undefined participants read roulette sessions" on public.roulette_sessions;
drop policy if exists "participants read shared or own private roulette sessions" on public.roulette_sessions;
create policy "participants read delivered or own local roulette sessions"
on public.roulette_sessions
for select to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and exists (
    select 1 from public.relationships r
    where r.id=roulette_sessions.relationship_id
      and (
        (r.initiator_id=(select auth.uid()) and coalesce(r.initiator_relation_role,'undefined') not in ('sub','slave'))
        or (r.invitee_id=(select auth.uid()) and coalesce(r.invitee_relation_role,'undefined') not in ('sub','slave'))
      )
  )
  and (
    created_by=(select auth.uid())
    or (delivery_mode='chat' and display_mode<>'top_only')
  )
);

-- Central role predicate: both participants are full Roulette managers while
-- the relationship is genuinely undecided; otherwise only the assigned Top.
create or replace function public.can_manage_roulette_relationship(target_relationship_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.relationships r
    where r.id=target_relationship_id
      and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and (
        (coalesce(r.initiator_relation_role,'undefined')='undefined'
          and coalesce(r.invitee_relation_role,'undefined')='undefined')
        or (r.initiator_id=auth.uid()
          and coalesce(r.initiator_relation_role,'undefined')='dominant'
          and coalesce(r.invitee_relation_role,'undefined') in ('sub','slave'))
        or (r.invitee_id=auth.uid()
          and coalesce(r.invitee_relation_role,'undefined')='dominant'
          and coalesce(r.initiator_relation_role,'undefined') in ('sub','slave'))
      )
  );
$$;
revoke all on function public.can_manage_roulette_relationship(uuid) from public,anon;
grant execute on function public.can_manage_roulette_relationship(uuid) to authenticated;


-- SECURITY DEFINER RPCs must enforce the same local-only boundary themselves.
create or replace function public.get_my_roulette_state(target_session_id uuid)
returns table(is_ready boolean,my_decision text)
language plpgsql
security definer
set search_path = ''
as $$
declare s public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id for share;
  if not found or not public.is_relationship_participant(s.relationship_id)
     or (s.delivery_mode='local' and s.created_by<>auth.uid())
     or (s.display_mode='top_only' and s.created_by<>auth.uid())
     or not public.can_manage_roulette_relationship(s.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  return query select
    exists(select 1 from public.roulette_ready rr where rr.session_id=target_session_id and rr.user_id=auth.uid()),
    (select rp.decision from public.roulette_responses rp where rp.session_id=target_session_id and rp.user_id=auth.uid());
end;
$$;

create or replace function public.cancel_roulette_session(target_session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare s public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or not public.is_relationship_participant(s.relationship_id)
     or (s.delivery_mode='local' and s.created_by<>auth.uid())
     or (s.display_mode='top_only' and s.created_by<>auth.uid())
     or not public.can_manage_roulette_relationship(s.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if s.status not in ('waiting','revealed') then return false; end if;
  update public.roulette_sessions set status='cancelled',resolved_at=now() where id=target_session_id;
  return true;
end;
$$;

revoke all on function public.approve_roulette_local_task(uuid) from public,anon;
revoke all on function public.approve_roulette_and_send_task(uuid) from public,anon;
revoke all on function public.get_my_pending_roulette_tasks(uuid) from public,anon;
grant execute on function public.approve_roulette_local_task(uuid) to authenticated;
grant execute on function public.approve_roulette_and_send_task(uuid) to authenticated;
grant execute on function public.get_my_pending_roulette_tasks(uuid) to authenticated;

comment on column public.roulette_sessions.delivery_mode is
  'local keeps the result creator-private; chat is set only by the explicit send-to-chat approval RPC.';


-- In an undecided relationship, the recipient may accept or decline a task
-- delivered to chat. Once roles are fixed, only the assigned Sub/Slave responds.
create or replace function public.respond_to_dominant_roulette_task(
  target_session_id uuid,
  target_decision text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  recipient_role text;
  creator_role text;
  undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid task response'; end if;

  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.status<>'revealed' or s.delivery_mode<>'chat'
     or s.task_sent_at is null or s.created_by=auth.uid() then
    raise exception 'No delivered task is awaiting your response';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status<>'active'
     or auth.uid() not in (r.initiator_id,r.invitee_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'The relationship is no longer active';
  end if;

  undecided := coalesce(r.initiator_relation_role,'undefined')='undefined'
    and coalesce(r.invitee_relation_role,'undefined')='undefined';
  recipient_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  creator_role := case when s.created_by=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;

  if not (
    (undecided)
    or (creator_role='dominant' and recipient_role in ('sub','slave'))
  ) then
    raise exception 'Only the task recipient may respond';
  end if;

  update public.roulette_sessions set status=target_decision,resolved_at=now()
  where id=target_session_id;

  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision)
  on conflict (session_id,user_id) do update
    set decision=excluded.decision,responded_at=now();

  return target_decision;
end;
$$;

revoke all on function public.respond_to_dominant_roulette_task(uuid,text) from public,anon;
grant execute on function public.respond_to_dominant_roulette_task(uuid,text) to authenticated;


-- The legacy readiness/response APIs are also role-gated. Sub/Slave task
-- responses in the new flow happen in chat through respond_to_dominant_roulette_task.
create or replace function public.mark_roulette_ready(target_session_id uuid)
returns table(session_status text,activity_title text,activity_description text,activity_duration integer,activity_intensity text,activity_mode text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  ready_count integer;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or session_row.display_mode<>'shared' or session_row.delivery_mode<>'chat'
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
  end if;
  select * into relationship_row from public.relationships r
  where r.id=session_row.relationship_id for update;
  if not found or relationship_row.status<>'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  if session_row.status<>'waiting' then
    return query select session_row.status,
      case when session_row.status in ('revealed','accepted','declined') then session_row.title else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.description else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.duration_minutes else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.intensity else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.mode else null end;
    return;
  end if;
  insert into public.roulette_ready(session_id,user_id)
  values(target_session_id,auth.uid()) on conflict do nothing;
  select count(*) into ready_count from public.roulette_ready rr where rr.session_id=target_session_id;
  if ready_count=2 then
    select * into chosen from public.roulette_activity_pool p
    where p.category=session_row.category and p.active=true
      and p.mode in (session_row.interaction_mode,'hybrid')
    order by random() limit 1;
    if not found then raise exception 'No active Roulette activities for this category and context'; end if;
    update public.roulette_sessions s set
      status='revealed',activity_id=chosen.id,title=chosen.title,description=chosen.description,
      duration_minutes=chosen.duration_minutes,intensity=chosen.intensity,mode=chosen.mode,
      completion_criteria=chosen.completion_criteria,revealed_at=now()
    where s.id=target_session_id returning * into session_row;
  end if;
  return query select session_row.status,
    case when session_row.status='revealed' then session_row.title else null end,
    case when session_row.status='revealed' then session_row.description else null end,
    case when session_row.status='revealed' then session_row.duration_minutes else null end,
    case when session_row.status='revealed' then session_row.intensity else null end,
    case when session_row.status='revealed' then session_row.mode else null end;
end;
$$;

create or replace function public.respond_roulette(target_session_id uuid,target_decision text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  accepted_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid response'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or session_row.display_mode<>'shared'
     or session_row.delivery_mode<>'chat'
     or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
  end if;
  if session_row.status<>'revealed' then raise exception 'Roulette result is not awaiting a response'; end if;
  select * into relationship_row from public.relationships r
  where r.id=session_row.relationship_id for update;
  if not found or relationship_row.status<>'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision);
  if target_decision='declined' then
    update public.roulette_sessions set status='declined',resolved_at=now() where id=target_session_id;
    return 'declined';
  end if;
  select count(*) into accepted_count from public.roulette_responses rr
  where rr.session_id=target_session_id and rr.decision='accepted';
  if accepted_count=2 then
    update public.roulette_sessions set status='accepted',resolved_at=now() where id=target_session_id;
    return 'accepted';
  end if;
  return 'awaiting_other';
end;
$$;

create or replace function public.create_top_only_roulette_session(target_relationship_id uuid,target_category text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  new_session_id uuid;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise') then
    raise exception 'Invalid Roulette category';
  end if;
  select * into rel from public.relationships r where r.id=target_relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then
    raise exception 'An active, eligible relationship is required';
  end if;
  if not public.can_manage_roulette_relationship(target_relationship_id) then
    raise exception 'Only the assigned Top or an undecided participant may start private top-only Roulette';
  end if;
  select * into chosen from public.roulette_activity_pool p
  where p.category=target_category and p.active=true and p.mode in ('in_person','hybrid')
  order by random() limit 1;
  if not found then raise exception 'No physical Roulette activities in this category'; end if;
  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,duration_minutes,
    intensity,mode,completion_criteria,revealed_at,resolved_at,interaction_mode,display_mode,delivery_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,chosen.title,chosen.description,
    chosen.duration_minutes,chosen.intensity,chosen.mode,chosen.completion_criteria,now(),null,
    'in_person','top_only','local'
  ) returning id into new_session_id;
  return new_session_id;
end;
$$;

create or replace function public.confirm_top_only_roulette_session(target_session_id uuid,target_decision text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid decision'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or session_row.created_by<>auth.uid()
     or session_row.display_mode<>'top_only' or session_row.interaction_mode<>'in_person'
     or session_row.status<>'revealed' then
    raise exception 'Private physical Roulette result not found';
  end if;
  select * into rel from public.relationships r where r.id=session_row.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id)
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'An active, eligible relationship is required';
  end if;
  update public.roulette_sessions
  set status=target_decision,
      resolved_at=case when target_decision='declined' then now() else null end,
      top_only_confirmed_by=case when target_decision='accepted' then auth.uid() else null end,
      top_only_confirmed_at=case when target_decision='accepted' then now() else null end
  where id=target_session_id;
  return target_decision;
end;
$$;

comment on function public.can_manage_roulette_relationship(uuid) is
  'True only for either participant in a genuinely undecided relationship, or the assigned Dominant in a fixed Top/Sub or Top/Slave relationship.';

-- If an undecided participant created a private round and later accepts the
-- Sub/Slave role, that round must not become an invisible, permanently open
-- session. Cancel only their still-undelivered rounds when role permissions
-- become fixed; already-sent chat tasks remain in the conversation.
create or replace function public.cancel_private_roulette_when_creator_loses_access()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.initiator_relation_role is distinct from old.initiator_relation_role
     or new.invitee_relation_role is distinct from old.invitee_relation_role then
    update public.roulette_sessions s
    set status='cancelled',resolved_at=coalesce(s.resolved_at,now())
    where s.relationship_id=new.id
      and s.status in ('waiting','revealed')
      and s.delivery_mode='local'
      and s.task_sent_at is null
      and (
        (s.created_by=new.initiator_id and coalesce(new.initiator_relation_role,'undefined') in ('sub','slave'))
        or
        (s.created_by=new.invitee_id and coalesce(new.invitee_relation_role,'undefined') in ('sub','slave'))
      );
  end if;
  return new;
end;
$function$;

drop trigger if exists cancel_private_roulette_when_creator_loses_access on public.relationships;
create trigger cancel_private_roulette_when_creator_loses_access
after update of initiator_relation_role,invitee_relation_role on public.relationships
for each row execute function public.cancel_private_roulette_when_creator_loses_access();

revoke all on function public.cancel_private_roulette_when_creator_loses_access() from public,anon;


-- Save the creator's prerequisites atomically with the private spin, before the
-- generated activity can be displayed. The creator may still edit them later.
create or replace function public.create_dominant_roulette_session_with_options(
  target_relationship_id uuid,
  target_category text,
  target_mode text,
  target_options jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  normalized jsonb;
  new_session_id uuid;
begin
  if jsonb_typeof(target_options) <> 'object'
     or (target_options - array['clothing','equipment','timeframe']) <> '{}'::jsonb
     or coalesce(length(target_options->>'clothing'),0)>200
     or coalesce(length(target_options->>'equipment'),0)>200
     or coalesce(length(target_options->>'timeframe'),0)>40 then
    raise exception 'Invalid Roulette options';
  end if;

  normalized := jsonb_strip_nulls(jsonb_build_object(
    'clothing',nullif(btrim(target_options->>'clothing'),''),
    'equipment',nullif(btrim(target_options->>'equipment'),''),
    'timeframe',nullif(btrim(target_options->>'timeframe'),'')
  ));

  new_session_id := public.create_dominant_roulette_session(
    target_relationship_id,target_category,target_mode
  );
  update public.roulette_sessions
  set task_options=normalized
  where id=new_session_id and created_by=auth.uid();

  return new_session_id;
end;
$$;
revoke all on function public.create_dominant_roulette_session_with_options(uuid,text,text,jsonb) from public,anon;
grant execute on function public.create_dominant_roulette_session_with_options(uuid,text,text,jsonb) to authenticated;
