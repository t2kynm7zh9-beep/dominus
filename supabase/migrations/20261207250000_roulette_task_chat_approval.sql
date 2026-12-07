-- Dominant approval sends the task into the existing relationship chat.
alter table public.roulette_sessions
  add column if not exists dominant_approved_at timestamptz,
  add column if not exists task_sent_at timestamptz;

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
  message_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into s from public.roulette_sessions
  where id = target_session_id for update;
  if not found or s.status <> 'revealed' or s.display_mode <> 'shared'
     or s.created_by <> auth.uid() then
    raise exception 'Only the Dominant who created a revealed shared task can approve it';
  end if;

  select * into r from public.relationships
  where id = s.relationship_id for update;
  if not found or r.status <> 'active'
     or auth.uid() not in (r.initiator_id,r.invitee_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  if not (
    (r.initiator_id = auth.uid() and r.initiator_relation_role = 'dominant')
    or (r.invitee_id = auth.uid() and r.invitee_relation_role = 'dominant')
  ) then
    raise exception 'Only the assigned Dominant can approve this task';
  end if;

  if s.task_sent_at is not null then
    raise exception 'This task has already been sent';
  end if;

  select * into c from public.chat_conversations
  where relationship_id = s.relationship_id and status = 'active'
    and (requester_id = auth.uid() or recipient_id = auth.uid())
  order by created_at desc limit 1 for update;

  if not found then
    raise exception 'An active chat must be opened before sending a Roulette task';
  end if;

  insert into public.chat_messages(conversation_id,sender_id,body)
  values (
    c.id,
    auth.uid(),
    'Roulette-opgave: ' || coalesce(s.title,'Aktivitet') || E'\n\n' ||
    coalesce(s.description,'') || E'\n\n' ||
    'Afslutningskriterium: ' || coalesce(s.completion_criteria,'Følg den aftalte opgave.') ||
    E'\n\n' || 'Varighed: ' || coalesce(s.duration_minutes::text,'Ikke angivet') || ' minutter.'
  ) returning id into message_id;

  update public.roulette_sessions
  set dominant_approved_at = now(), task_sent_at = now()
  where id = target_session_id;

  return message_id;
end;
$$;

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
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then
    raise exception 'Invalid task response';
  end if;

  select * into s from public.roulette_sessions
  where id = target_session_id for update;
  if not found or s.status <> 'revealed' or s.task_sent_at is null then
    raise exception 'No sent task is awaiting your response';
  end if;

  select * into r from public.relationships
  where id = s.relationship_id for update;
  if not found or r.status <> 'active'
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'The relationship is no longer active';
  end if;

  if not (
    (r.initiator_id = auth.uid() and r.initiator_relation_role in ('sub','slave'))
    or (r.invitee_id = auth.uid() and r.invitee_relation_role in ('sub','slave'))
  ) then
    raise exception 'Only the assigned Sub can respond to this task';
  end if;

  update public.roulette_sessions
  set status = target_decision, resolved_at = now()
  where id = target_session_id;

  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision)
  on conflict (session_id,user_id) do update
    set decision = excluded.decision, responded_at = now();

  return target_decision;
end;
$$;

revoke all on function public.approve_roulette_and_send_task(uuid) from public,anon;
revoke all on function public.respond_to_dominant_roulette_task(uuid,text) from public,anon;
grant execute on function public.approve_roulette_and_send_task(uuid) to authenticated;
grant execute on function public.respond_to_dominant_roulette_task(uuid,text) to authenticated;
