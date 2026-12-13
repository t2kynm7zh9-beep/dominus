-- Enforce the shared boundary filter at the Roulette reveal and acceptance points.
-- No client-side filtering is trusted for safety.

create or replace function public.mark_roulette_ready(target_session_id uuid)
returns table(session_status text, activity_title text, activity_description text, activity_duration integer, activity_intensity text, activity_mode text)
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
  where s.id = target_session_id for update;
  if not found or session_row.display_mode <> 'shared'
     or session_row.delivery_mode <> 'chat'
     or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
  end if;

  select * into relationship_row from public.relationships r
  where r.id = session_row.relationship_id for update;
  if not found or relationship_row.status <> 'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;

  if session_row.status <> 'waiting' then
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

  select count(*) into ready_count
  from public.roulette_ready rr
  where rr.session_id = target_session_id;

  if ready_count = 2 then
    select * into chosen
    from public.roulette_activity_pool p
    where p.category = session_row.category
      and p.active = true
      and p.mode in (session_row.interaction_mode,'hybrid')
      and public.is_roulette_activity_allowed(
        p.id, relationship_row.initiator_id, relationship_row.invitee_id
      )
    order by random()
    limit 1;

    if not found then
      raise exception 'No reviewed Roulette activity fits both active boundary profiles';
    end if;

    update public.roulette_sessions s set
      status='revealed',
      activity_id=chosen.id,
      title=chosen.title,
      description=chosen.description,
      duration_minutes=chosen.duration_minutes,
      intensity=chosen.intensity,
      mode=chosen.mode,
      completion_criteria=chosen.completion_criteria,
      revealed_at=clock_timestamp()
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

create or replace function public.respond_roulette(target_session_id uuid, target_decision text)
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
  if not found or session_row.display_mode <> 'shared'
     or session_row.delivery_mode <> 'chat'
     or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
  end if;
  if session_row.status <> 'revealed' then
    raise exception 'Roulette result is not awaiting a response';
  end if;

  if target_decision = 'accepted' then
    select * into relationship_row from public.relationships r
    where r.id = session_row.relationship_id for update;
    if not found or relationship_row.status <> 'active'
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id) then
      raise exception 'Both verified adults must remain in an active relationship';
    end if;

    if not public.is_roulette_activity_allowed(
      session_row.activity_id,
      relationship_row.initiator_id,
      relationship_row.invitee_id
    ) then
      update public.roulette_sessions
      set status='cancelled',resolved_at=clock_timestamp()
      where id=target_session_id;
      return 'cancelled';
    end if;
  end if;

  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision);

  if target_decision='declined' then
    update public.roulette_sessions
    set status='declined',resolved_at=clock_timestamp()
    where id=target_session_id;
    return 'declined';
  end if;

  select count(*) into accepted_count
  from public.roulette_responses rr
  where rr.session_id=target_session_id and rr.decision='accepted';

  if accepted_count=2 then
    update public.roulette_sessions
    set status='accepted',resolved_at=clock_timestamp()
    where id=target_session_id;
    return 'accepted';
  end if;

  return 'awaiting_other';
end;
$$;

comment on function public.mark_roulette_ready(uuid) is
  'Reveals only activities that pass the server-side boundary filter for both relationship participants.';
comment on function public.respond_roulette(uuid,text) is
  'Requires a fresh boundary check before acceptance; either participant can still decline.';
