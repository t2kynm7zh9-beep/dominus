-- Explicit two-party approval for role changes in an already active relationship.
create table if not exists public.relationship_role_change_requests (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  requested_by uuid not null references auth.users(id) on delete cascade,
  requested_initiator_role text not null,
  requested_invitee_role text not null,
  status text not null default 'pending'
    check (status in ('pending','approved','declined','cancelled')),
  responded_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  applied_at timestamptz,
  constraint relationship_role_change_pair_check check (
    (requested_initiator_role='undefined' and requested_invitee_role='undefined')
    or (requested_initiator_role='dominant' and requested_invitee_role in ('sub','slave'))
    or (requested_initiator_role in ('sub','slave') and requested_invitee_role='dominant')
  )
);

create unique index if not exists relationship_role_change_one_pending
  on public.relationship_role_change_requests(relationship_id)
  where status='pending';

alter table public.relationship_role_change_requests enable row level security;
drop policy if exists relationship_role_change_participant_read
  on public.relationship_role_change_requests;
create policy relationship_role_change_participant_read
  on public.relationship_role_change_requests
  for select to authenticated
  using (exists (
    select 1 from public.relationships r
    where r.id=relationship_id
      and (select auth.uid()) in (r.initiator_id,r.invitee_id)
  ));
revoke all on public.relationship_role_change_requests from public, anon, authenticated;
grant select on public.relationship_role_change_requests to authenticated;

create or replace function public.request_relationship_role_change(
  target_relationship_id uuid,
  chosen_my_role text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
  my_is_initiator boolean;
  next_initiator_role text;
  next_invitee_role text;
  new_request_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if chosen_my_role not in ('dominant','sub','slave','undefined') then
    raise exception 'Invalid role selection';
  end if;
  my_is_initiator := auth.uid()=rel.initiator_id;
  if chosen_my_role='undefined' then
    next_initiator_role := 'undefined';
    next_invitee_role := 'undefined';
  elsif chosen_my_role='dominant' then
    next_initiator_role := case when my_is_initiator then 'dominant' else 'slave' end;
    next_invitee_role := case when my_is_initiator then 'slave' else 'dominant' end;
  else
    next_initiator_role := case when my_is_initiator then chosen_my_role else 'dominant' end;
    next_invitee_role := case when my_is_initiator then 'dominant' else chosen_my_role end;
  end if;
  if next_initiator_role=coalesce(rel.initiator_relation_role,'undefined')
     and next_invitee_role=coalesce(rel.invitee_relation_role,'undefined') then
    raise exception 'The requested role pairing is already active';
  end if;
  if exists (select 1 from public.relationship_role_change_requests
    where relationship_id=rel.id and status='pending') then
    raise exception 'A role change request is already pending';
  end if;
  insert into public.relationship_role_change_requests(
    relationship_id,requested_by,requested_initiator_role,requested_invitee_role
  ) values (rel.id,auth.uid(),next_initiator_role,next_invitee_role)
  returning id into new_request_id;
  return new_request_id;
end;
$$;

create or replace function public.respond_relationship_role_change(
  target_request_id uuid,
  response text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  req public.relationship_role_change_requests;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if response not in ('approve','decline','cancel') then
    raise exception 'Unsupported response';
  end if;
  select * into req from public.relationship_role_change_requests
    where id=target_request_id for update;
  if not found or req.status <> 'pending' then
    raise exception 'Role change request is no longer pending';
  end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if response='cancel' then
    if auth.uid()<>req.requested_by then raise exception 'Only the requester can cancel'; end if;
    update public.relationship_role_change_requests
      set status='cancelled',responded_by=auth.uid(),responded_at=now()
      where id=req.id;
    return 'cancelled';
  end if;
  if auth.uid()=req.requested_by then
    raise exception 'The other participant must respond';
  end if;
  if response='decline' then
    update public.relationship_role_change_requests
      set status='declined',responded_by=auth.uid(),responded_at=now()
      where id=req.id;
    return 'declined';
  end if;

  update public.relationship_role_change_requests
    set status='approved',responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  update public.relationships
    set initiator_relation_role=req.requested_initiator_role,
        invitee_relation_role=req.requested_invitee_role
    where id=rel.id;
  update public.relationship_role_change_requests
    set applied_at=now()
    where id=req.id;
  return 'approved';
end;
$$;

revoke all on function public.request_relationship_role_change(uuid,text) from public,anon;
revoke all on function public.respond_relationship_role_change(uuid,text) from public,anon;
grant execute on function public.request_relationship_role_change(uuid,text) to authenticated;
grant execute on function public.respond_relationship_role_change(uuid,text) to authenticated;

-- The relationship trigger permits a role update only while applying an approved,
-- unused request whose approver is the authenticated non-requesting participant.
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
  elsif old.status = 'active' and new.status in ('paused','ended') then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can change its state'; end if;
    if new.status = 'ended' then new.ended_at := now(); end if;
  elsif old.status = 'paused' and new.status = 'active' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can resume it'; end if;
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
revoke all on function public.guard_relationship_state() from public,anon,authenticated;
