create or replace function public.guard_relationship_ruleset_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  requester_role text;
  dominant_role text;
begin
  if tg_op = 'INSERT' then
    if new.requested_by <> auth.uid() or new.status <> 'pending' or new.responded_at is not null then
      raise exception 'Ruleset requests must be created by the requesting participant';
    end if;
    select * into rel from public.relationships r
      where r.id = new.relationship_id
      and r.status = 'active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.requested_from in (r.initiator_id,r.invitee_id)
      and new.requested_from <> auth.uid();
    if not found then raise exception 'An active relationship is required'; end if;
    select role into requester_role from public.profiles where id = new.requested_by;
    select role into dominant_role from public.profiles where id = new.requested_from;
    if requester_role is distinct from 'sub' and requester_role is distinct from 'slave' then
      raise exception 'Only a Sub or Slave can request a ruleset';
    end if;
    if dominant_role is distinct from 'dominant' then
      raise exception 'A ruleset request must be sent to a Dominant';
    end if;
    return new;
  end if;
  if new.id <> old.id or new.relationship_id <> old.relationship_id
     or new.requested_by <> old.requested_by or new.requested_from <> old.requested_from
     or new.mode <> old.mode or new.created_at <> old.created_at then
    raise exception 'Ruleset request identity is immutable';
  end if;
  if new.status = old.status then
    if new.responded_at is distinct from old.responded_at then
      raise exception 'Ruleset request timestamps are system-managed';
    end if;
    return new;
  end if;
  if old.status = 'pending' and new.status in ('accepted','declined') then
    if auth.uid() <> old.requested_from then
      raise exception 'Only the Dominant can respond to a ruleset request';
    end if;
    if new.status = 'accepted' then
      select * into rel from public.relationships r
        where r.id = old.relationship_id for update;
      if not found or rel.status <> 'active'
         or not public.is_age_verified(rel.initiator_id)
         or not public.is_age_verified(rel.invitee_id) then
        raise exception 'An active relationship with current age assurance for both participants is required';
      end if;
      select role into requester_role from public.profiles where id = old.requested_by;
      select role into dominant_role from public.profiles where id = old.requested_from;
      if (requester_role is distinct from 'sub' and requester_role is distinct from 'slave')
         or dominant_role is distinct from 'dominant' then
        raise exception 'The relationship roles no longer permit this request';
      end if;
    end if;
    new.responded_at := now();
  elsif old.status = 'pending' and new.status = 'cancelled' then
    if auth.uid() <> old.requested_by then
      raise exception 'Only the requester can cancel a ruleset request';
    end if;
    new.responded_at := now();
  else
    raise exception 'Invalid ruleset request state transition';
  end if;
  return new;
end;
$$;
