-- Shared Roulette soft-boundary review.
-- Each participant may review only their own soft conflicts after both have
-- independently marked themselves ready. Hard conflicts and local/top-only
-- physical approvals remain fail-closed.

create or replace function public.get_my_shared_roulette_soft_boundary_review(target_session_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  profile_version_now integer;
  catalog_version_now integer;
  conflicts jsonb;
  approval public.participant_roulette_soft_boundary_approvals%rowtype;
  ready_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into s from public.roulette_sessions
  where id=target_session_id;
  if not found or s.status <> 'revealed'
     or s.display_mode <> 'shared'
     or s.delivery_mode <> 'chat'
     or s.task_sent_at is not null then
    raise exception 'No shared Roulette result is awaiting personal review';
  end if;

  select count(*) into ready_count
  from public.roulette_ready rr where rr.session_id=s.id;
  if ready_count <> 2 then
    raise exception 'Both participants must independently be ready before review';
  end if;

  select * into r from public.relationships
  where id=s.relationship_id and status='active'
    and auth.uid() in (initiator_id,invitee_id);
  if not found or not public.can_access_relationship_content(s.relationship_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id)
     or not public.is_roulette_activity_hard_allowed(s.activity_id,r.initiator_id,r.invitee_id) then
    raise exception 'The shared result is not eligible for soft-boundary review';
  end if;

  select p.version,p.catalog_version into profile_version_now,catalog_version_now
  from public.participant_boundary_profiles p
  where p.user_id=auth.uid() and p.status='active';
  if profile_version_now is null then
    raise exception 'An active boundary profile is required';
  end if;

  conflicts := public.roulette_soft_boundary_conflicts(s.activity_id,auth.uid());
  select * into approval
  from public.participant_roulette_soft_boundary_approvals a
  where a.session_id=s.id and a.user_id=auth.uid();

  return jsonb_build_object(
    'session_id',s.id,
    'activity_id',s.activity_id,
    'required',jsonb_array_length(conflicts)>0,
    'conflicts',conflicts,
    'approved',approval.session_id is not null
      and approval.activity_id=s.activity_id
      and approval.catalog_version=catalog_version_now
      and approval.profile_version=profile_version_now
      and approval.conflict_snapshot=conflicts
      and approval.consent_text_version='dominus-soft-boundary-2026-12-v1'
      and approval.expires_at>statement_timestamp(),
    'approved_at',case when approval.session_id is not null then approval.approved_at else null end,
    'expires_at',case when approval.session_id is not null then approval.expires_at else null end
  );
end;
$$;

create or replace function public.approve_my_shared_roulette_soft_boundary(target_session_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  profile_version_now integer;
  catalog_version_now integer;
  conflicts jsonb;
  approved_until timestamptz;
  ready_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into s from public.roulette_sessions
  where id=target_session_id for update;
  if not found or s.status <> 'revealed'
     or s.display_mode <> 'shared'
     or s.delivery_mode <> 'chat'
     or s.task_sent_at is not null then
    raise exception 'No shared Roulette result is awaiting personal approval';
  end if;

  select count(*) into ready_count
  from public.roulette_ready rr where rr.session_id=s.id;
  if ready_count <> 2 then
    raise exception 'Both participants must independently be ready before approval';
  end if;

  select * into r from public.relationships
  where id=s.relationship_id and status='active'
    and auth.uid() in (initiator_id,invitee_id) for update;
  if not found or not public.can_access_relationship_content(s.relationship_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id)
     or not public.is_roulette_activity_hard_allowed(s.activity_id,r.initiator_id,r.invitee_id) then
    raise exception 'The shared result is not eligible for soft-boundary approval';
  end if;

  select p.version,p.catalog_version into profile_version_now,catalog_version_now
  from public.participant_boundary_profiles p
  where p.user_id=auth.uid() and p.status='active';
  if profile_version_now is null then
    raise exception 'An active boundary profile is required';
  end if;

  conflicts := public.roulette_soft_boundary_conflicts(s.activity_id,auth.uid());
  if jsonb_array_length(conflicts)=0 then
    raise exception 'No soft-boundary conflict requires approval';
  end if;

  approved_until := clock_timestamp() + interval '15 minutes';
  insert into public.participant_roulette_soft_boundary_approvals(
    session_id,user_id,activity_id,catalog_version,profile_version,
    conflict_snapshot,consent_text_version,approved_at,expires_at
  ) values (
    s.id,auth.uid(),s.activity_id,catalog_version_now,profile_version_now,
    conflicts,'dominus-soft-boundary-2026-12-v1',clock_timestamp(),approved_until
  )
  on conflict (session_id,user_id) do update set
    activity_id=excluded.activity_id,
    catalog_version=excluded.catalog_version,
    profile_version=excluded.profile_version,
    conflict_snapshot=excluded.conflict_snapshot,
    consent_text_version=excluded.consent_text_version,
    approved_at=excluded.approved_at,
    expires_at=excluded.expires_at;

  insert into public.participant_roulette_soft_boundary_approval_events(
    session_id,user_id,event_type,activity_id,catalog_version,profile_version,
    conflict_snapshot,consent_text_version,occurred_at,expires_at
  ) values (
    s.id,auth.uid(),'approved',s.activity_id,catalog_version_now,profile_version_now,
    conflicts,'dominus-soft-boundary-2026-12-v1',clock_timestamp(),approved_until
  );
  return approved_until;
end;
$$;

revoke all on function public.get_my_shared_roulette_soft_boundary_review(uuid) from public,anon;
revoke all on function public.approve_my_shared_roulette_soft_boundary(uuid) from public,anon;
grant execute on function public.get_my_shared_roulette_soft_boundary_review(uuid) to authenticated;
grant execute on function public.approve_my_shared_roulette_soft_boundary(uuid) to authenticated;

-- Reveal only after both participants are ready. Soft conflicts may now be
-- presented for their own review; hard conflicts still cannot enter the pool.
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
  from public.roulette_ready rr where rr.session_id=target_session_id;

  if ready_count = 2 then
    select * into chosen
    from public.roulette_activity_pool p
    where p.category=session_row.category
      and p.active=true
      and p.mode in (session_row.interaction_mode,'hybrid')
      and public.is_roulette_activity_hard_allowed(
        p.id,relationship_row.initiator_id,relationship_row.invitee_id
      )
    order by random()
    limit 1;

    if not found then
      raise exception 'No reviewed Roulette activity fits both participants hard boundaries';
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

-- The shared accept path must defer soft-boundary decisions to the central
-- commit trigger, which verifies a current, independent approval from each
-- participant whose own soft boundary is crossed.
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

  if target_decision='accepted' then
    select * into relationship_row from public.relationships r
    where r.id=session_row.relationship_id for update;
    if not found or relationship_row.status <> 'active'
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id) then
      raise exception 'Both verified adults must remain in an active relationship';
    end if;
    if not public.is_roulette_activity_hard_allowed(
      session_row.activity_id,relationship_row.initiator_id,relationship_row.invitee_id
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
  'Reveals shared activities that pass both hard-boundary checks; each participant independently reviews and approves their own soft conflicts before acceptance.';
comment on function public.respond_roulette(uuid,text) is
  'Allows soft-boundary shared results to be answered only after the central commit guard verifies both participants own current approvals.';
