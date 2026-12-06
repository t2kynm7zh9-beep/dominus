create table if not exists public.relationship_ruleset_requests (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  requested_by uuid not null references auth.users(id) on delete cascade,
  requested_from uuid not null references auth.users(id) on delete cascade,
  mode text not null check (mode in ('remote','in_person')),
  status text not null default 'pending' check (status in ('pending','accepted','declined','cancelled')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  constraint relationship_ruleset_requests_distinct_users check (requested_by <> requested_from)
);
create unique index if not exists relationship_ruleset_requests_one_open_per_mode
on public.relationship_ruleset_requests(relationship_id, requested_by, requested_from, mode)
where status in ('pending','accepted');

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
    if requester_role not in ('sub','slave') or dominant_role <> 'dominant' then
      raise exception 'Only a Sub or Slave can request a ruleset from a Dominant';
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
create trigger relationship_ruleset_requests_guard
before insert or update on public.relationship_ruleset_requests
for each row execute function public.guard_relationship_ruleset_request();

alter table public.relationship_ruleset_requests enable row level security;
create policy "participants read their ruleset requests"
on public.relationship_ruleset_requests for select to authenticated
using (requested_by = auth.uid() or requested_from = auth.uid());
create policy "submissives request rulesets"
on public.relationship_ruleset_requests for insert to authenticated
with check (
  requested_by = auth.uid()
  and public.is_relationship_participant(relationship_id)
);
create policy "participants update their ruleset request state"
on public.relationship_ruleset_requests for update to authenticated
using (requested_by = auth.uid() or requested_from = auth.uid())
with check (requested_by = auth.uid() or requested_from = auth.uid());

revoke all on public.relationship_ruleset_requests from public, anon, authenticated;
grant select, insert on public.relationship_ruleset_requests to authenticated;
grant update (status) on public.relationship_ruleset_requests to authenticated;
revoke execute on function public.guard_relationship_ruleset_request() from public, anon, authenticated;
