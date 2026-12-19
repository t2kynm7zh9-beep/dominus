-- Explicit, versioned consent for participant-owned boundary profiles.
-- Withdrawal removes boundary items and invalidates open Roulette sessions via the
-- existing participant_boundary_profiles change trigger.

create table if not exists public.participant_boundary_consents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  consent_text_version text not null,
  granted_at timestamptz not null default now(),
  withdrawn_at timestamptz
);

create unique index if not exists participant_boundary_consents_one_active_idx
  on public.participant_boundary_consents(user_id)
  where withdrawn_at is null;

alter table public.participant_boundary_consents enable row level security;
revoke all on public.participant_boundary_consents from public, anon, authenticated;
grant select, insert, update on public.participant_boundary_consents to authenticated;

drop policy if exists participant_boundary_consents_read_own on public.participant_boundary_consents;
create policy participant_boundary_consents_read_own
on public.participant_boundary_consents for select to authenticated
using (user_id = (select auth.uid()));

drop policy if exists participant_boundary_consents_insert_own on public.participant_boundary_consents;
create policy participant_boundary_consents_insert_own
on public.participant_boundary_consents for insert to authenticated
with check (
  user_id = (select auth.uid())
  and consent_text_version = 'dominus-boundaries-2026-12-v1'
  and withdrawn_at is null
  and public.can_submit_profile_consent()
);

create or replace function public.guard_participant_boundary_consent_update()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if old.user_id <> new.user_id
     or old.consent_text_version <> new.consent_text_version
     or old.granted_at <> new.granted_at
     or old.id <> new.id then
    raise exception 'Boundary consent history is immutable';
  end if;
  if old.withdrawn_at is not null or new.withdrawn_at is null then
    raise exception 'Boundary consent can only be withdrawn once';
  end if;
  return new;
end;
$$;

drop trigger if exists participant_boundary_consents_guard_update
  on public.participant_boundary_consents;
create trigger participant_boundary_consents_guard_update
before update on public.participant_boundary_consents
for each row execute function public.guard_participant_boundary_consent_update();

drop policy if exists participant_boundary_consents_withdraw_own on public.participant_boundary_consents;
create policy participant_boundary_consents_withdraw_own
on public.participant_boundary_consents for update to authenticated
using (user_id = (select auth.uid()) and withdrawn_at is null)
with check (user_id = (select auth.uid()) and withdrawn_at is not null);

create or replace function public.require_boundary_consent_for_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status <> 'withdrawn' then
    if auth.uid() is null or auth.uid() <> new.user_id
       or not public.can_submit_profile_consent()
       or not exists (
         select 1 from public.participant_boundary_consents c
         where c.user_id = new.user_id and c.withdrawn_at is null
       ) then
      raise exception 'Active verified-adult boundary consent required';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists participant_boundary_profile_require_consent
  on public.participant_boundary_profiles;
create trigger participant_boundary_profile_require_consent
before insert or update on public.participant_boundary_profiles
for each row execute function public.require_boundary_consent_for_profile();

create or replace function public.withdraw_boundary_profile_on_consent_withdrawal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.withdrawn_at is null and new.withdrawn_at is not null then
    update public.participant_boundary_profiles
    set status = 'withdrawn',
        withdrawn_at = clock_timestamp(),
        updated_at = clock_timestamp(),
        version = version + 1
    where user_id = old.user_id;

    delete from public.participant_boundary_items
    where profile_user_id = old.user_id;
  end if;
  return new;
end;
$$;

drop trigger if exists participant_boundary_consents_withdraw_data
  on public.participant_boundary_consents;
create trigger participant_boundary_consents_withdraw_data
after update of withdrawn_at on public.participant_boundary_consents
for each row execute function public.withdraw_boundary_profile_on_consent_withdrawal();

comment on table public.participant_boundary_consents is
  'Append-only explicit consent history for highly personal boundary profile data; withdrawal disables and clears the profile.';
