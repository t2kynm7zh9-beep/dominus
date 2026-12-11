-- Central database guard for every path that turns a private Roulette result
-- into an approved, delivered, or accepted task. This closes gaps across legacy
-- and Dominant-led RPCs without relying on each RPC remembering the boundary check.

create or replace function public.enforce_roulette_boundaries_on_commit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  participant_a uuid;
  participant_b uuid;
  must_check boolean := false;
begin
  if tg_op = 'UPDATE' then
    must_check :=
      (new.status = 'accepted' and old.status is distinct from 'accepted')
      or (new.task_sent_at is not null and old.task_sent_at is null)
      or (new.local_approved_at is not null and old.local_approved_at is null);
  elsif tg_op = 'INSERT' then
    must_check :=
      new.status = 'accepted'
      or new.task_sent_at is not null
      or new.local_approved_at is not null;
  end if;

  if not must_check then
    return new;
  end if;

  select r.initiator_id, r.invitee_id
    into participant_a, participant_b
  from public.relationships r
  where r.id = new.relationship_id
    and r.status = 'active';

  if participant_a is null or participant_b is null
     or not public.is_age_verified(participant_a)
     or not public.is_age_verified(participant_b)
     or not public.is_roulette_activity_allowed(
       new.activity_id, participant_a, participant_b
     ) then
    raise exception 'Roulette task requires an active relationship, verified adults, and compatible boundary profiles';
  end if;

  return new;
end;
$$;

drop trigger if exists enforce_roulette_boundaries_before_commit
  on public.roulette_sessions;
create trigger enforce_roulette_boundaries_before_commit
before insert or update of status, task_sent_at, local_approved_at
on public.roulette_sessions
for each row
execute function public.enforce_roulette_boundaries_on_commit();

revoke all on function public.enforce_roulette_boundaries_on_commit()
  from public, anon, authenticated;

comment on function public.enforce_roulette_boundaries_on_commit() is
  'Central fail-closed guard: every transition that delivers, locally approves, or accepts a Roulette task must still satisfy both participants current boundary profiles. Hard and soft exceedances remain blocked.';
