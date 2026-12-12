-- Permit a relationship counterproposal while preserving explicit two-party acceptance.
-- The invitee may counter with a valid role pairing; only the original initiator
-- may accept that counterproposal. Either participant may decline it.

create or replace function public.guard_relationship_state()
returns trigger
language plpgsql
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
    if old.status <> 'pending'
       or new.status not in ('active','counter_proposed')
       or auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee may set the final role pairing while accepting';
    end if;
  end if;

  if new.status = old.status then
    if new.accepted_at is distinct from old.accepted_at
       or new.ended_at is distinct from old.ended_at then
      raise exception 'Relationship timestamps are system-managed';
    end if;
    if new.initiator_relation_role is distinct from old.initiator_relation_role
       or new.invitee_relation_role is distinct from old.invitee_relation_role then
      raise exception 'Relationship roles cannot change without an explicit response';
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
  elsif old.status = 'active' and new.status in ('paused','ended') then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can change its state';
    end if;
    if new.status = 'ended' then new.ended_at := now(); end if;
  elsif old.status = 'paused' and new.status = 'active' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can resume it';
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

revoke all on function public.guard_relationship_state() from public, anon, authenticated;
