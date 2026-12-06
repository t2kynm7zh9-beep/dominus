-- Store role assignments per relationship, independently of profile discovery preferences.
-- The initiator may propose a role pairing; the invitee may accept or change it
-- only while accepting. Once active, role assignments are immutable.

alter table public.relationships
  add column if not exists initiator_relation_role text not null default 'undefined'
    check (initiator_relation_role in ('dominant','sub','slave','undefined')),
  add column if not exists invitee_relation_role text not null default 'undefined'
    check (invitee_relation_role in ('dominant','sub','slave','undefined'));

alter table public.relationships
  drop constraint if exists relationships_role_pair_check;
alter table public.relationships
  add constraint relationships_role_pair_check check (
    (initiator_relation_role = 'undefined' and invitee_relation_role = 'undefined')
    or (initiator_relation_role = 'dominant' and invitee_relation_role in ('sub','slave'))
    or (invitee_relation_role = 'dominant' and initiator_relation_role in ('sub','slave'))
  );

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

  if new.id <> old.id
     or new.initiator_id <> old.initiator_id
     or new.invitee_id <> old.invitee_id
     or new.created_at <> old.created_at then
    raise exception 'Relationship identity is immutable';
  end if;

  if new.initiator_relation_role is distinct from old.initiator_relation_role then
    raise exception 'The initiator role proposal cannot be changed by the invitee';
  end if;
  if new.invitee_relation_role is distinct from old.invitee_relation_role then
    if old.status <> 'pending'
       or new.status <> 'active'
       or auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee may choose their role while accepting';
    end if;
  end if;

  if new.status = old.status then
    if new.accepted_at <> old.accepted_at or new.ended_at <> old.ended_at then
      raise exception 'Relationship timestamps are system-managed';
    end if;
    return new;
  end if;

  if old.status = 'pending' and new.status = 'active' then
    if auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee can accept a relationship invitation';
    end if;
    new.accepted_at := now();
    new.ended_at := null;
  elsif old.status = 'pending' and new.status = 'declined' then
    if auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee can decline a relationship invitation';
    end if;
    new.ended_at := now();
  elsif old.status = 'pending' and new.status = 'cancelled' then
    if auth.uid() <> old.initiator_id then
      raise exception 'Only the initiator can cancel a pending relationship invitation';
    end if;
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
grant update (status, initiator_relation_role, invitee_relation_role)
  on public.relationships to authenticated;

comment on column public.relationships.initiator_relation_role is
  'Relationship-specific role for the initiator; selected at invitation and may be changed by invitee only when accepting.';
comment on column public.relationships.invitee_relation_role is
  'Relationship-specific role for the invitee; selected at invitation and may be changed by invitee only when accepting.';
