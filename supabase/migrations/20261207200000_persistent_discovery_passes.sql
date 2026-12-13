-- Persist discovery passes so swipe-left decisions remain respected
-- across sessions and devices. A pass is private to its author.
create table if not exists public.profile_passes (
  user_id uuid not null references auth.users(id) on delete cascade,
  passed_user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint profile_passes_not_self check (user_id <> passed_user_id),
  constraint profile_passes_pkey primary key (user_id, passed_user_id)
);

create index if not exists profile_passes_passed_user_idx
  on public.profile_passes (passed_user_id, user_id);

alter table public.profile_passes enable row level security;

revoke all on table public.profile_passes from public, anon, authenticated;
grant select, insert on table public.profile_passes to authenticated;

drop policy if exists "users read their own discovery passes" on public.profile_passes;
create policy "users read their own discovery passes"
on public.profile_passes for select to authenticated
using (user_id = (select auth.uid()));

drop policy if exists "users save passes for eligible profiles" on public.profile_passes;
create policy "users save passes for eligible profiles"
on public.profile_passes for insert to authenticated
with check (
  user_id = (select auth.uid())
  and public.can_view_profile(passed_user_id)
  and not exists (
    select 1 from public.relationships r
    where r.status in ('pending','active','paused','ended')
      and user_id in (r.initiator_id,r.invitee_id)
      and passed_user_id in (r.initiator_id,r.invitee_id)
  )
);

comment on table public.profile_passes is
  'Private discovery pass decisions. A pass is visible only to the member who made it.';
