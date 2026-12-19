begin;

-- Keep the existing relationship guard's complete lifecycle, role-change,
-- age/consent, and durable block checks. Only replace Help safety-pause
-- authority and remove the obsolete mutual-resumption state.
drop function if exists public.cancel_relationship_safety_resume_request(uuid);
drop function if exists public.confirm_relationship_safety_resume(uuid);
drop function if exists public.request_relationship_safety_resume(uuid);

create or replace function public.guard_relationship_state()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  safety_rpc boolean;
begin
  if tg_op = 'INSERT' then
    if new.initiator_id <> auth.uid()
       or new.status <> 'pending'
       or new.accepted_at is not null
       or new.ended_at is not null
       or new.safety_pause_by is not null then
      raise exception 'Relationship invitations must be created by the initiator in pending state';
    end if;
    return new;
  end if;

  safety_rpc := coalesce(current_setting('dominus.safety_pause_rpc', true), '') = old.id::text;

  if new.id is distinct from old.id
     or new.initiator_id is distinct from old.initiator_id
     or new.invitee_id is distinct from old.invitee_id
     or new.created_at is distinct from old.created_at then
    raise exception 'Relationship identity is immutable';
  end if;

  if new.safety_pause_by is distinct from old.safety_pause_by
     and not safety_rpc then
    raise exception 'Safety-pause state must be changed through the Help safety controls';
  end if;

  if new.initiator_relation_role is distinct from old.initiator_relation_role
     or new.invitee_relation_role is distinct from old.invitee_relation_role then
    if old.status = 'active' and new.status = 'active' then
      if not exists (
        select 1 from public.relationship_role_change_requests q
        where q.relationship_id = old.id
          and q.status = 'approved'
          and q.responded_by = auth.uid()
          and q.requested_by <> auth.uid()
          and q.applied_at is null
          and q.requested_initiator_role = new.initiator_relation_role
          and q.requested_invitee_role = new.invitee_relation_role
      ) then
        raise exception 'A role change requires explicit approval by the other participant';
      end if;
    elsif old.status <> 'pending'
       or new.status not in ('active', 'counter_proposed')
       or auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee may set the final role pairing while accepting';
    end if;
  end if;

  if new.status is distinct from old.status
     and new.status in ('active', 'counter_proposed') then
    if not public.is_age_verified(old.initiator_id)
       or not public.is_age_verified(old.invitee_id)
       or not public.has_active_profile_consent(old.initiator_id)
       or not public.has_active_profile_consent(old.invitee_id)
       or not public.can_access_relationship_content(old.id)
       or exists (
         select 1 from public.blocks b
         where (b.blocker_id = old.initiator_id and b.blocked_id = old.invitee_id)
            or (b.blocker_id = old.invitee_id and b.blocked_id = old.initiator_id)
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
    if auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee can accept a relationship invitation';
    end if;
    new.accepted_at := now();
    new.ended_at := null;
  elsif old.status = 'pending' and new.status = 'counter_proposed' then
    if auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee can counter a relationship invitation';
    end if;
    new.accepted_at := null;
    new.ended_at := null;
  elsif old.status = 'counter_proposed' and new.status = 'active' then
    if auth.uid() <> old.initiator_id then
      raise exception 'Only the original proposer can accept a counterproposal';
    end if;
    new.accepted_at := now();
    new.ended_at := null;
  elsif old.status = 'pending' and new.status = 'declined' then
    if auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee can decline a relationship invitation';
    end if;
    new.accepted_at := null;
    new.ended_at := now();
  elsif old.status = 'counter_proposed' and new.status = 'declined' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can decline a counterproposal';
    end if;
    new.accepted_at := null;
    new.ended_at := now();
  elsif old.status = 'pending' and new.status = 'cancelled' then
    if auth.uid() <> old.initiator_id then
      raise exception 'Only the initiator can cancel a pending relationship invitation';
    end if;
    new.accepted_at := null;
    new.ended_at := now();
  elsif old.status = 'active' and new.status = 'paused' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can change its state';
    end if;
    if new.safety_pause_by is not null
       and (not safety_rpc or new.safety_pause_by is distinct from auth.uid()) then
      raise exception 'A Help safety pause must be activated through its authorized control';
    end if;
    if not (
      (auth.uid() = old.initiator_id and old.initiator_relation_role = 'dominant')
      or (auth.uid() = old.invitee_id and old.invitee_relation_role = 'dominant')
      or (
        coalesce(old.initiator_relation_role, 'undefined') = 'undefined'
        and coalesce(old.invitee_relation_role, 'undefined') = 'undefined'
        and auth.uid() in (old.initiator_id, old.invitee_id)
      )
    ) then
      raise exception 'Only the assigned Top or a participant in an undecided relationship may pause it';
    end if;
  elsif old.status = 'active' and new.status = 'ended' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can end it';
    end if;
    new.ended_at := now();
  elsif old.status = 'paused' and new.status = 'active' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can resume it';
    end if;
    if old.safety_pause_by is not null
       and (not safety_rpc or new.safety_pause_by is not null) then
      raise exception 'A Help safety pause must be resumed through its authorized control';
    end if;
    if not (
      (auth.uid() = old.initiator_id and old.initiator_relation_role = 'dominant')
      or (auth.uid() = old.invitee_id and old.invitee_relation_role = 'dominant')
      or (
        coalesce(old.initiator_relation_role, 'undefined') = 'undefined'
        and coalesce(old.invitee_relation_role, 'undefined') = 'undefined'
        and auth.uid() in (old.initiator_id, old.invitee_id)
      )
    ) then
      raise exception 'Only the assigned Top or a participant in an undecided relationship may resume it';
    end if;
    new.ended_at := null;
  elsif old.status = 'paused' and new.status = 'ended' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can end it';
    end if;
    new.ended_at := now();
  else
    raise exception 'Invalid relationship state transition';
  end if;

  return new;
end;
$$;

alter table public.relationships
  drop column if exists safety_pause_resume_requested_by;

create or replace function public.activate_relationship_safety_pause(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
begin
  select * into rel
  from public.relationships
  where id = target_relationship_id
    and auth.uid() in (initiator_id, invitee_id)
  for update;

  if not found then
    raise exception 'Relationship not found or access denied';
  end if;
  if rel.status <> 'active' then
    raise exception 'Only an active relationship can enter a safety pause';
  end if;
  if not (
    (auth.uid() = rel.initiator_id and rel.initiator_relation_role = 'dominant')
    or (auth.uid() = rel.invitee_id and rel.invitee_relation_role = 'dominant')
    or (
      coalesce(rel.initiator_relation_role, 'undefined') = 'undefined'
      and coalesce(rel.invitee_relation_role, 'undefined') = 'undefined'
    )
  ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may activate a safety pause';
  end if;

  perform pg_catalog.set_config('dominus.safety_pause_rpc', target_relationship_id::text, true);
  update public.relationships
  set status = 'paused', safety_pause_by = auth.uid()
  where id = target_relationship_id;

  return 'paused';
end;
$$;

create or replace function public.resume_relationship_safety_pause(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
begin
  select * into rel
  from public.relationships
  where id = target_relationship_id
    and auth.uid() in (initiator_id, invitee_id)
  for update;

  if not found then
    raise exception 'Relationship not found or access denied';
  end if;
  if rel.status <> 'paused' or rel.safety_pause_by is null then
    raise exception 'No active Help safety pause exists for this relationship';
  end if;
  if not (
    (auth.uid() = rel.initiator_id and rel.initiator_relation_role = 'dominant')
    or (auth.uid() = rel.invitee_id and rel.invitee_relation_role = 'dominant')
    or (
      coalesce(rel.initiator_relation_role, 'undefined') = 'undefined'
      and coalesce(rel.invitee_relation_role, 'undefined') = 'undefined'
    )
  ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may resume a safety pause';
  end if;

  perform pg_catalog.set_config('dominus.safety_pause_rpc', target_relationship_id::text, true);
  update public.relationships
  set status = 'active', safety_pause_by = null
  where id = target_relationship_id;

  return 'active';
end;
$$;

revoke all on function public.activate_relationship_safety_pause(uuid) from public, anon;
grant execute on function public.activate_relationship_safety_pause(uuid) to authenticated;
revoke all on function public.resume_relationship_safety_pause(uuid) from public, anon;
grant execute on function public.resume_relationship_safety_pause(uuid) to authenticated;

comment on function public.activate_relationship_safety_pause(uuid) is
  'Activates the Help safety pause for the assigned Top, or either participant while both relationship roles are undefined.';
comment on function public.resume_relationship_safety_pause(uuid) is
  'Resumes a Help safety pause for the assigned Top, or either participant while both relationship roles are undefined.';
comment on column public.relationships.safety_pause_by is
  'Actor who activated the Help safety pause; only the assigned Top or either participant in an undecided relationship may activate or resume it.';

commit;
