-- A block must terminate any in-flight Roulette session without allowing
-- further shared interaction. Safe terminal transitions are the only writes
-- permitted to roulette_sessions after durable relationship revocation.

create or replace function public.guard_relationship_blocked_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_relationship_id uuid;
  safe_roulette_termination boolean := false;
begin
  if tg_table_name in ('relationship_tasks','relationship_schedule_items','roulette_sessions') then
    target_relationship_id := case when tg_op='DELETE' then old.relationship_id else new.relationship_id end;
  elsif tg_table_name in ('roulette_ready','roulette_responses') then
    select s.relationship_id into target_relationship_id
    from public.roulette_sessions s
    where s.id = case when tg_op='DELETE' then old.session_id else new.session_id end;
  end if;

  if target_relationship_id is null then
    raise exception 'Relationship access is unavailable';
  end if;

  if not public.can_access_relationship_content(target_relationship_id) then
    if tg_table_name = 'roulette_sessions' and tg_op = 'UPDATE' then
      safe_roulette_termination :=
        old.status in ('waiting','revealed','accepted')
        and new.status = case when old.status='accepted' then 'stopped' else 'cancelled' end
        and new.resolved_at is not null
        and (to_jsonb(new) - 'status' - 'resolved_at')
            = (to_jsonb(old) - 'status' - 'resolved_at');
    end if;

    if not safe_roulette_termination then
      raise exception 'Relationship access is unavailable';
    end if;
  end if;

  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;

-- When a block is created, revoke access and immediately terminate all open
-- or accepted Roulette sessions belonging to every historical relationship
-- between the two accounts. Status-only termination is allowed by the guard
-- above; no task content, decisions, or other session fields can be changed.
create or replace function public.record_relationship_access_revocation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.relationship_access_revocations(relationship_id, revoked_by)
  select r.id, new.blocker_id
  from public.relationships r
  where (r.initiator_id = new.blocker_id and r.invitee_id = new.blocked_id)
     or (r.initiator_id = new.blocked_id and r.invitee_id = new.blocker_id)
  on conflict (relationship_id) do nothing;

  update public.roulette_sessions s
  set status = case when s.status='accepted' then 'stopped' else 'cancelled' end,
      resolved_at = coalesce(s.resolved_at, now())
  from public.relationships r
  where r.id=s.relationship_id
    and ((r.initiator_id = new.blocker_id and r.invitee_id = new.blocked_id)
      or (r.initiator_id = new.blocked_id and r.invitee_id = new.blocker_id))
    and s.status in ('waiting','revealed','accepted');

  return new;
end;
$$;

-- Also clean up in-flight sessions for durable revocations created by the
-- historical-block backfill before this migration was installed.
update public.roulette_sessions s
set status = case when s.status='accepted' then 'stopped' else 'cancelled' end,
    resolved_at = coalesce(s.resolved_at, now())
from public.relationship_access_revocations x
where x.relationship_id=s.relationship_id
  and s.status in ('waiting','revealed','accepted');
