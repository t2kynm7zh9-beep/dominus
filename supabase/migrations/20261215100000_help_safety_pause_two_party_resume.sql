-- Independent Help safety pause.
-- Either participant may stop all relationship activity immediately. Unlike the
-- ordinary Top-governed pause, resumption requires a request by one participant
-- and explicit confirmation by the other participant.

alter table public.relationships
  add column if not exists safety_pause_by uuid references auth.users(id) on delete set null,
  add column if not exists safety_pause_resume_requested_by uuid references auth.users(id) on delete set null;

comment on column public.relationships.safety_pause_by is
  'Non-null only when paused through the independent participant-initiated Help safety pause.';
comment on column public.relationships.safety_pause_resume_requested_by is
  'Participant who requested mutual resumption of a Help safety pause; the other participant must confirm.';

create or replace function public.guard_relationship_state()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  safety_rpc boolean;
begin
  safety_rpc := coalesce(current_setting('dominus.safety_pause_rpc', true), '') = old.id::text;

  if tg_op = 'INSERT' then
    if new.initiator_id <> auth.uid()
       or new.status <> 'pending'
       or new.accepted_at is not null
       or new.ended_at is not null
       or new.safety_pause_by is not null
       or new.safety_pause_resume_requested_by is not null then
      raise exception 'Relationship invitations must be created by the initiator in pending state';
    end if;
    return new;
  end if;

  if new.id is distinct from old.id
     or new.initiator_id is distinct from old.initiator_id
     or new.invitee_id is distinct from old.invitee_id
     or new.created_at is distinct from old.created_at then
    raise exception 'Relationship identity is immutable';
  end if;

  if (new.safety_pause_by is distinct from old.safety_pause_by
      or new.safety_pause_resume_requested_by is distinct from old.safety_pause_resume_requested_by)
     and not safety_rpc then
    raise exception 'Safety-pause state must be changed through the Help safety controls';
  end if;

  if new.initiator_relation_role is distinct from old.initiator_relation_role
     or new.invitee_relation_role is distinct from old.invitee_relation_role then
    if old.status='active' and new.status='active' then
      if not exists (
        select 1 from public.relationship_role_change_requests q
        where q.relationship_id=old.id
          and q.status='approved'
          and q.responded_by=auth.uid()
          and q.requested_by<>auth.uid()
          and q.applied_at is null
          and q.requested_initiator_role=new.initiator_relation_role
          and q.requested_invitee_role=new.invitee_relation_role
      ) then
        raise exception 'A role change requires explicit approval by the other participant';
      end if;
    elsif old.status <> 'pending'
       or new.status not in ('active','counter_proposed')
       or auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee may set the final role pairing while accepting';
    end if;
  end if;

  if new.status is distinct from old.status
     and new.status in ('active','counter_proposed') then
    if not public.is_age_verified(old.initiator_id)
       or not public.is_age_verified(old.invitee_id)
       or not public.has_active_profile_consent(old.initiator_id)
       or not public.has_active_profile_consent(old.invitee_id)
       or not public.can_access_relationship_content(old.id)
       or exists (
         select 1 from public.blocks b
         where (b.blocker_id=old.initiator_id and b.blocked_id=old.invitee_id)
            or (b.blocker_id=old.invitee_id and b.blocked_id=old.initiator_id)
       ) then
      raise exception 'Both participants must remain age-verified, consenting and unblocked';
    end if;
  end if;

  if new.status = old.status then
    if new.accepted_at is distinct from old.accepted_at
       or new.ended_at is distinct from old.ended_at then
      raise exception 'Relationship timestamps are system-managed';
    end if;
    if new.initiator_relation_role is distinct from old.initiator_relation_role
       or new.invitee_relation_role is distinct from old.invitee_relation_role then
      if old.status <> 'active' then
        raise exception 'Relationship roles cannot change without an explicit response';
      end if;
    end if;
    return new;
  end if;

  if old.status = 'pending' and new.status = 'active' then
    if auth.uid() <> old.invitee_id then raise exception 'Only the invitee can accept a relationship invitation'; end if;
    new.accepted_at := now(); new.ended_at := null;
  elsif old.status = 'pending' and new.status = 'counter_proposed' then
    if auth.uid() <> old.invitee_id then raise exception 'Only the invitee can counter a relationship invitation'; end if;
    new.accepted_at := null; new.ended_at := null;
  elsif old.status = 'counter_proposed' and new.status = 'active' then
    if auth.uid() <> old.initiator_id then raise exception 'Only the original proposer can accept a counterproposal'; end if;
    new.accepted_at := now(); new.ended_at := null;
  elsif old.status = 'pending' and new.status = 'declined' then
    if auth.uid() <> old.invitee_id then raise exception 'Only the invitee can decline a relationship invitation'; end if;
    new.accepted_at := null; new.ended_at := now();
  elsif old.status = 'counter_proposed' and new.status = 'declined' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can decline a counterproposal'; end if;
    new.accepted_at := null; new.ended_at := now();
  elsif old.status = 'pending' and new.status = 'cancelled' then
    if auth.uid() <> old.initiator_id then raise exception 'Only the initiator can cancel a pending relationship invitation'; end if;
    new.accepted_at := null; new.ended_at := now();
  elsif old.status = 'active' and new.status = 'paused' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can change its state';
    end if;
    if new.safety_pause_by is not null then
      if not safety_rpc or new.safety_pause_by is distinct from auth.uid()
         or new.safety_pause_resume_requested_by is not null then
        raise exception 'A safety pause must be initiated by the authenticated participant through Help';
      end if;
    elsif not (
      (auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (
        coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined'
        and auth.uid() in (old.initiator_id,old.invitee_id)
      )
    ) then
      raise exception 'Only the assigned Top or a participant in an undecided relationship may pause it';
    end if;
  elsif old.status = 'active' and new.status = 'ended' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can end it'; end if;
    new.ended_at := now();
  elsif old.status = 'paused' and new.status = 'active' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can resume it'; end if;
    if old.safety_pause_by is not null then
      if not safety_rpc
         or old.safety_pause_resume_requested_by is null
         or old.safety_pause_resume_requested_by = auth.uid()
         or new.safety_pause_by is not null
         or new.safety_pause_resume_requested_by is not null then
        raise exception 'A safety pause can only end after the other participant confirms resumption';
      end if;
    elsif not (
      (auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (
        coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined'
        and auth.uid() in (old.initiator_id,old.invitee_id)
      )
    ) then
      raise exception 'Only the assigned Top or a participant in an undecided relationship may resume it';
    end if;
    new.ended_at := null;
  elsif old.status = 'paused' and new.status = 'ended' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can end it'; end if;
    new.ended_at := now();
  else
    raise exception 'Invalid relationship state transition';
  end if;
  return new;
end;
$$;

revoke all on function public.guard_relationship_state() from public, anon, authenticated;

create or replace function public.activate_relationship_safety_pause(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Relationship participant access required';
  end if;
  if rel.status <> 'active' then
    raise exception 'Only an active relationship can enter a safety pause';
  end if;
  perform set_config('dominus.safety_pause_rpc',rel.id::text,true);
  update public.relationships
     set status='paused',
         safety_pause_by=auth.uid(),
         safety_pause_resume_requested_by=null
   where id=rel.id;
  return 'paused';
end;
$$;

create or replace function public.request_relationship_safety_resume(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Relationship participant access required';
  end if;
  if rel.status <> 'paused' or rel.safety_pause_by is null then
    raise exception 'There is no active Help safety pause';
  end if;
  if rel.safety_pause_resume_requested_by is not null then
    if rel.safety_pause_resume_requested_by=auth.uid() then return 'awaiting_other_participant'; end if;
    raise exception 'The other participant has already requested resumption';
  end if;
  perform set_config('dominus.safety_pause_rpc',rel.id::text,true);
  update public.relationships
     set safety_pause_resume_requested_by=auth.uid()
   where id=rel.id;
  return 'awaiting_other_participant';
end;
$$;

create or replace function public.confirm_relationship_safety_resume(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Relationship participant access required';
  end if;
  if rel.status <> 'paused' or rel.safety_pause_by is null
     or rel.safety_pause_resume_requested_by is null
     or rel.safety_pause_resume_requested_by=auth.uid() then
    raise exception 'The other participant must request resumption first';
  end if;
  perform set_config('dominus.safety_pause_rpc',rel.id::text,true);
  update public.relationships
     set status='active',
         safety_pause_by=null,
         safety_pause_resume_requested_by=null
   where id=rel.id;
  return 'active';
end;
$$;

revoke all on function public.activate_relationship_safety_pause(uuid) from public, anon;
revoke all on function public.request_relationship_safety_resume(uuid) from public, anon;
revoke all on function public.confirm_relationship_safety_resume(uuid) from public, anon;
grant execute on function public.activate_relationship_safety_pause(uuid) to authenticated;
grant execute on function public.request_relationship_safety_resume(uuid) to authenticated;
grant execute on function public.confirm_relationship_safety_resume(uuid) to authenticated;

