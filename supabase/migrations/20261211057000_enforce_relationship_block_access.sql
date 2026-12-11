-- Blocking revokes shared relationship content access permanently until a future
-- explicit reauthorization flow is implemented. Unblocking alone must not restore it.
create table if not exists public.relationship_access_revocations (
  relationship_id uuid primary key references public.relationships(id) on delete cascade,
  revoked_by uuid references auth.users(id) on delete set null,
  revoked_at timestamptz not null default now()
);

alter table public.relationship_access_revocations enable row level security;
revoke all on public.relationship_access_revocations from public, anon, authenticated;

create or replace function public.record_relationship_access_revocation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  matched_relationship_id uuid;
begin
  select r.id into matched_relationship_id
  from public.relationships r
  where (
      (r.initiator_id = new.blocker_id and r.invitee_id = new.blocked_id)
      or (r.initiator_id = new.blocked_id and r.invitee_id = new.blocker_id)
    )
  order by r.created_at desc
  limit 1;

  if matched_relationship_id is not null then
    insert into public.relationship_access_revocations(relationship_id, revoked_by)
    values (matched_relationship_id, new.blocker_id)
    on conflict (relationship_id) do nothing;
  end if;
  return new;
end;
$$;

revoke all on function public.record_relationship_access_revocation() from public, anon, authenticated;

drop trigger if exists blocks_revoke_relationship_access on public.blocks;
create trigger blocks_revoke_relationship_access
after insert on public.blocks
for each row execute function public.record_relationship_access_revocation();

-- Read access remains available for paused/ended relationship history, but
-- bilateral blocks and a recorded revocation always deny shared content.
create or replace function public.can_access_relationship_content(target_relationship_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null
    and exists (
      select 1
      from public.relationships r
      where r.id = target_relationship_id
        and auth.uid() in (r.initiator_id, r.invitee_id)
    )
    and not exists (
      select 1
      from public.blocks b
      join public.relationships r
        on r.id = target_relationship_id
      where (b.blocker_id = r.initiator_id and b.blocked_id = r.invitee_id)
         or (b.blocker_id = r.invitee_id and b.blocked_id = r.initiator_id)
    )
    and not exists (
      select 1
      from public.relationship_access_revocations x
      where x.relationship_id = target_relationship_id
    );
$$;

revoke all on function public.can_access_relationship_content(uuid) from public, anon;
grant execute on function public.can_access_relationship_content(uuid) to authenticated;

-- Tasks: both participants lose shared read and write access after a block.
drop policy if exists "participants read relationship tasks" on public.relationship_tasks;
create policy "participants read relationship tasks"
on public.relationship_tasks for select to authenticated
using (public.can_access_relationship_content(relationship_id));

drop policy if exists "participants create tasks in active relationships" on public.relationship_tasks;
create policy "participants create tasks in active relationships"
on public.relationship_tasks for insert to authenticated
with check (
  created_by = (select auth.uid())
  and assigned_to <> (select auth.uid())
  and public.can_access_relationship_content(relationship_id)
  and exists (
    select 1 from public.relationships r
    where r.id = relationship_id and r.status = 'active'
      and (r.initiator_id = assigned_to or r.invitee_id = assigned_to)
  )
);

drop policy if exists "participants update task state" on public.relationship_tasks;
create policy "participants update task state"
on public.relationship_tasks for update to authenticated
using (
  public.can_access_relationship_content(relationship_id)
  and (created_by = (select auth.uid()) or assigned_to = (select auth.uid()))
)
with check (
  public.can_access_relationship_content(relationship_id)
  and (created_by = (select auth.uid()) or assigned_to = (select auth.uid()))
);

-- Schedule history is readable only while shared relationship access is allowed.
-- SECURITY DEFINER schedule mutation RPCs receive explicit guards in a follow-up.
drop policy if exists relationship_schedule_items_participant_read
  on public.relationship_schedule_items;
create policy relationship_schedule_items_participant_read
  on public.relationship_schedule_items
  for select to authenticated
  using (public.can_access_relationship_content(relationship_id));

-- Roulette sessions can no longer be read directly after either participant blocks.
drop policy if exists "participants read their roulette sessions"
  on public.roulette_sessions;
drop policy if exists "participants read delivered or own local roulette sessions"
  on public.roulette_sessions;
create policy "participants read delivered or own local roulette sessions"
on public.roulette_sessions
for select to authenticated
using (
  public.can_access_relationship_content(relationship_id)
  and exists (
    select 1 from public.relationships r
    where r.id=roulette_sessions.relationship_id
      and (
        (r.initiator_id=(select auth.uid()) and coalesce(r.initiator_relation_role,'undefined') not in ('sub','slave'))
        or (r.invitee_id=(select auth.uid()) and coalesce(r.invitee_relation_role,'undefined') not in ('sub','slave'))
      )
  )
  and (
    created_by=(select auth.uid())
    or (delivery_mode='chat' and display_mode<>'top_only')
  )
);
