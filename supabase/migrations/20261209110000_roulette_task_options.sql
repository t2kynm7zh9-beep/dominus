-- Roulette options belong to the generated round and can be adjusted by
-- the relationship Dominant both before approval and after the spin.
alter table public.roulette_sessions
  add column if not exists task_options jsonb not null default '{}'::jsonb;

alter table public.roulette_sessions
  add constraint roulette_sessions_task_options_shape
  check (
    jsonb_typeof(task_options) = 'object'
    and (task_options - array['clothing','equipment','timeframe']) = '{}'::jsonb
    and coalesce(length(task_options->>'clothing'),0) <= 200
    and coalesce(length(task_options->>'equipment'),0) <= 200
    and coalesce(length(task_options->>'timeframe'),0) <= 40
  );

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
  normalized jsonb;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if jsonb_typeof(target_options) <> 'object'
     or (target_options - array['clothing','equipment','timeframe']) <> '{}'::jsonb
     or coalesce(length(target_options->>'clothing'),0) > 200
     or coalesce(length(target_options->>'equipment'),0) > 200
     or coalesce(length(target_options->>'timeframe'),0) > 40 then
    raise exception 'Invalid Roulette options';
  end if;

  normalized := jsonb_strip_nulls(jsonb_build_object(
    'clothing', nullif(btrim(target_options->>'clothing'),''),
    'equipment', nullif(btrim(target_options->>'equipment'),''),
    'timeframe', nullif(btrim(target_options->>'timeframe'),'')
  ));

  select * into s from public.roulette_sessions
  where id=target_session_id for update;
  if not found or s.status <> 'revealed' or s.task_sent_at is not null
     or s.display_mode <> 'shared' or s.created_by <> auth.uid() then
    raise exception 'Only the Dominant may adjust an unsent Roulette task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status <> 'active'
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id)
     or not (
       (r.initiator_id=auth.uid() and r.initiator_relation_role='dominant')
       or (r.invitee_id=auth.uid() and r.invitee_relation_role='dominant')
     ) then
    raise exception 'Only the assigned Dominant in an active relationship may adjust this task';
  end if;

  update public.roulette_sessions set task_options=normalized where id=target_session_id;
  return normalized;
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
  message_id uuid;
  message_body text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into s from public.roulette_sessions
  where id=target_session_id for update;
  if not found or s.status <> 'revealed' or s.display_mode <> 'shared'
     or s.created_by <> auth.uid() or s.task_sent_at is not null then
    raise exception 'Only the Dominant who created an unsent revealed task can approve it';
  end if;

  select * into r from public.relationships
  where id=s.relationship_id for update;
  if not found or r.status <> 'active'
     or auth.uid() not in (r.initiator_id,r.invitee_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id)
     or not (
       (r.initiator_id=auth.uid() and r.initiator_relation_role='dominant')
       or (r.invitee_id=auth.uid() and r.invitee_relation_role='dominant')
     ) then
    raise exception 'An active, age-verified relationship and its Dominant are required';
  end if;

  select * into c from public.chat_conversations
  where relationship_id=s.relationship_id and status='active'
    and (requester_id=auth.uid() or recipient_id=auth.uid())
  order by created_at desc limit 1 for update;
  if not found then raise exception 'An active chat must be opened before sending a Roulette task'; end if;

  message_body := 'Roulette-opgave: ' || coalesce(s.title,'Aktivitet') || E'\n\n' ||
    coalesce(s.description,'') || E'\n\n' ||
    'Afslutningskriterium: ' || coalesce(s.completion_criteria,'Følg den aftalte opgave.') ||
    E'\n\n' || 'Varighed: ' || coalesce(s.duration_minutes::text,'Ikke angivet') || ' minutter.';

  if nullif(s.task_options->>'clothing','') is not null then
    message_body := message_body || E'\n' || 'Påklædning: ' || (s.task_options->>'clothing');
  end if;
  if nullif(s.task_options->>'equipment','') is not null then
    message_body := message_body || E'\n' || 'Remedier: ' || (s.task_options->>'equipment');
  end if;
  if nullif(s.task_options->>'timeframe','') is not null then
    message_body := message_body || E'\n' || 'Tidshorisont: ' || (s.task_options->>'timeframe');
  end if;

  insert into public.chat_messages(conversation_id,sender_id,body)
  values(c.id,auth.uid(),message_body) returning id into message_id;

  update public.roulette_sessions
  set dominant_approved_at=now(), task_sent_at=now()
  where id=target_session_id;
  return message_id;
end;
$$;

revoke all on function public.update_dominant_roulette_options(uuid,jsonb) from public,anon;
grant execute on function public.update_dominant_roulette_options(uuid,jsonb) to authenticated;
revoke all on function public.approve_roulette_and_send_task(uuid) from public,anon;
grant execute on function public.approve_roulette_and_send_task(uuid) to authenticated;
