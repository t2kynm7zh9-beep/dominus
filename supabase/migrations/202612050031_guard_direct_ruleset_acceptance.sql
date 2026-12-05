-- A direct table UPDATE must not bypass the active-relationship and age checks
-- enforced by respond_relationship_ruleset(). The trigger is the final authority
-- regardless of whether the client uses the RPC or PostgREST directly.

create or replace function public.guard_relationship_ruleset()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel_status text;
  creator_role text;
  recipient_role text;
  relationship_row public.relationships%rowtype;
begin
  if tg_op = 'INSERT' then
    if new.created_by <> auth.uid()
       or new.status <> 'draft'
       or new.proposed_at is not null
       or new.accepted_at is not null
       or new.responded_at is not null then
      raise exception 'A ruleset draft must be created by its author';
    end if;

    select r.status into rel_status
    from public.relationships r
    where r.id = new.relationship_id
      and (r.initiator_id = auth.uid() or r.invitee_id = auth.uid())
      and (r.initiator_id = new.assigned_to or r.invitee_id = new.assigned_to)
      and new.assigned_to <> auth.uid();

    if rel_status is distinct from 'active' then
      raise exception 'Rulesets require an active relationship and the other participant';
    end if;

    select p.role into creator_role from public.profiles p where p.id = new.created_by;
    select p.role into recipient_role from public.profiles p where p.id = new.assigned_to;
    if creator_role is distinct from 'dominant'
       or recipient_role is null
       or recipient_role not in ('sub','slave') then
      raise exception 'A ruleset can only be proposed by a Dominant to a Sub or Slave profile';
    end if;
    return new;
  end if;

  if new.id <> old.id
     or new.relationship_id <> old.relationship_id
     or new.version <> old.version
     or new.created_by <> old.created_by
     or new.assigned_to <> old.assigned_to
     or new.created_at <> old.created_at then
    raise exception 'Ruleset identity is immutable';
  end if;

  if (new.title is distinct from old.title
      or new.answers is distinct from old.answers
      or new.document is distinct from old.document)
     and (auth.uid() <> old.created_by or old.status not in ('draft','changes_requested')) then
    raise exception 'Only the author may edit a draft or requested changes';
  end if;

  if old.status = 'proposed' and new.status = 'accepted' then
    select * into relationship_row
    from public.relationships r
    where r.id = old.relationship_id
    for update;

    if not found
       or relationship_row.status <> 'active'
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id) then
      raise exception 'Rulesets can only be accepted in an active, age-verified relationship';
    end if;
  end if;

  if new.status = old.status then
    if new.proposed_at is distinct from old.proposed_at
       or new.accepted_at is distinct from old.accepted_at
       or new.responded_at is distinct from old.responded_at then
      raise exception 'Ruleset timestamps are system-managed';
    end if;
    new.updated_at := now();
    return new;
  end if;

  if old.status = 'draft' and new.status in ('proposed','withdrawn') then
    if auth.uid() <> old.created_by then
      raise exception 'Only the author may submit or withdraw a ruleset';
    end if;
    if new.status = 'proposed' then new.proposed_at := now(); end if;
  elsif old.status = 'proposed' and new.status in ('accepted','declined','changes_requested') then
    if auth.uid() <> old.assigned_to then
      raise exception 'Only the recipient may respond to a proposed ruleset';
    end if;
    if new.status = 'accepted' then
      new.accepted_at := now();
    else
      new.responded_at := now();
    end if;
  elsif old.status = 'proposed' and new.status = 'withdrawn' then
    if auth.uid() <> old.created_by then
      raise exception 'Only the author may withdraw a proposed ruleset';
    end if;
    new.proposed_at := null;
  elsif old.status = 'changes_requested' and new.status in ('proposed','withdrawn') then
    if auth.uid() <> old.created_by then
      raise exception 'Only the author may revise or withdraw a ruleset';
    end if;
    if new.status = 'proposed' then
      new.proposed_at := now();
      new.responded_at := null;
    end if;
  else
    raise exception 'Invalid ruleset state transition';
  end if;

  new.updated_at := now();
  return new;
end;
$$;

revoke execute on function public.guard_relationship_ruleset() from public, anon, authenticated;
