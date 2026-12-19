-- Every path into an active relationship or counterproposal must enforce the
-- same current eligibility rules. The table still exposes narrowly scoped
-- UPDATE privileges for pause/resume and the guarded invitation workflow, so
-- the trigger is the final authority even if a client bypasses the RPC.
create or replace function public.guard_relationship_state()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.initiator_id <> auth.uid()
       or new.status <> 'pending'
       or new.accepted_at is not null
       or new.ended_at is not null then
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

  -- This check deliberately lives in the trigger, not only in the RPC:
  -- direct PostgREST UPDATE calls must not activate stale invitations,
  -- counterproposals, or paused relationships after consent/age/block changes.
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
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can change its state'; end if;
    if not (
      (auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (
        coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined'
        and auth.uid() in (old.initiator_id,old.invitee_id)
      )
    ) then raise exception 'Only the assigned Top or a participant in an undecided relationship may pause it'; end if;
  elsif old.status = 'active' and new.status = 'ended' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can end it'; end if;
    new.ended_at := now();
  elsif old.status = 'paused' and new.status = 'active' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can resume it'; end if;
    if not (
      (auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (
        coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined'
        and auth.uid() in (old.initiator_id,old.invitee_id)
      )
    ) then raise exception 'Only the assigned Top or a participant in an undecided relationship may resume it'; end if;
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
