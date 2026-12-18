-- DOMINUS development bootstrap for a NEW, EMPTY Supabase project only.
-- Never run this file against an existing project. Apply migrations incrementally instead.


-- ===== supabase/migrations/202612040001_initial_data_foundation.sql =====

-- DOMINUS initial data foundation
-- Apply only to a new Supabase project after reviewing the security notes.
-- No client-side service-role key. Age assurance rows are written by trusted server code only.

create extension if not exists pgcrypto;

create table public.age_assurance (
  user_id uuid primary key references auth.users(id) on delete cascade,
  provider text not null,
  status text not null check (status in ('pending', 'verified', 'failed')),
  verified_at timestamptz,
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  constraint age_assurance_verified_fields check (
    status <> 'verified' or verified_at is not null
  )
);

create table public.profile_consents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  purpose text not null check (purpose in ('sensitive_profile')),
  consent_text_version text not null,
  granted_at timestamptz not null default now(),
  withdrawn_at timestamptz
);

create index profile_consents_active_idx
  on public.profile_consents (user_id, purpose, withdrawn_at);

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  handle text not null,
  display_name text not null,
  role text not null check (role in ('dominant', 'sub', 'slave', 'switch', 'other')),
  city text,
  bio text,
  is_visible boolean not null default false,
  show_online_status boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_handle_length check (char_length(handle) between 3 and 24),
  constraint profiles_handle_format check (handle ~ '^[A-Za-z0-9_]+$'),
  constraint profiles_display_name_length check (char_length(display_name) between 1 and 50),
  constraint profiles_city_length check (city is null or char_length(city) <= 100),
  constraint profiles_bio_length check (bio is null or char_length(bio) <= 500)
);

create unique index profiles_handle_lower_unique on public.profiles (lower(handle));

create table public.blocks (
  blocker_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint blocks_no_self_block check (blocker_id <> blocked_id)
);

create table public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references auth.users(id) on delete cascade,
  reported_user_id uuid not null references auth.users(id) on delete cascade,
  category text not null check (category in ('fake_profile', 'harassment', 'underage_concern', 'non_consensual_content', 'spam', 'other')),
  details text,
  status text not null default 'received' check (status in ('received', 'reviewing', 'resolved', 'dismissed')),
  created_at timestamptz not null default now(),
  constraint reports_no_self_report check (reporter_id <> reported_user_id),
  constraint reports_details_length check (details is null or char_length(details) <= 3000)
);

create table public.likes (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint likes_no_self_like check (sender_id <> recipient_id),
  constraint likes_unique_pair unique (sender_id, recipient_id)
);

create index likes_recipient_idx on public.likes (recipient_id, created_at desc);

-- Fixed-search-path SECURITY DEFINER helpers allow policies to check private
-- age/consent/block records without exposing those tables to other users.
create or replace function public.is_age_verified(target_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.age_assurance aa
    where aa.user_id = target_user_id
      and aa.status = 'verified'
      and (aa.expires_at is null or aa.expires_at > now())
  );
$$;

create or replace function public.has_active_profile_consent(target_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.profile_consents pc
    where pc.user_id = target_user_id
      and pc.purpose = 'sensitive_profile'
      and pc.withdrawn_at is null
  );
$$;

create or replace function public.can_view_profile(target_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    auth.uid() is not null
    and target_user_id <> auth.uid()
    and exists (
      select 1 from public.profiles p
      where p.id = target_user_id and p.is_visible = true
    )
    and public.is_age_verified(target_user_id)
    and public.has_active_profile_consent(target_user_id)
    and not exists (
      select 1 from public.blocks b
      where (b.blocker_id = auth.uid() and b.blocked_id = target_user_id)
         or (b.blocker_id = target_user_id and b.blocked_id = auth.uid())
    );
$$;

revoke all on function public.is_age_verified(uuid) from public;
revoke all on function public.has_active_profile_consent(uuid) from public;
revoke all on function public.can_view_profile(uuid) from public;
grant execute on function public.is_age_verified(uuid) to authenticated;
grant execute on function public.has_active_profile_consent(uuid) to authenticated;
grant execute on function public.can_view_profile(uuid) to authenticated;

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger profiles_set_updated_at
before update on public.profiles
for each row execute function public.set_updated_at();

alter table public.age_assurance enable row level security;
alter table public.profile_consents enable row level security;
alter table public.profiles enable row level security;
alter table public.blocks enable row level security;
alter table public.reports enable row level security;
alter table public.likes enable row level security;

-- age_assurance intentionally has no client policies: only trusted server code
-- using the service role may create/update verification results.

create policy "users read their own consent records"
on public.profile_consents for select to authenticated
using (user_id = auth.uid());

create policy "verified adults may record their own consent"
on public.profile_consents for insert to authenticated
with check (
  user_id = auth.uid()
  and public.is_age_verified(auth.uid())
  and purpose = 'sensitive_profile'
);

create policy "users may withdraw their own consent"
on public.profile_consents for update to authenticated
using (user_id = auth.uid())
with check (user_id = auth.uid() and withdrawn_at is not null);

create policy "users read own profile and eligible public profiles"
on public.profiles for select to authenticated
using (id = auth.uid() or public.can_view_profile(id));

create policy "verified consenting adults create own profile"
on public.profiles for insert to authenticated
with check (
  id = auth.uid()
  and public.is_age_verified(auth.uid())
  and public.has_active_profile_consent(auth.uid())
);

create policy "users update own profile"
on public.profiles for update to authenticated
using (id = auth.uid())
with check (id = auth.uid());

create policy "users read their own blocks"
on public.blocks for select to authenticated
using (blocker_id = auth.uid());

create policy "users create their own blocks"
on public.blocks for insert to authenticated
with check (blocker_id = auth.uid());

create policy "users remove their own blocks"
on public.blocks for delete to authenticated
using (blocker_id = auth.uid());

create policy "users submit reports as themselves"
on public.reports for insert to authenticated
with check (reporter_id = auth.uid());

create policy "users read reports they submitted"
on public.reports for select to authenticated
using (reporter_id = auth.uid());

create policy "users read likes they sent or received"
on public.likes for select to authenticated
using (sender_id = auth.uid() or recipient_id = auth.uid());

create policy "users send a like to an eligible profile"
on public.likes for insert to authenticated
with check (
  sender_id = auth.uid()
  and public.can_view_profile(recipient_id)
);

create policy "users remove likes they sent"
on public.likes for delete to authenticated
using (sender_id = auth.uid());

-- No public message, media, payment, AI-preference, or Findom tables yet.
-- These require separate threat modelling, retention rules, and legal/provider review.

-- ===== supabase/migrations/202612040002_rls_hardening.sql =====

-- DOMINUS RLS hardening follow-up
-- Keep internal verification/consent helpers private; expose only purpose-limited checks.

create or replace function public.can_submit_profile_consent()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select auth.uid() is not null and public.is_age_verified(auth.uid());
$$;

create or replace function public.can_publish_own_profile()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    auth.uid() is not null
    and (
      not coalesce((
        select p.is_visible from public.profiles p where p.id = auth.uid()
      ), false)
      or (
        public.is_age_verified(auth.uid())
        and public.has_active_profile_consent(auth.uid())
      )
    );
$$;

revoke all on function public.is_age_verified(uuid) from public, anon, authenticated;
revoke all on function public.has_active_profile_consent(uuid) from public, anon, authenticated;
revoke all on function public.can_view_profile(uuid) from public, anon;
revoke all on function public.can_submit_profile_consent() from public, anon;
revoke all on function public.can_publish_own_profile() from public, anon;

grant execute on function public.can_view_profile(uuid) to authenticated;
grant execute on function public.can_submit_profile_consent() to authenticated;
grant execute on function public.can_publish_own_profile() to authenticated;

drop policy if exists "verified adults may record their own consent" on public.profile_consents;
create policy "verified adults may record their own consent"
on public.profile_consents for insert to authenticated
with check (
  user_id = auth.uid()
  and purpose = 'sensitive_profile'
  and public.can_submit_profile_consent()
);

drop policy if exists "users update own profile" on public.profiles;
create policy "users update own profile"
on public.profiles for update to authenticated
using (id = auth.uid())
with check (
  id = auth.uid()
  and (
    is_visible = false
    or (
      public.is_age_verified(auth.uid())
      and public.has_active_profile_consent(auth.uid())
    )
  )
);

-- Blocked relationships should not expose old like records in either direction.
drop policy if exists "users read likes they sent or received" on public.likes;
create policy "users read likes they sent or received"
on public.likes for select to authenticated
using (
  (sender_id = auth.uid() or recipient_id = auth.uid())
  and not exists (
    select 1 from public.blocks b
    where (b.blocker_id = sender_id and b.blocked_id = recipient_id)
       or (b.blocker_id = recipient_id and b.blocked_id = sender_id)
  )
);

-- ===== supabase/migrations/202612040003_policy_helper_correction.sql =====

-- Correct policy helper usage after restricting internal helper execution.
create or replace function public.can_create_own_profile()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    auth.uid() is not null
    and public.is_age_verified(auth.uid())
    and public.has_active_profile_consent(auth.uid());
$$;

revoke all on function public.can_create_own_profile() from public, anon;
grant execute on function public.can_create_own_profile() to authenticated;

drop policy if exists "verified consenting adults create own profile" on public.profiles;
create policy "verified consenting adults create own profile"
on public.profiles for insert to authenticated
with check (
  id = auth.uid()
  and public.can_create_own_profile()
);

drop policy if exists "users update own profile" on public.profiles;
create policy "users update own profile"
on public.profiles for update to authenticated
using (id = auth.uid())
with check (
  id = auth.uid()
  and (
    is_visible = false
    or public.can_publish_own_profile()
  )
);

-- ===== supabase/migrations/202612040004_policy_correctness.sql =====

-- DOMINUS policy correctness follow-up
-- A hidden profile must not be republished after age assurance expires or consent is withdrawn.
create or replace function public.can_publish_own_profile()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    auth.uid() is not null
    and public.is_age_verified(auth.uid())
    and public.has_active_profile_consent(auth.uid());
$$;

-- A reporter cannot self-assign a moderation outcome during insert.
drop policy if exists "users submit reports as themselves" on public.reports;
create policy "users submit reports as themselves"
on public.reports for insert to authenticated
with check (
  reporter_id = auth.uid()
  and status = 'received'
);

-- ===== supabase/migrations/202612040005_adult_only_discovery.sql =====

-- DOMINUS adult-only discovery guard
-- Both the viewer and the profile owner must have current server-verified age assurance.
create or replace function public.can_view_profile(target_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    auth.uid() is not null
    and target_user_id <> auth.uid()
    and public.is_age_verified(auth.uid())
    and exists (
      select 1 from public.profiles p
      where p.id = target_user_id and p.is_visible = true
    )
    and public.is_age_verified(target_user_id)
    and public.has_active_profile_consent(target_user_id)
    and not exists (
      select 1 from public.blocks b
      where (b.blocker_id = auth.uid() and b.blocked_id = target_user_id)
         or (b.blocker_id = target_user_id and b.blocked_id = auth.uid())
    );
$$;

-- ===== supabase/migrations/202612040006_immutable_consent_history.sql =====

-- Make consent records append-only except for a one-way withdrawal timestamp.
create or replace function public.guard_profile_consent_update()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if old.user_id <> new.user_id
     or old.purpose <> new.purpose
     or old.consent_text_version <> new.consent_text_version
     or old.granted_at <> new.granted_at
     or old.id <> new.id then
    raise exception 'Consent history is immutable';
  end if;

  if old.withdrawn_at is not null or new.withdrawn_at is null then
    raise exception 'Consent can only be withdrawn once';
  end if;

  return new;
end;
$$;

drop trigger if exists profile_consents_guard_update on public.profile_consents;
create trigger profile_consents_guard_update
before update on public.profile_consents
for each row execute function public.guard_profile_consent_update();

drop policy if exists "users may withdraw their own consent" on public.profile_consents;
create policy "users may withdraw their own consent"
on public.profile_consents for update to authenticated
using (user_id = auth.uid() and withdrawn_at is null)
with check (user_id = auth.uid() and withdrawn_at is not null);

-- ===== supabase/migrations/202612040007_explicit_api_grants.sql =====

-- DOMINUS explicit least-privilege API grants
-- RLS controls rows; SQL grants control which operations each API role can attempt.
-- Keep both layers in place. No browser role may access age-assurance records.

revoke all on table
  public.age_assurance,
  public.profile_consents,
  public.profiles,
  public.blocks,
  public.reports,
  public.likes
from public, anon, authenticated;

-- Verification results are written only by trusted server-side code.
-- Do not grant table access to anon or authenticated.
grant select, insert, update on table public.profile_consents to authenticated;
grant select, insert, update on table public.profiles to authenticated;
grant select, insert, delete on table public.blocks to authenticated;
grant select, insert on table public.reports to authenticated;
grant select, insert, delete on table public.likes to authenticated;

-- Do not expose internal verification helpers or trigger functions as callable API functions.
revoke execute on function public.is_age_verified(uuid) from public, anon, authenticated;
revoke execute on function public.has_active_profile_consent(uuid) from public, anon, authenticated;
revoke execute on function public.guard_profile_consent_update() from public, anon, authenticated;
revoke execute on function public.set_updated_at() from public, anon, authenticated;

-- Only the policy-facing, purpose-limited helpers are callable by signed-in users.
grant execute on function public.can_view_profile(uuid) to authenticated;
grant execute on function public.can_create_own_profile() to authenticated;
grant execute on function public.can_submit_profile_consent() to authenticated;
grant execute on function public.can_publish_own_profile() to authenticated;

-- Keep schema access limited to signed-in application users.
-- Anonymous requests have no table or function privileges above.
grant usage on schema public to authenticated;

-- Future tables created by the migration owner must not silently inherit
-- API-role privileges. Each new table must receive deliberate grants.
alter default privileges in schema public
  revoke all on tables from public, anon, authenticated;
alter default privileges in schema public
  revoke execute on functions from public, anon, authenticated;

-- ===== supabase/migrations/202612040008_harden_function_search_paths.sql =====

-- DOMINUS hardened function search paths
-- All object references in these functions are schema-qualified.
-- An empty search_path prevents shadow-object resolution.

alter function public.is_age_verified(uuid) set search_path = '';
alter function public.has_active_profile_consent(uuid) set search_path = '';
alter function public.can_view_profile(uuid) set search_path = '';
alter function public.can_create_own_profile() set search_path = '';
alter function public.can_submit_profile_consent() set search_path = '';
alter function public.can_publish_own_profile() set search_path = '';

alter function public.guard_profile_consent_update() set search_path = '';
alter function public.set_updated_at() set search_path = '';

-- ===== supabase/migrations/202612040009_connect_matches_view.sql =====

-- DOMINUS CONNECT: expose mutual likes as policy-filtered matches.
-- A match is derived from two independent likes; it is not consent to chat or activity.
-- security_invoker ensures underlying table grants and RLS apply as the signed-in user.

create or replace view public.matches
with (security_invoker = true)
as
select
  outgoing.recipient_id as match_user_id,
  greatest(outgoing.created_at, incoming.created_at) as matched_at,
  profile.handle,
  profile.display_name,
  profile.role,
  profile.city,
  profile.bio
from public.likes as outgoing
join public.likes as incoming
  on incoming.sender_id = outgoing.recipient_id
 and incoming.recipient_id = outgoing.sender_id
join public.profiles as profile
  on profile.id = outgoing.recipient_id
where outgoing.sender_id = auth.uid()
  and public.can_view_profile(outgoing.recipient_id);

revoke all on table public.matches from public, anon, authenticated;
grant select on table public.matches to authenticated;

comment on view public.matches is
  'Derived mutual-like list. Requires authenticated SELECT privileges and underlying RLS. A match is not consent to chat or any activity.';

-- ===== supabase/migrations/202612040010_dynamic_relationships_tasks.sql =====

-- DOMINUS DYNAMIC foundation: consensual relationships and task workflow.
-- This migration stores only task metadata and explicit state changes.
-- It does not store intimate preference data, proof media, payments or chat.

create table public.relationships (
  id uuid primary key default gen_random_uuid(),
  initiator_id uuid not null references auth.users(id) on delete cascade,
  invitee_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending','active','paused','ended','declined','cancelled')),
  created_at timestamptz not null default now(),
  accepted_at timestamptz,
  ended_at timestamptz,
  constraint relationships_no_self check (initiator_id <> invitee_id),
  constraint relationships_acceptance_time check (
    (status in ('pending','declined','cancelled') and accepted_at is null)
    or (status in ('active','paused','ended') and accepted_at is not null)
  ),
  constraint relationships_end_time check (
    (status in ('ended','declined','cancelled') and ended_at is not null)
    or (status not in ('ended','declined','cancelled') and ended_at is null)
  )
);

create unique index relationships_pair_unique
  on public.relationships (least(initiator_id, invitee_id), greatest(initiator_id, invitee_id))
  where status in ('pending','active','paused');

create index relationships_initiator_idx on public.relationships (initiator_id, created_at desc);
create index relationships_invitee_idx on public.relationships (invitee_id, created_at desc);

create or replace function public.is_relationship_participant(target_relationship_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null and exists (
    select 1
    from public.relationships r
    where r.id = target_relationship_id
      and (r.initiator_id = auth.uid() or r.invitee_id = auth.uid())
  );
$$;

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
      raise exception 'Only the initiator can cancel a pending invitation';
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

create trigger relationships_guard_state
before insert or update on public.relationships
for each row execute function public.guard_relationship_state();

create table public.relationship_tasks (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  created_by uuid not null references auth.users(id) on delete cascade,
  assigned_to uuid not null references auth.users(id) on delete cascade,
  title text not null,
  description text,
  due_at timestamptz,
  mode text not null default 'hybrid' check (mode in ('remote','in_person','hybrid')),
  intensity text not null default 'low' check (intensity in ('low','moderate','high')),
  status text not null default 'proposed'
    check (status in ('proposed','accepted','declined','completed','cancelled')),
  response_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  accepted_at timestamptz,
  completed_at timestamptz,
  cancelled_at timestamptz,
  constraint relationship_tasks_title_length check (char_length(title) between 1 and 120),
  constraint relationship_tasks_description_length check (description is null or char_length(description) <= 3000),
  constraint relationship_tasks_response_length check (response_note is null or char_length(response_note) <= 1000),
  constraint relationship_tasks_distinct_users check (created_by <> assigned_to),
  constraint relationship_tasks_state_times check (
    (status = 'accepted' and accepted_at is not null and completed_at is null and cancelled_at is null)
    or (status = 'completed' and accepted_at is not null and completed_at is not null and cancelled_at is null)
    or (status = 'cancelled' and cancelled_at is not null)
    or (status in ('proposed','declined') and accepted_at is null and completed_at is null and cancelled_at is null)
  )
);

create index relationship_tasks_relationship_idx
  on public.relationship_tasks (relationship_id, created_at desc);
create index relationship_tasks_assignee_idx
  on public.relationship_tasks (assigned_to, status, due_at);

create or replace function public.guard_relationship_task_state()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  relationship_status text;
begin
  if tg_op = 'INSERT' then
    if new.created_by <> auth.uid()
       or new.status <> 'proposed'
       or new.accepted_at is not null
       or new.completed_at is not null
       or new.cancelled_at is not null
       or new.response_note is not null then
      raise exception 'Tasks must be created by the sender in proposed state';
    end if;

    select r.status into relationship_status
    from public.relationships r
    where r.id = new.relationship_id
      and (r.initiator_id = auth.uid() or r.invitee_id = auth.uid())
      and (r.initiator_id = new.assigned_to or r.invitee_id = new.assigned_to)
      and new.assigned_to <> auth.uid();

    if relationship_status is distinct from 'active' then
      raise exception 'Tasks require an active relationship and the other participant as assignee';
    end if;
    return new;
  end if;

  if new.id <> old.id
     or new.relationship_id <> old.relationship_id
     or new.created_by <> old.created_by
     or new.assigned_to <> old.assigned_to
     or new.title <> old.title
     or new.description is distinct from old.description
     or new.due_at is distinct from old.due_at
     or new.mode <> old.mode
     or new.intensity <> old.intensity
     or new.created_at <> old.created_at then
    raise exception 'Task content is immutable after creation';
  end if;

  if new.response_note is distinct from old.response_note
     and auth.uid() <> old.assigned_to then
    raise exception 'Only the assignee may add a response note';
  end if;

  if new.status in ('accepted','completed') then
    select r.status into relationship_status
    from public.relationships r
    where r.id = old.relationship_id;
    if relationship_status is distinct from 'active' then
      raise exception 'Tasks can only be accepted or completed in an active relationship';
    end if;
  end if;

  if new.status = old.status then
    if new.accepted_at is distinct from old.accepted_at
       or new.completed_at is distinct from old.completed_at
       or new.cancelled_at is distinct from old.cancelled_at then
      raise exception 'Task timestamps are system-managed';
    end if;
    return new;
  end if;

  if old.status = 'proposed' and new.status in ('accepted','declined') then
    if auth.uid() <> old.assigned_to then
      raise exception 'Only the assignee can accept or decline a task';
    end if;
    if new.status = 'accepted' then new.accepted_at := now(); end if;
  elsif old.status = 'proposed' and new.status = 'cancelled' then
    if auth.uid() <> old.created_by then
      raise exception 'Only the sender can cancel a proposed task';
    end if;
    new.cancelled_at := now();
  elsif old.status = 'accepted' and new.status = 'completed' then
    if auth.uid() <> old.assigned_to then
      raise exception 'Only the assignee can mark a task completed';
    end if;
    new.completed_at := now();
  elsif old.status = 'accepted' and new.status = 'cancelled' then
    if auth.uid() not in (old.created_by, old.assigned_to) then
      raise exception 'Only a task participant can cancel an accepted task';
    end if;
    new.cancelled_at := now();
  else
    raise exception 'Invalid task state transition';
  end if;

  return new;
end;
$$;

create trigger relationship_tasks_guard_state
before insert or update on public.relationship_tasks
for each row execute function public.guard_relationship_task_state();

create trigger relationship_tasks_set_updated_at
before update on public.relationship_tasks
for each row execute function public.set_updated_at();

alter table public.relationships enable row level security;
alter table public.relationship_tasks enable row level security;

create policy "participants read their relationships"
on public.relationships for select to authenticated
using (initiator_id = auth.uid() or invitee_id = auth.uid());

create policy "verified matched adults may invite"
on public.relationships for insert to authenticated
with check (
  initiator_id = auth.uid()
  and status = 'pending'
  and public.can_view_profile(invitee_id)
  and exists (
    select 1 from public.likes l1
    join public.likes l2
      on l2.sender_id = l1.recipient_id
     and l2.recipient_id = l1.sender_id
    where l1.sender_id = auth.uid()
      and l1.recipient_id = invitee_id
  )
);

create policy "invitee accepts or participants pause or end"
on public.relationships for update to authenticated
using (initiator_id = auth.uid() or invitee_id = auth.uid())
with check (initiator_id = auth.uid() or invitee_id = auth.uid());

create policy "participants read relationship tasks"
on public.relationship_tasks for select to authenticated
using (public.is_relationship_participant(relationship_id));

create policy "participants create tasks in active relationships"
on public.relationship_tasks for insert to authenticated
with check (
  created_by = auth.uid()
  and assigned_to <> auth.uid()
  and public.is_relationship_participant(relationship_id)
  and exists (
    select 1 from public.relationships r
    where r.id = relationship_id and r.status = 'active'
      and (r.initiator_id = assigned_to or r.invitee_id = assigned_to)
  )
);

create policy "participants update task state"
on public.relationship_tasks for update to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and (created_by = auth.uid() or assigned_to = auth.uid())
)
with check (
  public.is_relationship_participant(relationship_id)
  and (created_by = auth.uid() or assigned_to = auth.uid())
);

revoke all on table public.relationships, public.relationship_tasks from public, anon, authenticated;
grant select, insert on table public.relationships to authenticated;
grant update (status) on table public.relationships to authenticated;
grant select, insert on table public.relationship_tasks to authenticated;
grant update (status, response_note) on table public.relationship_tasks to authenticated;

revoke execute on function public.is_relationship_participant(uuid) from public, anon, authenticated;
revoke execute on function public.guard_relationship_state() from public, anon, authenticated;
revoke execute on function public.guard_relationship_task_state() from public, anon, authenticated;
grant execute on function public.is_relationship_participant(uuid) to authenticated;

comment on table public.relationships is
  'Two-person consensual DYNAMIC relationship invitation. Invitee must accept before status becomes active; declined and cancelled invitations are terminal.';
comment on table public.relationship_tasks is
  'Task metadata only. Assignee must accept before completion; either participant may cancel an accepted task.';

-- ===== supabase/migrations/202612040011_intelligence_consent_and_quota.sql =====

-- DOMINUS INTELLIGENCE: explicit AI-processing consent and per-user daily quota.
-- Sensitive scenario inputs are processed in memory and are not stored by this schema.

create table public.ai_processing_consents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  policy_version text not null,
  granted_at timestamptz not null default now(),
  withdrawn_at timestamptz,
  constraint ai_consent_policy_length check (char_length(policy_version) between 1 and 80)
);

create index ai_processing_consents_active_idx
  on public.ai_processing_consents(user_id, withdrawn_at, granted_at desc);

create or replace function public.guard_ai_consent_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if old.id <> new.id
     or old.user_id <> new.user_id
     or old.policy_version <> new.policy_version
     or old.granted_at <> new.granted_at then
    raise exception 'AI consent history is immutable';
  end if;
  if old.withdrawn_at is not null or new.withdrawn_at is null then
    raise exception 'AI consent can only be withdrawn once';
  end if;
  return new;
end;
$$;

create trigger ai_processing_consents_guard_update
before update on public.ai_processing_consents
for each row execute function public.guard_ai_consent_update();

alter table public.ai_processing_consents enable row level security;

create policy "users read own AI processing consents"
on public.ai_processing_consents for select to authenticated
using (user_id = auth.uid());

create policy "verified adults grant own AI processing consent"
on public.ai_processing_consents for insert to authenticated
with check (
  user_id = auth.uid()
  and public.can_submit_profile_consent()
);

create policy "users withdraw own AI processing consent"
on public.ai_processing_consents for update to authenticated
using (user_id = auth.uid() and withdrawn_at is null)
with check (user_id = auth.uid() and withdrawn_at is not null);

create table public.intelligence_usage (
  user_id uuid not null references auth.users(id) on delete cascade,
  usage_day date not null,
  request_count integer not null default 0 check (request_count between 0 and 5),
  updated_at timestamptz not null default now(),
  primary key(user_id, usage_day)
);

alter table public.intelligence_usage enable row level security;
-- No direct API policies or table grants. Only the quota function can mutate this table.

create or replace function public.can_use_intelligence()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    auth.uid() is not null
    and public.is_age_verified(auth.uid())
    and exists (
      select 1 from public.ai_processing_consents c
      where c.user_id = auth.uid()
        and c.withdrawn_at is null
    );
$$;

create or replace function public.consume_intelligence_quota()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := auth.uid();
  allowed boolean := false;
begin
  if current_user_id is null or not public.can_use_intelligence() then
    return false;
  end if;

  insert into public.intelligence_usage(user_id, usage_day, request_count)
  values (current_user_id, (now() at time zone 'utc')::date, 1)
  on conflict (user_id, usage_day)
  do update set
    request_count = public.intelligence_usage.request_count + 1,
    updated_at = now()
  where public.intelligence_usage.request_count < 5
  returning true into allowed;

  return coalesce(allowed, false);
end;
$$;

revoke all on table public.ai_processing_consents, public.intelligence_usage from public, anon, authenticated;
grant select, insert on table public.ai_processing_consents to authenticated;
grant update (withdrawn_at) on table public.ai_processing_consents to authenticated;

revoke execute on function public.guard_ai_consent_update() from public, anon, authenticated;
revoke execute on function public.can_use_intelligence() from public, anon, authenticated;
revoke execute on function public.consume_intelligence_quota() from public, anon, authenticated;
grant execute on function public.can_use_intelligence() to authenticated;
grant execute on function public.consume_intelligence_quota() to authenticated;

comment on table public.ai_processing_consents is
  'Separate, revocable opt-in for sending user-provided scenario inputs to the AI processor. Consent history is immutable.';
comment on table public.intelligence_usage is
  'Internal per-user UTC daily request counter. No direct client table access.';

-- ===== supabase/migrations/202612040012_shared_roulette.sql =====

-- DOMINUS shared Roulette: simultaneous reveal and explicit two-person acceptance.
-- Development migration. Apply incrementally; do not rerun the empty-project bootstrap.

create table public.roulette_activity_pool (
  id uuid primary key default gen_random_uuid(),
  category text not null check (category in ('discipline','reward','challenge','service','mental','competition','surprise')),
  title text not null check (char_length(title) between 3 and 120),
  description text not null check (char_length(description) between 10 and 800),
  duration_minutes integer not null check (duration_minutes between 5 and 90),
  intensity text not null check (intensity in ('low','moderate')),
  mode text not null check (mode in ('remote','in_person','hybrid')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.roulette_sessions (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  created_by uuid not null references auth.users(id) on delete cascade,
  category text not null check (category in ('discipline','reward','challenge','service','mental','competition','surprise')),
  status text not null default 'waiting' check (status in ('waiting','revealed','accepted','declined','cancelled')),
  activity_id uuid references public.roulette_activity_pool(id),
  title text,
  description text,
  duration_minutes integer,
  intensity text,
  mode text,
  created_at timestamptz not null default now(),
  revealed_at timestamptz,
  resolved_at timestamptz,
  constraint roulette_reveal_fields check (
    (status = 'waiting' and activity_id is null and title is null and revealed_at is null)
    or
    (status <> 'waiting' and activity_id is not null and title is not null and revealed_at is not null)
    or status = 'cancelled'
  )
);

create unique index roulette_one_open_session_per_relationship
  on public.roulette_sessions(relationship_id)
  where status in ('waiting','revealed');

create table public.roulette_ready (
  session_id uuid not null references public.roulette_sessions(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  ready_at timestamptz not null default now(),
  primary key (session_id,user_id)
);

create table public.roulette_responses (
  session_id uuid not null references public.roulette_sessions(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  decision text not null check (decision in ('accepted','declined')),
  responded_at timestamptz not null default now(),
  primary key (session_id,user_id)
);

create index roulette_sessions_relationship_idx
  on public.roulette_sessions(relationship_id,created_at desc);

-- A curated low-risk starter pool. Add and review activities through migrations.
insert into public.roulette_activity_pool
(category,title,description,duration_minutes,intensity,mode) values
('discipline','Den fokuserede time','Sub vælger én aftalt praktisk opgave og gennemfører den med fuld opmærksomhed. Dominant aftaler på forhånd, hvad der tæller som færdigt.',20,'low','hybrid'),
('discipline','Dagens struktur','Sub udarbejder en realistisk plan med tre mål og deler den med Dominant til en fælles gennemgang.',15,'low','remote'),
('discipline','Orden i detaljen','Sub organiserer et lille, på forhånd aftalt område og afslutter med en kort status.',20,'low','hybrid'),
('discipline','Præcision','Sub følger en fælles aftalt sekvens på fem ufarlige trin. Begge gennemgår bagefter, hvad der fungerede.',10,'low','remote'),
('discipline','Rolig rutine','Sub gennemfører en aftalt aftenrutine og giver besked, når den er afsluttet.',15,'low','remote'),
('reward','Dagens privilegium','Dominant vælger mellem tre forkælelser, som Sub på forhånd har godkendt. Sub vælger frit én af dem.',10,'low','hybrid'),
('reward','Anerkendelse','Sub deler tre ting, vedkommende er stolt af. Dominant giver konkret og oprigtig anerkendelse.',10,'low','remote'),
('reward','Sanselig pause','Sub vælger en behagelig, ikke-seksuel pauseaktivitet fra en fælles forhåndsgodkendt liste.',15,'low','hybrid'),
('reward','Personlig playlist','Sub sammensætter fem numre til en fælles stemning og fortæller, hvorfor de er valgt.',15,'low','remote'),
('reward','En lille overraskelse','Sub vælger en lille positiv overraskelse til sig selv inden for et på forhånd aftalt budget og deler oplevelsen.',20,'low','hybrid'),
('challenge','Komfortzone','Sub vælger en lille, frivillig udfordring, som føles spændende og overskuelig. Dominant støtter og følger op.',15,'low','hybrid'),
('challenge','Fokusprøven','Sub gennemfører en koncentrationsøvelse i ti minutter uden digitale forstyrrelser.',10,'low','remote'),
('challenge','Modige ord','Sub formulerer ét ønske og én grænse tydeligt. Dominant lytter og gengiver, hvad der blev hørt.',15,'low','remote'),
('challenge','Tre forsøg','Sub prøver en ufarlig færdighed tre gange og noterer, hvad der blev bedre fra forsøg til forsøg.',20,'low','hybrid'),
('challenge','Det lille initiativ','Sub planlægger en fælles aktivitet med to valgmuligheder, som begge kan sige ja eller nej til.',20,'low','remote'),
('service','En lille tjeneste','Sub udfører en på forhånd aftalt, praktisk tjeneste, som gør hverdagen lettere for Dominant.',15,'low','hybrid'),
('service','Omsorg i praksis','Sub forbereder en kop te eller kaffe eller en anden lille gestus, som modtageren ønsker.',10,'low','in_person'),
('service','Planlæg oplevelsen','Sub finder to forslag til en fælles, budgetvenlig oplevelse og præsenterer dem.',20,'low','remote'),
('service','Et hjælpsomt øjeblik','Sub spørger, hvilken lille praktisk opgave der vil være mest hjælpsom i dag, og aftaler omfanget først.',10,'low','hybrid'),
('service','Taknemmelighed','Sub skriver en kort besked med tre konkrete ting, der værdsættes ved relationen.',10,'low','remote'),
('mental','Tre refleksioner','Sub svarer på tre spørgsmål: Hvad gav tryghed? Hvad var sjovt? Hvad vil Sub justere næste gang? Dominant lytter og følger op.',15,'low','remote'),
('mental','Grænser og ønsker','Sub beskriver ét ønske, én grænse og ét spørgsmål. Dominant lytter og gengiver forståelsen.',20,'low','remote'),
('mental','Tillidsbarometer','Sub giver dagens dynamik en score fra 1 til 5 og forklarer, hvad der kan løfte den ét trin. Dominant lytter og følger op.',10,'low','remote'),
('mental','Nærvær','Sub vælger en rolig fælles aktivitet uden telefoner. Begge kan vælge en anden aktivitet eller stoppe.',20,'low','in_person'),
('mental','Eftertanke','Sub skriver tre linjer om en positiv oplevelse fra relationen og deler kun det, vedkommende ønsker.',10,'low','remote'),
('competition','Bedst af tre','Sub vælger et lille spil. Spil tre runder; vinderen vælger næste fælles, ufarlige aktivitet.',15,'low','hybrid'),
('competition','Hukommelsesduel','Dominant lægger fem hverdagsgenstande frem. Sub observerer dem i 20 sekunder og nævner så mange som muligt.',10,'low','in_person'),
('competition','Kreativ på tid','Sub laver en lille tegning, tekst eller collage på ti minutter. Resultatet bedømmes på kreativitet, ikke perfektion.',15,'low','remote'),
('competition','Quizzen','Dominant laver fem spørgsmål om et fælles interesseområde. Sub får ét point per rigtigt svar.',10,'low','remote'),
('competition','Mission mulig','Sub løser en lille praktisk mission inden for 15 minutter. Opgaven aftales konkret og kan altid afvises.',15,'low','hybrid'),
('surprise','Overraskelsesmoment','Sub finder på en lille positiv overraskelse til Dominant. Den skal være inden for jeres aftaler og uden økonomisk pres.',20,'low','hybrid'),
('surprise','Vælg en stemning','Sub vælger én af tre fælles stemninger: rolig, legende eller fokuseret. Dominant vælger en aktivitet inden for den.',10,'low','remote'),
('surprise','Hemmelig detalje','Sub forbereder en lille, ufarlig detalje til næste møde og fortæller kun, hvor længe forberedelsen tager.',15,'low','hybrid'),
('surprise','Uventet spørgsmål','Sub stiller Dominant et spørgsmål, som kan åbne en ny samtale. Begge må springe over.',10,'low','remote'),
('surprise','Mini-eventyr','Sub foreslår en kort gåtur eller hjemmeaktivitet med to mulige ruter eller temaer.',20,'low','in_person');

alter table public.roulette_activity_pool enable row level security;
alter table public.roulette_sessions enable row level security;
alter table public.roulette_ready enable row level security;
alter table public.roulette_responses enable row level security;

revoke all on public.roulette_activity_pool, public.roulette_sessions, public.roulette_ready, public.roulette_responses from public, anon, authenticated;
grant select on public.roulette_sessions to authenticated;

create policy "participants read their roulette sessions"
on public.roulette_sessions for select to authenticated
using (public.is_relationship_participant(relationship_id));

create or replace function public.create_roulette_session(target_relationship_id uuid, target_category text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_session_id uuid;
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise') then
    raise exception 'Invalid roulette category';
  end if;
  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  insert into public.roulette_sessions(relationship_id,created_by,category)
  values(target_relationship_id,auth.uid(),target_category)
  returning id into new_session_id;
  return new_session_id;
end;
$$;

create or replace function public.mark_roulette_ready(target_session_id uuid)
returns table(session_status text, activity_title text, activity_description text, activity_duration integer, activity_intensity text, activity_mode text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  ready_count integer;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id = target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  select * into relationship_row from public.relationships r
  where r.id = session_row.relationship_id for update;
  if not found or relationship_row.status <> 'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  if session_row.status <> 'waiting' then
    return query select session_row.status,
      case when session_row.status in ('revealed','accepted','declined') then session_row.title else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.description else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.duration_minutes else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.intensity else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.mode else null end;
    return;
  end if;
  insert into public.roulette_ready(session_id,user_id)
  values(target_session_id,auth.uid()) on conflict do nothing;
  select count(*) into ready_count from public.roulette_ready rr where rr.session_id = target_session_id;
  if ready_count = 2 then
    select * into chosen from public.roulette_activity_pool p
    where p.category = session_row.category and p.active = true
    order by random() limit 1;
    if not found then raise exception 'No active roulette activities in this category'; end if;
    update public.roulette_sessions s set
      status='revealed',activity_id=chosen.id,title=chosen.title,description=chosen.description,
      duration_minutes=chosen.duration_minutes,intensity=chosen.intensity,mode=chosen.mode,
      revealed_at=now()
    where s.id=target_session_id returning * into session_row;
  end if;
  return query select session_row.status,
    case when session_row.status='revealed' then session_row.title else null end,
    case when session_row.status='revealed' then session_row.description else null end,
    case when session_row.status='revealed' then session_row.duration_minutes else null end,
    case when session_row.status='revealed' then session_row.intensity else null end,
    case when session_row.status='revealed' then session_row.mode else null end;
end;
$$;

create or replace function public.respond_roulette(target_session_id uuid, target_decision text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  accepted_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid response'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if session_row.status <> 'revealed' then raise exception 'Roulette result is not awaiting a response'; end if;
  if target_decision = 'accepted' then
    select * into relationship_row from public.relationships r
    where r.id = session_row.relationship_id for update;
    if not found or relationship_row.status <> 'active'
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id) then
      raise exception 'Both verified adults must remain in an active relationship';
    end if;
  end if;
  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision);
  if target_decision='declined' then
    update public.roulette_sessions set status='declined',resolved_at=now() where id=target_session_id;
    return 'declined';
  end if;
  select count(*) into accepted_count from public.roulette_responses rr
  where rr.session_id=target_session_id and rr.decision='accepted';
  if accepted_count=2 then
    update public.roulette_sessions set status='accepted',resolved_at=now() where id=target_session_id;
    return 'accepted';
  end if;
  return 'awaiting_other';
end;
$$;

create or replace function public.cancel_roulette_session(target_session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if session_row.status not in ('waiting','revealed') then return false; end if;
  update public.roulette_sessions set status='cancelled',resolved_at=now() where id=target_session_id;
  return true;
end;
$$;

revoke all on function public.create_roulette_session(uuid,text) from public,anon;
revoke all on function public.mark_roulette_ready(uuid) from public,anon;
revoke all on function public.respond_roulette(uuid,text) from public,anon;
revoke all on function public.cancel_roulette_session(uuid) from public,anon;
grant execute on function public.create_roulette_session(uuid,text) to authenticated;
grant execute on function public.mark_roulette_ready(uuid) to authenticated;
grant execute on function public.respond_roulette(uuid,text) to authenticated;
grant execute on function public.cancel_roulette_session(uuid) to authenticated;


-- A participant can inspect only their own readiness/decision; the other party's
-- private response is never exposed through direct table access.
create or replace function public.get_my_roulette_state(target_session_id uuid)
returns table(is_ready boolean, my_decision text)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.roulette_sessions s
    where s.id = target_session_id
      and public.is_relationship_participant(s.relationship_id)
  ) then
    raise exception 'Roulette session not found';
  end if;
  return query
    select
      exists(select 1 from public.roulette_ready rr where rr.session_id = target_session_id and rr.user_id = auth.uid()),
      (select rp.decision from public.roulette_responses rp where rp.session_id = target_session_id and rp.user_id = auth.uid());
end;
$$;

revoke all on function public.get_my_roulette_state(uuid) from public,anon;
grant execute on function public.get_my_roulette_state(uuid) to authenticated;


-- Publish session state changes so both participants see the reveal and decisions live.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'roulette_sessions'
  ) then
    alter publication supabase_realtime add table public.roulette_sessions;
  end if;
end;
$$;

comment on table public.roulette_sessions is
  'Shared two-person Roulette. The activity is not selected or exposed until both participants explicitly mark themselves ready; each participant must then accept the revealed activity.';

-- ===== supabase/migrations/202612040013_match_chat.sql =====

-- DOMINUS CONNECT chat: mutual-match invitation, explicit acceptance and private messaging.
-- A mutual like alone does not open a conversation.

create or replace function public.can_chat_with(target_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    auth.uid() is not null
    and target_user_id is not null
    and target_user_id <> auth.uid()
    and public.is_age_verified(auth.uid())
    and public.is_age_verified(target_user_id)
    and public.has_active_profile_consent(auth.uid())
    and public.has_active_profile_consent(target_user_id)
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.is_visible = true
    )
    and exists (
      select 1 from public.profiles p
      where p.id = target_user_id and p.is_visible = true
    )
    and exists (
      select 1 from public.likes a
      join public.likes b
        on b.sender_id = a.recipient_id
       and b.recipient_id = a.sender_id
      where a.sender_id = auth.uid()
        and a.recipient_id = target_user_id
    )
    and not exists (
      select 1 from public.blocks bl
      where (bl.blocker_id = auth.uid() and bl.blocked_id = target_user_id)
         or (bl.blocker_id = target_user_id and bl.blocked_id = auth.uid())
    );
$$;

revoke all on function public.can_chat_with(uuid) from public, anon;
grant execute on function public.can_chat_with(uuid) to authenticated;

create table public.chat_conversations (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending','active','declined','closed')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  closed_at timestamptz,
  constraint chat_conversations_no_self check (requester_id <> recipient_id),
  constraint chat_conversations_response_time check (
    (status = 'pending' and responded_at is null)
    or (status in ('active','declined') and responded_at is not null)
    or status = 'closed'
  ),
  constraint chat_conversations_closed_time check (
    (status in ('closed','declined') and closed_at is not null)
    or (status in ('pending','active') and closed_at is null)
  )
);

create unique index chat_one_open_conversation_per_pair
  on public.chat_conversations (
    least(requester_id, recipient_id),
    greatest(requester_id, recipient_id)
  )
  where status in ('pending','active');

create index chat_conversations_requester_idx
  on public.chat_conversations (requester_id, created_at desc);
create index chat_conversations_recipient_idx
  on public.chat_conversations (recipient_id, created_at desc);

create or replace function public.guard_chat_conversation_state()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- Trusted SECURITY DEFINER cleanup triggers may close chats after an eligibility
  -- change. Ordinary clients cannot impersonate the postgres execution role.
  if tg_op = 'UPDATE' and new.status = 'closed' and current_user = 'postgres' then
    new.closed_at := coalesce(new.closed_at, now());
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.requester_id <> auth.uid()
       or new.status <> 'pending'
       or new.responded_at is not null
       or new.closed_at is not null
       or not public.can_chat_with(new.recipient_id) then
      raise exception 'A chat invitation requires a mutual match and eligible adults';
    end if;
    return new;
  end if;

  if new.id <> old.id
     or new.requester_id <> old.requester_id
     or new.recipient_id <> old.recipient_id
     or new.created_at <> old.created_at then
    raise exception 'Conversation identity is immutable';
  end if;

  if new.status = old.status then
    if new.responded_at is distinct from old.responded_at
       or new.closed_at is distinct from old.closed_at then
      raise exception 'Conversation timestamps are system-managed';
    end if;
    return new;
  end if;

  if old.status = 'pending' and new.status in ('active','declined') then
    if auth.uid() <> old.recipient_id then
      raise exception 'Only the recipient can accept or decline a chat invitation';
    end if;
    if not public.can_chat_with(old.requester_id) then
      raise exception 'Chat eligibility has changed';
    end if;
    new.responded_at := now();
    if new.status = 'declined' then new.closed_at := now(); end if;
  elsif old.status = 'pending' and new.status = 'closed' then
    if auth.uid() <> old.requester_id then
      raise exception 'Only the requester can withdraw a pending invitation';
    end if;
    new.closed_at := now();
  elsif old.status = 'active' and new.status = 'closed' then
    if auth.uid() not in (old.requester_id, old.recipient_id) then
      raise exception 'Only a conversation participant can close the chat';
    end if;
    new.closed_at := now();
  else
    raise exception 'Invalid chat conversation state transition';
  end if;
  return new;
end;
$$;

create trigger chat_conversations_guard_state
before insert or update on public.chat_conversations
for each row execute function public.guard_chat_conversation_state();

create or replace function public.close_chats_for_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_user_id uuid;
begin
  if tg_table_name = 'blocks' then
    target_user_id := new.blocker_id;
  elsif tg_table_name = 'profile_consents' then
    target_user_id := new.user_id;
  elsif tg_table_name = 'age_assurance' then
    target_user_id := new.user_id;
  elsif tg_table_name = 'likes' then
    target_user_id := old.sender_id;
  elsif tg_table_name = 'profiles' then
    target_user_id := new.id;
  end if;

  if target_user_id is not null then
    update public.chat_conversations c
       set status = 'closed', closed_at = now()
     where c.status in ('pending','active')
       and (c.requester_id = target_user_id or c.recipient_id = target_user_id)
       and (
         not public.is_age_verified(c.requester_id)
         or not public.is_age_verified(c.recipient_id)
         or not public.has_active_profile_consent(c.requester_id)
         or not public.has_active_profile_consent(c.recipient_id)
         or not exists (select 1 from public.profiles p where p.id = c.requester_id and p.is_visible = true)
         or not exists (select 1 from public.profiles p where p.id = c.recipient_id and p.is_visible = true)
         or not exists (
           select 1 from public.likes a
           join public.likes b on b.sender_id = a.recipient_id and b.recipient_id = a.sender_id
           where a.sender_id = c.requester_id and a.recipient_id = c.recipient_id
         )
         or exists (
           select 1 from public.blocks b
           where (b.blocker_id = c.requester_id and b.blocked_id = c.recipient_id)
              or (b.blocker_id = c.recipient_id and b.blocked_id = c.requester_id)
         )
       );
  end if;
  return new;
end;
$$;

revoke all on function public.close_chats_for_user() from public, anon, authenticated;

create trigger close_chats_after_block
after insert on public.blocks
for each row execute function public.close_chats_for_user();

create trigger close_chats_after_consent_withdrawal
after update of withdrawn_at on public.profile_consents
for each row
when (old.withdrawn_at is null and new.withdrawn_at is not null)
execute function public.close_chats_for_user();

create trigger close_chats_after_age_assurance_change
after update of status, expires_at on public.age_assurance
for each row
execute function public.close_chats_for_user();

create trigger close_chats_after_unlike
after delete on public.likes
for each row execute function public.close_chats_for_user();

create trigger close_chats_after_profile_hidden
after update of is_visible on public.profiles
for each row
when (old.is_visible is distinct from new.is_visible)
execute function public.close_chats_for_user();

create table public.chat_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.chat_conversations(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null,
  created_at timestamptz not null default now(),
  constraint chat_messages_body_length check (char_length(btrim(body)) between 1 and 3000)
);

create index chat_messages_conversation_idx
  on public.chat_messages (conversation_id, created_at desc);

create or replace function public.guard_chat_message_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  other_user_id uuid;
begin
  if new.sender_id <> auth.uid() then
    raise exception 'Messages must be sent by the authenticated participant';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.id = new.conversation_id
  for update;

  if not found or conversation_row.status <> 'active'
     or auth.uid() not in (conversation_row.requester_id, conversation_row.recipient_id) then
    raise exception 'An active chat conversation is required';
  end if;

  other_user_id := case
    when auth.uid() = conversation_row.requester_id then conversation_row.recipient_id
    else conversation_row.requester_id
  end;

  if not public.can_chat_with(other_user_id) then
    raise exception 'Chat is unavailable because eligibility or consent changed';
  end if;

  new.created_at := now();
  return new;
end;
$$;

create trigger chat_messages_guard_insert
before insert on public.chat_messages
for each row execute function public.guard_chat_message_insert();

alter table public.chat_conversations enable row level security;
alter table public.chat_messages enable row level security;

create policy "participants read their chat conversations"
on public.chat_conversations for select to authenticated
using (requester_id = auth.uid() or recipient_id = auth.uid());

create policy "matched adults may request a chat"
on public.chat_conversations for insert to authenticated
with check (
  requester_id = auth.uid()
  and status = 'pending'
  and public.can_chat_with(recipient_id)
);

create policy "participants may respond to or close a chat"
on public.chat_conversations for update to authenticated
using (requester_id = auth.uid() or recipient_id = auth.uid())
with check (requester_id = auth.uid() or recipient_id = auth.uid());

create policy "participants read active chat messages"
on public.chat_messages for select to authenticated
using (
  exists (
    select 1 from public.chat_conversations c
    where c.id = conversation_id
      and c.status = 'active'
      and (c.requester_id = auth.uid() or c.recipient_id = auth.uid())
      and public.can_chat_with(case when c.requester_id = auth.uid() then c.recipient_id else c.requester_id end)
  )
);

create policy "participants send messages in active chats"
on public.chat_messages for insert to authenticated
with check (
  sender_id = auth.uid()
  and exists (
    select 1 from public.chat_conversations c
    where c.id = conversation_id
      and c.status = 'active'
      and (c.requester_id = auth.uid() or c.recipient_id = auth.uid())
      and public.can_chat_with(case when c.requester_id = auth.uid() then c.recipient_id else c.requester_id end)
  )
);

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'chat_conversations'
  ) then
    alter publication supabase_realtime add table public.chat_conversations;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'chat_messages'
  ) then
    alter publication supabase_realtime add table public.chat_messages;
  end if;
end;
$$;

revoke all on public.chat_conversations, public.chat_messages from public, anon;
grant select, insert, update on public.chat_conversations to authenticated;
grant select, insert on public.chat_messages to authenticated;

comment on table public.chat_conversations is
  'Private chat invitation and acceptance. A mutual like is not sufficient to open messaging.';
comment on table public.chat_messages is
  'Text-only private chat messages. Attachments, media, read receipts and moderation retention are not part of this initial implementation.';

-- ===== supabase/migrations/202612040014_private_profile_preferences.sql =====

-- DOMINUS private profile preferences
-- These are private owner-only settings. They are never exposed in discovery,
-- matches, chat, shared Roulette or AI requests by this migration.

create table public.profile_preference_consents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  purpose text not null default 'private_profile_preferences'
    check (purpose = 'private_profile_preferences'),
  consent_text_version text not null,
  granted_at timestamptz not null default now(),
  withdrawn_at timestamptz
);

create index profile_preference_consents_active_idx
  on public.profile_preference_consents (user_id, withdrawn_at);

create unique index profile_preference_consents_one_active_idx
  on public.profile_preference_consents (user_id)
  where withdrawn_at is null;

create table public.profile_preferences (
  user_id uuid primary key references auth.users(id) on delete cascade,
  connection_goals text[] not null default '{}'::text[],
  interaction_modes text[] not null default '{}'::text[],
  interest_themes text[] not null default '{}'::text[],
  communication_style text not null default 'not_set',
  updated_at timestamptz not null default now(),
  constraint profile_preferences_goals_allowed check (
    cardinality(connection_goals) <= 6
    and connection_goals <@ array[
      'relationship','friendship','community','long_term_dynamic',
      'exploration','not_sure'
    ]::text[]
  ),
  constraint profile_preferences_modes_allowed check (
    cardinality(interaction_modes) <= 3
    and interaction_modes <@ array['online','in_person','hybrid']::text[]
  ),
  constraint profile_preferences_themes_allowed check (
    cardinality(interest_themes) <= 8
    and interest_themes <@ array[
      'communication','trust','structure','service','rituals','games',
      'creativity','learning','care','leadership','collaboration'
    ]::text[]
  ),
  constraint profile_preferences_communication_allowed check (
    communication_style in ('not_set','direct','thoughtful','structured','spontaneous')
  )
);

create or replace function public.guard_profile_preference_consent_update()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if old.user_id <> new.user_id
     or old.purpose <> new.purpose
     or old.consent_text_version <> new.consent_text_version
     or old.granted_at <> new.granted_at
     or old.id <> new.id then
    raise exception 'Preference consent history is immutable';
  end if;
  if old.withdrawn_at is not null or new.withdrawn_at is null then
    raise exception 'Preference consent can only be withdrawn once';
  end if;
  return new;
end;
$$;

create or replace function public.delete_private_preferences_on_withdrawal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.withdrawn_at is null and new.withdrawn_at is not null then
    delete from public.profile_preferences where user_id = old.user_id;
  end if;
  return new;
end;
$$;

create trigger profile_preference_consents_guard_update
before update on public.profile_preference_consents
for each row execute function public.guard_profile_preference_consent_update();

create trigger profile_preference_consents_delete_data
after update of withdrawn_at on public.profile_preference_consents
for each row execute function public.delete_private_preferences_on_withdrawal();

create trigger profile_preferences_set_updated_at
before update on public.profile_preferences
for each row execute function public.set_updated_at();

alter table public.profile_preference_consents enable row level security;
alter table public.profile_preferences enable row level security;

create policy "users read their own preference consent history"
on public.profile_preference_consents for select to authenticated
using (user_id = auth.uid());

create policy "verified adults record their own preference consent"
on public.profile_preference_consents for insert to authenticated
with check (
  user_id = auth.uid()
  and purpose = 'private_profile_preferences'
  and public.can_submit_profile_consent()
);

create policy "users may withdraw their own preference consent"
on public.profile_preference_consents for update to authenticated
using (user_id = auth.uid() and withdrawn_at is null)
with check (user_id = auth.uid() and withdrawn_at is not null);

create policy "users read their own private preferences"
on public.profile_preferences for select to authenticated
using (user_id = auth.uid());

create policy "verified users manage preferences with active consent"
on public.profile_preferences for insert to authenticated
with check (
  user_id = auth.uid()
  and public.can_submit_profile_consent()
  and exists (
    select 1 from public.profile_preference_consents c
    where c.user_id = auth.uid()
      and c.purpose = 'private_profile_preferences'
      and c.withdrawn_at is null
  )
);

create policy "verified users update preferences with active consent"
on public.profile_preferences for update to authenticated
using (user_id = auth.uid())
with check (
  user_id = auth.uid()
  and public.can_submit_profile_consent()
  and exists (
    select 1 from public.profile_preference_consents c
    where c.user_id = auth.uid()
      and c.purpose = 'private_profile_preferences'
      and c.withdrawn_at is null
  )
);

create policy "users delete their own private preferences"
on public.profile_preferences for delete to authenticated
using (user_id = auth.uid());

revoke all on public.profile_preference_consents, public.profile_preferences
from public, anon, authenticated;
grant select, insert, update on public.profile_preference_consents to authenticated;
grant select, insert, update, delete on public.profile_preferences to authenticated;

revoke all on function public.guard_profile_preference_consent_update() from public, anon, authenticated;
revoke all on function public.delete_private_preferences_on_withdrawal() from public, anon, authenticated;

comment on table public.profile_preference_consents is
  'Separate, revocable consent history for private profile preference processing.';
comment on table public.profile_preferences is
  'Private owner-only preference settings. Never expose through public profile, match, chat or AI APIs without a separately reviewed consent flow.';

-- ===== supabase/migrations/202612050015_roulette_activity_quality.sql =====

-- DOMINUS Roulette activity quality standard.
-- Apply after 202612040012_shared_roulette.sql. Safe for existing development data.

alter table public.roulette_activity_pool
  add column completion_criteria text;

alter table public.roulette_sessions
  add column completion_criteria text;

update public.roulette_activity_pool p
set
  description = v.description,
  completion_criteria = v.completion_criteria
from (values
  ('Den fokuserede time',
   'Sub gennemfører én på forhånd valgt praktisk opgave med fuld opmærksomhed. Opgavens omfang aftales før start; Dominant følger kun op som observatør, hvis det er ønsket.',
   'Den aftalte opgave er udført, og Sub har meldt færdig. Hvis opgaven ikke kan afsluttes inden for 20 minutter, stoppes den og omfanget genforhandles.'),
  ('Dagens struktur',
   'Sub skriver en plan med præcis tre realistiske mål for dagen og deler den med Dominant.',
   'Planen indeholder tre konkrete mål, og Sub har delt den.'),
  ('Orden i detaljen',
   'Sub organiserer ét lille, på forhånd afgrænset område, fx én skuffe eller én hylde.',
   'Det valgte område er organiseret, og Sub har taget stilling til alle genstande i området. Maksimal varighed: 20 minutter.'),
  ('Præcision',
   'Sub gennemfører en på forhånd aftalt sekvens med fem ufarlige trin i den aftalte rækkefølge.',
   'Alle fem trin er gennemført i korrekt rækkefølge, eller Sub har stoppet og meldt, hvilket trin der blev nået.'),
  ('Rolig rutine',
   'Sub gennemfører én selvvalgt, på forhånd aftalt aftenrutine og sender en kort afslutningsbesked.',
   'Rutinen er gennemført, og afslutningsbeskeden er sendt. Rutinen må højst vare 15 minutter.'),
  ('Dagens privilegium',
   'Sub vælger frit én belønning fra en liste med tre muligheder, som begge allerede har godkendt, og modtager den.',
   'Sub har valgt og modtaget én af de tre forhåndsgodkendte belønninger. Ingen valgmulighed må indebære pres eller økonomiske forpligtelser.'),
  ('Anerkendelse',
   'Sub skriver eller fortæller tre konkrete ting, som Sub er stolt af. Sub vælger selv, hvad der deles; Dominant lytter og anerkender.',
   'Tre konkrete punkter er delt, eller Sub har valgt at holde dem private. Aktiviteten afsluttes efter højst 10 minutter.'),
  ('Sanselig pause',
   'Sub vælger én behagelig, ikke-seksuel pauseaktivitet fra en fælles forhåndsgodkendt liste og modtager pausen.',
   'Sub har valgt og gennemført én aktivitet i 15 minutter eller afsluttet tidligere efter eget ønske.'),
  ('Personlig playlist',
   'Sub sammensætter en playlist med præcis fem numre til en ønsket stemning og deler den, hvis Sub har lyst.',
   'Playlisten indeholder fem numre. Deling er frivillig og er ikke et krav for at afslutte opgaven.'),
  ('En lille overraskelse',
   'Sub vælger og gennemfører én lille positiv overraskelse for sig selv inden for et på forhånd aftalt budget på nul kroner.',
   'Én overraskelse er valgt og gennemført. Der må ikke opstå køb, gæld eller økonomisk pres.'),
  ('Komfortzone',
   'Sub vælger én lille, frivillig udfordring fra en på forhånd aftalt liste og gennemfører den i eget tempo.',
   'Sub har enten gennemført den valgte udfordring eller aktivt valgt at stoppe. Valget om at stoppe tæller som en gyldig afslutning.'),
  ('Fokusprøven',
   'Sub gennemfører en koncentrationsøvelse i ti minutter med notifikationer slået fra.',
   'Ti minutters øvelse er gennemført, eller Sub har stoppet tidligere uden negative konsekvenser.'),
  ('Modige ord',
   'Sub formulerer ét ønske og én grænse tydeligt, mundtligt eller skriftligt. Sub bestemmer selv, om indholdet deles.',
   'Ét ønske og én grænse er formuleret. Deling og uddybning er frivillig.'),
  ('Tre forsøg',
   'Sub øver én ufarlig færdighed tre gange og noterer én ting, der ændrede sig mellem første og tredje forsøg.',
   'Tre forsøg er gennemført, og én observation er noteret.'),
  ('Det lille initiativ',
   'Sub planlægger én fælles aktivitet og opstiller præcis to mulige forslag, som begge frit kan afslå.',
   'To konkrete forslag med forventet varighed er skrevet ned og præsenteret. Ingen af forslagene er automatisk accepteret.'),
  ('En lille tjeneste',
   'Sub udfører én praktisk tjeneste for Dominant, som på forhånd er ønsket, afgrænset og godkendt af Sub.',
   'Den aftalte tjeneste er udført inden for 15 minutter. Hvis den viser sig større end aftalt, stoppes den og genforhandles.'),
  ('Omsorg i praksis',
   'Sub vælger og forbereder én lille gestus, fx en kop te eller kaffe, som Sub selv har lyst til at tilbyde.',
   'Én gestus er forberedt og tilbudt. Modtageren kan frit takke nej, og Sub har ingen pligt til at gentage den.'),
  ('Planlæg oplevelsen',
   'Sub finder to konkrete forslag til en fælles oplevelse. Hvert forslag skal have en kort beskrivelse, varighed og forventet pris.',
   'To forslag med beskrivelse, varighed og pris er skrevet ned. Ingen booking eller betaling foretages.'),
  ('Et hjælpsomt øjeblik',
   'Sub vælger én lille praktisk opgave, som Sub frivilligt vil udføre for Dominant, og aftaler omfanget først.',
   'Den afgrænsede opgave er udført inden for 10 minutter, eller Sub har meldt fra før start.'),
  ('Taknemmelighed',
   'Sub skriver tre konkrete ting, Sub værdsætter ved relationen, og deler dem kun, hvis Sub ønsker det.',
   'Tre punkter er skrevet. Deling er frivillig; opgaven kan afsluttes privat.'),
  ('Tre refleksioner',
   'Sub besvarer tre korte spørgsmål: Hvad gav tryghed? Hvad var sjovt? Hvad vil Sub justere næste gang?',
   'Alle tre spørgsmål er besvaret privat eller delt efter eget valg. Maksimal varighed: 15 minutter.'),
  ('Grænser og ønsker',
   'Sub formulerer ét ønske, én grænse og ét spørgsmål om dynamikken. Sub bestemmer selv, hvad der deles.',
   'Ét ønske, én grænse og ét spørgsmål er formuleret. Ingen af punkterne skal forhandles eller accepteres med det samme.'),
  ('Tillidsbarometer',
   'Sub giver dagens dynamik en score fra 1 til 5 og nævner én ting, der kunne løfte oplevelsen ét trin.',
   'En score og ét muligt forbedringspunkt er noteret. Der kræves ingen bestemt score eller forklaring.'),
  ('Nærvær',
   'Sub vælger én rolig fælles aktivitet uden telefoner, fx musik, te eller en kort gåtur. Begge kan vælge en anden aktivitet.',
   'Den valgte aktivitet er gennemført i op til 20 minutter, eller afsluttet tidligere efter ønske.'),
  ('Eftertanke',
   'Sub skriver tre linjer om én positiv oplevelse fra relationen. Sub bestemmer selv, om teksten deles.',
   'Tre linjer er skrevet. Deling er frivillig, og teksten kan slettes efter eget ønske.'),
  ('Bedst af tre',
   'Sub vælger ét lille, ufarligt spil og gennemfører tre runder. Resultatet registreres som point eller sejre.',
   'Præcis tre runder er gennemført, og resultatet er registreret.'),
  ('Hukommelsesduel',
   'Sub observerer fem hverdagsgenstande i 20 sekunder. Derefter nævner Sub så mange som muligt uden at se dem.',
   'Sub har forsøgt at nævne alle fem genstande, og antallet af huskede genstande er registreret.'),
  ('Kreativ på tid',
   'Sub laver en lille tegning, tekst eller collage på ti minutter. Sub vælger selv format og deler kun resultatet, hvis ønsket.',
   'Et kreativt udkast er lavet i op til ti minutter. Kvalitet bedømmes ikke; færdiggørelse eller frivilligt stop afslutter opgaven.'),
  ('Quizzen',
   'Sub besvarer fem på forhånd valgte spørgsmål om et fælles interesseområde. Hvert svar kan gives eller springes over.',
   'Fem spørgsmål er forsøgt besvaret, og antal besvarede spørgsmål er registreret. Det er tilladt at springe over.'),
  ('Mission mulig',
   'Sub gennemfører én lille, ufarlig praktisk mission, som er beskrevet og afgrænset før start.',
   'Den beskrevne mission er afsluttet inden for 15 minutter, eller Sub har stoppet og meldt status.'),
  ('Overraskelsesmoment',
   'Sub finder på én lille positiv overraskelse til Dominant inden for de fælles aftaler og uden køb eller økonomisk pres.',
   'Én overraskelse er forberedt og tilbudt. Modtageren kan frit takke nej.'),
  ('Vælg en stemning',
   'Sub vælger én af tre fælles stemninger: rolig, legende eller fokuseret, og beskriver én aktivitet, der passer til valget.',
   'Én stemning og én konkret aktivitet er valgt. Valget forpligter ikke den anden deltager.'),
  ('Hemmelig detalje',
   'Sub forbereder én lille, ufarlig detalje til næste møde, fx en seddel eller en playliste, uden at afsløre indholdet.',
   'Én detalje er forberedt, og Sub har oplyst den forventede forberedelsestid. Ingen udgift er nødvendig.'),
  ('Uventet spørgsmål',
   'Sub stiller ét åbent spørgsmål, som kan starte en ny samtale. Begge må springe over eller svare senere.',
   'Ét spørgsmål er stillet. Et svar er frivilligt og er ikke en betingelse for at afslutte aktiviteten.'),
  ('Mini-eventyr',
   'Sub foreslår én kort gåtur eller hjemmeaktivitet med to mulige ruter eller temaer.',
   'To konkrete muligheder er beskrevet med forventet varighed. Aktiviteten gennemføres kun, hvis begge vælger den.')
) as v(title, description, completion_criteria)
where p.title = v.title;

update public.roulette_sessions s
set completion_criteria = p.completion_criteria
from public.roulette_activity_pool p
where s.activity_id = p.id
  and s.completion_criteria is null;

alter table public.roulette_activity_pool
  alter column completion_criteria set not null,
  add constraint roulette_activity_completion_length
    check (char_length(completion_criteria) between 10 and 500);

alter table public.roulette_sessions
  add constraint roulette_session_completion_check
  check (
    (status = 'waiting' and completion_criteria is null)
    or
    (status in ('revealed','accepted','declined') and completion_criteria is not null)
    or status = 'cancelled'
  );

create or replace function public.mark_roulette_ready(target_session_id uuid)
returns table(session_status text, activity_title text, activity_description text, activity_duration integer, activity_intensity text, activity_mode text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  ready_count integer;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id = target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  select * into relationship_row from public.relationships r
  where r.id = session_row.relationship_id for update;
  if not found or relationship_row.status <> 'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  if session_row.status <> 'waiting' then
    return query select session_row.status,
      case when session_row.status in ('revealed','accepted','declined') then session_row.title else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.description else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.duration_minutes else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.intensity else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.mode else null end;
    return;
  end if;
  insert into public.roulette_ready(session_id,user_id)
  values(target_session_id,auth.uid()) on conflict do nothing;
  select count(*) into ready_count from public.roulette_ready rr where rr.session_id = target_session_id;
  if ready_count = 2 then
    select * into chosen from public.roulette_activity_pool p
    where p.category = session_row.category and p.active = true
    order by random() limit 1;
    if not found then raise exception 'No active roulette activities in this category'; end if;
    update public.roulette_sessions s set
      status='revealed',activity_id=chosen.id,title=chosen.title,description=chosen.description,
      duration_minutes=chosen.duration_minutes,intensity=chosen.intensity,mode=chosen.mode,
      completion_criteria=chosen.completion_criteria,
      revealed_at=now()
    where s.id=target_session_id returning * into session_row;
  end if;
  return query select session_row.status,
    case when session_row.status='revealed' then session_row.title else null end,
    case when session_row.status='revealed' then session_row.description else null end,
    case when session_row.status='revealed' then session_row.duration_minutes else null end,
    case when session_row.status='revealed' then session_row.intensity else null end,
    case when session_row.status='revealed' then session_row.mode else null end;
end;
$$;

comment on column public.roulette_activity_pool.completion_criteria is
  'Concrete, measurable end condition for the submissive participant; must not require action by the Dominant.';
comment on column public.roulette_sessions.completion_criteria is
  'Snapshot of the activity completion criterion revealed to both participants.';

-- ===== supabase/migrations/202612050016_roulette_cancelled_snapshot.sql =====

-- Preserve completion criteria in cancelled sessions after a result was revealed.
-- A waiting session has no activity snapshot; a cancelled session may or may not.

alter table public.roulette_sessions
  drop constraint if exists roulette_session_completion_check;

alter table public.roulette_sessions
  add constraint roulette_session_completion_check
  check (
    (status = 'waiting' and completion_criteria is null)
    or
    (status in ('revealed','accepted','declined') and completion_criteria is not null)
    or status = 'cancelled'
  );

-- ===== supabase/migrations/202612050017_roulette_stop_after_accept.sql =====

-- DOMINUS Roulette: participants can stop an already accepted activity at any time.
-- An accepted round remains visible as active until either participant stops it.

alter table public.roulette_sessions
  drop constraint if exists roulette_sessions_status_check;

alter table public.roulette_sessions
  add constraint roulette_sessions_status_check
  check (status in ('waiting','revealed','accepted','declined','cancelled','stopped'));

create or replace function public.stop_roulette_session(target_session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into session_row
  from public.roulette_sessions s
  where s.id = target_session_id
  for update;

  if not found or not public.is_relationship_participant(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;

  if session_row.status <> 'accepted' then
    raise exception 'Only an accepted activity can be stopped';
  end if;

  update public.roulette_sessions
     set status = 'stopped', resolved_at = now()
   where id = target_session_id;

  return true;
end;
$$;

revoke all on function public.stop_roulette_session(uuid) from public, anon;
grant execute on function public.stop_roulette_session(uuid) to authenticated;

comment on function public.stop_roulette_session(uuid) is
  'Either participant may stop an accepted Roulette activity at any time. Stopping is final and never triggers a penalty.';

-- ===== supabase/migrations/202612050018_roulette_stopped_snapshot.sql =====

-- Allow the terminal 'stopped' state to retain the revealed activity snapshot.
alter table public.roulette_sessions
  drop constraint if exists roulette_session_completion_check;

alter table public.roulette_sessions
  add constraint roulette_session_completion_check
  check (
    (status = 'waiting' and completion_criteria is null)
    or
    (status in ('revealed','accepted','declined','stopped') and completion_criteria is not null)
    or status = 'cancelled'
  );

-- ===== supabase/migrations/202612050019_roulette_active_round_guard.sql =====

-- Keep an accepted activity as the one active Roulette round for its relationship.
-- Either participant may stop it through stop_roulette_session; only then may a new round begin.

drop index if exists public.roulette_one_open_session_per_relationship;

create unique index roulette_one_open_session_per_relationship
  on public.roulette_sessions(relationship_id)
  where status in ('waiting','revealed','accepted');

comment on index public.roulette_one_open_session_per_relationship is
  'At most one waiting, revealed or mutually accepted Roulette activity may exist per relationship.';

-- ===== supabase/migrations/202612050020_report_moderation.sql =====

-- DOMINUS report moderation: trusted moderator claims, audited decisions, no client-side role assignment.
-- A moderator role must be assigned only through trusted Supabase admin/server tooling
-- in auth.users.app_metadata. Never use user_metadata or a browser-controlled profile field.

alter table public.reports
  add column if not exists reviewed_by uuid references auth.users(id) on delete set null,
  add column if not exists reviewed_at timestamptz,
  add column if not exists resolution_note text;

alter table public.reports
  add constraint reports_resolution_note_length
  check (resolution_note is null or char_length(resolution_note) <= 1000);

create table public.report_moderation_events (
  id uuid primary key default gen_random_uuid(),
  report_id uuid not null references public.reports(id) on delete cascade,
  moderator_id uuid not null references auth.users(id) on delete restrict,
  previous_status text not null check (previous_status in ('received','reviewing','resolved','dismissed')),
  new_status text not null check (new_status in ('received','reviewing','resolved','dismissed')),
  note text,
  created_at timestamptz not null default now(),
  constraint moderation_event_note_length check (note is null or char_length(note) <= 1000)
);

create index report_moderation_events_report_idx
  on public.report_moderation_events(report_id, created_at desc);

alter table public.report_moderation_events enable row level security;

create or replace function public.is_dom_moderator()
returns boolean
language sql
stable
security invoker
set search_path = ''
as $$
  select coalesce(auth.jwt() -> 'app_metadata' ->> 'role' = 'moderator', false);
$$;

revoke all on function public.is_dom_moderator() from public, anon;
grant execute on function public.is_dom_moderator() to authenticated;

drop policy if exists "users read reports they submitted" on public.reports;
create policy "reporters and moderators read reports"
on public.reports for select to authenticated
using (reporter_id = auth.uid() or public.is_dom_moderator());

create policy "moderators read moderation audit"
on public.report_moderation_events for select to authenticated
using (public.is_dom_moderator());

revoke all on public.report_moderation_events from public, anon, authenticated;
grant select on public.report_moderation_events to authenticated;

create or replace function public.moderate_report(
  target_report_id uuid,
  next_status text,
  moderator_note text default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  previous text;
begin
  if auth.uid() is null or not public.is_dom_moderator() then
    raise exception 'Moderator access required' using errcode = '42501';
  end if;

  if next_status not in ('reviewing','resolved','dismissed') then
    raise exception 'Unsupported moderation status' using errcode = '22023';
  end if;

  if moderator_note is not null and char_length(moderator_note) > 1000 then
    raise exception 'Moderation note is too long' using errcode = '22023';
  end if;

  select status into previous
  from public.reports
  where id = target_report_id
  for update;

  if previous is null then
    raise exception 'Report not found' using errcode = 'P0002';
  end if;

  if previous in ('resolved','dismissed') then
    raise exception 'Closed reports cannot be changed' using errcode = '55000';
  end if;

  update public.reports
  set status = next_status,
      reviewed_by = auth.uid(),
      reviewed_at = now(),
      resolution_note = nullif(btrim(moderator_note),'')
  where id = target_report_id;

  insert into public.report_moderation_events
    (report_id,moderator_id,previous_status,new_status,note)
  values
    (target_report_id,auth.uid(),previous,next_status,nullif(btrim(moderator_note),''));

  return true;
end;
$$;

revoke all on function public.moderate_report(uuid,text,text) from public, anon;
grant execute on function public.moderate_report(uuid,text,text) to authenticated;

comment on function public.is_dom_moderator() is
  'Moderator authorization from trusted auth.users.app_metadata role claim; never client-editable user_metadata.';
comment on function public.moderate_report(uuid,text,text) is
  'Audited moderator-only report transition. Terminal states cannot be reopened.';

-- ===== supabase/migrations/202612050021_direct_connect_invitations.sql =====

-- Allow deliberate one-to-one Connect requests without requiring mutual likes.
-- The recipient must have opted into visibility; can_view_profile checks current
-- age assurance for both users, active profile consent and mutual block state.

drop policy if exists "verified matched adults may invite" on public.relationships;

create policy "verified adults may send direct invitations"
on public.relationships for insert to authenticated
with check (
  initiator_id = auth.uid()
  and status = 'pending'
  and public.can_view_profile(invitee_id)
);

-- ===== supabase/migrations/202612050022_relationship_rulesets.sql =====

-- Optional, consent-led rulesets for an active Dominant/submissive relationship.
-- A ruleset is a proposal, not a unilateral source of authority. The recipient
-- must read and explicitly accept it. Requesting changes or declining is always allowed.

create table public.relationship_rulesets (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  version integer not null check (version > 0),
  created_by uuid not null references auth.users(id) on delete cascade,
  assigned_to uuid not null references auth.users(id) on delete cascade,
  title text not null default 'Fælles regelsæt',
  answers jsonb not null,
  document text not null,
  status text not null default 'draft'
    check (status in ('draft','proposed','changes_requested','accepted','declined','withdrawn')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  proposed_at timestamptz,
  accepted_at timestamptz,
  responded_at timestamptz,
  constraint relationship_rulesets_pair_distinct check (created_by <> assigned_to),
  constraint relationship_rulesets_title_length check (char_length(title) between 1 and 100),
  constraint relationship_rulesets_document_length check (char_length(document) between 100 and 12000),
  constraint relationship_rulesets_answers_shape check (
    jsonb_typeof(answers) = 'object'
    and answers ?& array['purpose','communication','expectations','boundaries','routines','responsibilities','privacy','checkins','review','stop_signal']
    and (answers - array['purpose','communication','expectations','boundaries','routines','responsibilities','privacy','checkins','review','stop_signal']::text[]) = '{}'::jsonb
    and char_length(answers->>'purpose') between 1 and 1000
    and char_length(answers->>'communication') between 1 and 1000
    and char_length(answers->>'expectations') between 1 and 1000
    and char_length(answers->>'boundaries') between 1 and 1000
    and char_length(answers->>'routines') between 1 and 1000
    and char_length(answers->>'responsibilities') between 1 and 1000
    and char_length(answers->>'privacy') between 1 and 1000
    and char_length(answers->>'checkins') between 1 and 1000
    and char_length(answers->>'review') between 1 and 1000
    and char_length(answers->>'stop_signal') between 1 and 1000
  ),
  constraint relationship_rulesets_acceptance_time check (
    (status = 'accepted' and accepted_at is not null)
    or (status <> 'accepted' and accepted_at is null)
  ),
  constraint relationship_rulesets_response_time check (
    (status in ('changes_requested','declined') and responded_at is not null)
    or (status not in ('changes_requested','declined') and responded_at is null)
  ),
  constraint relationship_rulesets_proposal_time check (
    (status in ('proposed','changes_requested','accepted','declined') and proposed_at is not null)
    or (status in ('draft','withdrawn') and proposed_at is null)
  ),
  constraint relationship_rulesets_version_unique unique (relationship_id, version)
);

create index relationship_rulesets_relationship_idx
  on public.relationship_rulesets (relationship_id, version desc);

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

create trigger relationship_rulesets_guard_state
before insert or update on public.relationship_rulesets
for each row execute function public.guard_relationship_ruleset();

alter table public.relationship_rulesets enable row level security;

create policy "participants read relationship rulesets"
on public.relationship_rulesets for select to authenticated
using (public.is_relationship_participant(relationship_id));

create policy "participants create ruleset drafts"
on public.relationship_rulesets for insert to authenticated
with check (
  created_by = auth.uid()
  and assigned_to <> auth.uid()
  and public.is_relationship_participant(relationship_id)
);

create policy "ruleset participants update proposal state"
on public.relationship_rulesets for update to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and (created_by = auth.uid() or assigned_to = auth.uid())
)
with check (
  public.is_relationship_participant(relationship_id)
  and (created_by = auth.uid() or assigned_to = auth.uid())
);

revoke all on table public.relationship_rulesets from public, anon, authenticated;
grant select, insert on table public.relationship_rulesets to authenticated;
grant update (title, answers, document, status) on table public.relationship_rulesets to authenticated;
revoke execute on function public.guard_relationship_ruleset() from public, anon, authenticated;

comment on table public.relationship_rulesets is
  'Optional, versioned ruleset proposal for an active Dominant/submissive relationship. The recipient must explicitly accept; it never overrides boundaries or stop rights.';

-- ===== supabase/migrations/202612050023_context_aware_rulesets_roulette.sql =====

-- Context-aware rulesets and Roulette: Remote vs in-person.
-- Top-only physical sessions are visible only to the Dominant who created them.
-- A top-only spin requires a previously accepted in-person ruleset that the
-- recipient agreed could be hidden after acceptance. Shared Roulette remains usable
-- without a ruleset; both participants still accept each revealed activity.

alter table public.relationship_rulesets
  add column if not exists mode text not null default 'remote'
    check (mode in ('remote','in_person')),
  add column if not exists concrete_rules jsonb not null default '{}'::jsonb,
  add column if not exists hide_after_acceptance boolean not null default false;

alter table public.relationship_rulesets
  add constraint relationship_rulesets_concrete_rules_shape check (
    concrete_rules = '{}'::jsonb
    or (
      jsonb_typeof(concrete_rules) = 'object'
      and concrete_rules ?& array['greeting','form_of_address','posture','checkin','task_scope']
      and (concrete_rules - array['greeting','form_of_address','posture','checkin','task_scope']::text[]) = '{}'::jsonb
      and jsonb_typeof(concrete_rules->'greeting') = 'string'
      and jsonb_typeof(concrete_rules->'form_of_address') = 'string'
      and jsonb_typeof(concrete_rules->'posture') = 'string'
      and jsonb_typeof(concrete_rules->'checkin') = 'string'
      and jsonb_typeof(concrete_rules->'task_scope') = 'string'
      and char_length(btrim(concrete_rules->>'greeting')) between 1 and 120
      and char_length(btrim(concrete_rules->>'form_of_address')) between 1 and 120
      and char_length(btrim(concrete_rules->>'posture')) between 1 and 120
      and char_length(btrim(concrete_rules->>'checkin')) between 1 and 120
      and char_length(btrim(concrete_rules->>'task_scope')) between 1 and 120
    )
  ),
  add constraint relationship_rulesets_hide_only_physical check (
    not hide_after_acceptance or mode = 'in_person'
  );

create or replace function public.guard_relationship_ruleset_context()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.mode not in ('remote','in_person')
       or (new.hide_after_acceptance and new.mode <> 'in_person')
       or (new.concrete_rules <> '{}'::jsonb and (
         jsonb_typeof(new.concrete_rules) <> 'object'
         or not (new.concrete_rules ?& array['greeting','form_of_address','posture','checkin','task_scope'])
         or (new.concrete_rules - array['greeting','form_of_address','posture','checkin','task_scope']::text[]) <> '{}'::jsonb
         or jsonb_typeof(new.concrete_rules->'greeting') <> 'string'
         or jsonb_typeof(new.concrete_rules->'form_of_address') <> 'string'
         or jsonb_typeof(new.concrete_rules->'posture') <> 'string'
         or jsonb_typeof(new.concrete_rules->'checkin') <> 'string'
         or jsonb_typeof(new.concrete_rules->'task_scope') <> 'string'
         or char_length(btrim(new.concrete_rules->>'greeting')) not between 1 and 120
         or char_length(btrim(new.concrete_rules->>'form_of_address')) not between 1 and 120
         or char_length(btrim(new.concrete_rules->>'posture')) not between 1 and 120
         or char_length(btrim(new.concrete_rules->>'checkin')) not between 1 and 120
         or char_length(btrim(new.concrete_rules->>'task_scope')) not between 1 and 120
       )) then
      raise exception 'Invalid ruleset mode or concrete rules';
    end if;
    return new;
  end if;

  if new.mode is distinct from old.mode
     or new.concrete_rules is distinct from old.concrete_rules then
    if auth.uid() <> old.created_by or old.status not in ('draft','changes_requested') then
      raise exception 'Only the author may edit context and concrete rules before resubmission';
    end if;
  end if;

  if new.hide_after_acceptance is distinct from old.hide_after_acceptance then
    if auth.uid() <> old.created_by
       or old.status not in ('draft','changes_requested')
       or old.mode <> 'in_person'
       or new.mode <> 'in_person' then
      raise exception 'Only the author may change physical post-acceptance visibility';
    end if;
  end if;

  return new;
end;
$$;

create trigger relationship_rulesets_context_guard
before insert or update on public.relationship_rulesets
for each row execute function public.guard_relationship_ruleset_context();

grant update (mode, concrete_rules, hide_after_acceptance) on public.relationship_rulesets to authenticated;

drop policy if exists "participants read relationship rulesets" on public.relationship_rulesets;
create policy "participants read visible relationship rulesets"
on public.relationship_rulesets for select to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and (
    status <> 'accepted'
    or not hide_after_acceptance
    or created_by = auth.uid()
  )
);

alter table public.roulette_sessions
  add column if not exists interaction_mode text not null default 'remote'
    check (interaction_mode in ('remote','in_person')),
  add column if not exists display_mode text not null default 'shared'
    check (display_mode in ('shared','top_only'));

alter table public.roulette_sessions
  add column if not exists top_only_confirmed_by uuid references auth.users(id),
  add column if not exists top_only_confirmed_at timestamptz,
  add constraint roulette_top_only_confirmation_pair check (
    (top_only_confirmed_by is null and top_only_confirmed_at is null)
    or (display_mode = 'top_only' and top_only_confirmed_by = created_by and top_only_confirmed_at is not null)
  );

alter table public.roulette_sessions
  add constraint roulette_top_only_is_physical check (
    display_mode <> 'top_only' or interaction_mode = 'in_person'
  );

drop policy if exists "participants read their roulette sessions" on public.roulette_sessions;
create policy "participants read shared or own private roulette sessions"
on public.roulette_sessions for select to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and (display_mode = 'shared' or created_by = auth.uid())
);

revoke all on function public.create_roulette_session(uuid,text) from public,anon,authenticated;
drop function if exists public.create_roulette_session(uuid,text);

create or replace function public.create_roulette_session(
  target_relationship_id uuid,
  target_category text,
  target_mode text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_session_id uuid;
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise')
     or target_mode not in ('remote','in_person') then
    raise exception 'Invalid Roulette category or context';
  end if;
  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  insert into public.roulette_sessions(relationship_id,created_by,category,interaction_mode,display_mode)
  values(target_relationship_id,auth.uid(),target_category,target_mode,'shared')
  returning id into new_session_id;
  return new_session_id;
end;
$$;

revoke all on function public.create_roulette_session(uuid,text,text) from public,anon,authenticated;
grant execute on function public.create_roulette_session(uuid,text,text) to authenticated;

create or replace function public.mark_roulette_ready(target_session_id uuid)
returns table(session_status text, activity_title text, activity_description text, activity_duration integer, activity_intensity text, activity_mode text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  ready_count integer;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id = target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or session_row.display_mode <> 'shared' then
    raise exception 'Shared Roulette session not found';
  end if;
  select * into relationship_row from public.relationships r
  where r.id = session_row.relationship_id for update;
  if not found or relationship_row.status <> 'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  if session_row.status <> 'waiting' then
    return query select session_row.status,
      case when session_row.status in ('revealed','accepted','declined') then session_row.title else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.description else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.duration_minutes else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.intensity else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.mode else null end;
    return;
  end if;
  insert into public.roulette_ready(session_id,user_id)
  values(target_session_id,auth.uid()) on conflict do nothing;
  select count(*) into ready_count from public.roulette_ready rr where rr.session_id = target_session_id;
  if ready_count = 2 then
    select * into chosen from public.roulette_activity_pool p
    where p.category = session_row.category and p.active = true
      and p.mode in (session_row.interaction_mode,'hybrid')
    order by random() limit 1;
    if not found then raise exception 'No active Roulette activities for this category and context'; end if;
    update public.roulette_sessions s set
      status='revealed',activity_id=chosen.id,title=chosen.title,description=chosen.description,
      duration_minutes=chosen.duration_minutes,intensity=chosen.intensity,mode=chosen.mode,
      completion_criteria=chosen.completion_criteria,revealed_at=now()
    where s.id=target_session_id returning * into session_row;
  end if;
  return query select session_row.status,
    case when session_row.status='revealed' then session_row.title else null end,
    case when session_row.status='revealed' then session_row.description else null end,
    case when session_row.status='revealed' then session_row.duration_minutes else null end,
    case when session_row.status='revealed' then session_row.intensity else null end,
    case when session_row.status='revealed' then session_row.mode else null end;
end;
$$;

create or replace function public.create_top_only_roulette_session(
  target_relationship_id uuid,
  target_category text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  new_session_id uuid;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise') then
    raise exception 'Invalid Roulette category';
  end if;
  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'dominant'
  ) then
    raise exception 'Only the Dominant may start a top-only physical round';
  end if;
  if not exists (
    select 1 from public.relationship_rulesets rs
    where rs.relationship_id = target_relationship_id
      and rs.mode = 'in_person' and rs.status = 'accepted'
      and rs.hide_after_acceptance = true
      and rs.concrete_rules <> '{}'::jsonb
      and rs.created_by = auth.uid()
      and rs.version = (
        select max(rs_latest.version) from public.relationship_rulesets rs_latest
        where rs_latest.relationship_id = rs.relationship_id
          and rs_latest.mode = 'in_person'
      )
  ) then
    raise exception 'An accepted physical ruleset with top-only display must be in place';
  end if;
  select * into chosen from public.roulette_activity_pool p
  where p.category = target_category and p.active = true
    and p.mode in ('in_person','hybrid')
  order by random() limit 1;
  if not found then raise exception 'No physical Roulette activities in this category'; end if;
  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,
    duration_minutes,intensity,mode,completion_criteria,revealed_at,resolved_at,
    interaction_mode,display_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,chosen.title,
    chosen.description,chosen.duration_minutes,chosen.intensity,chosen.mode,
    chosen.completion_criteria,now(),null,'in_person','top_only'
  ) returning id into new_session_id;
  return new_session_id;
end;
$$;

revoke all on function public.create_top_only_roulette_session(uuid,text) from public,anon;
grant execute on function public.create_top_only_roulette_session(uuid,text) to authenticated;


create or replace function public.confirm_top_only_roulette_session(
  target_session_id uuid,
  target_decision text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then
    raise exception 'Invalid decision';
  end if;
  select * into session_row from public.roulette_sessions s
  where s.id = target_session_id for update;
  if not found or session_row.created_by <> auth.uid()
     or session_row.display_mode <> 'top_only'
     or session_row.interaction_mode <> 'in_person'
     or session_row.status <> 'revealed'
     or not exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='dominant') then
    raise exception 'Private physical Roulette result not found';
  end if;
  select * into rel from public.relationships r
  where r.id=session_row.relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;
  if not exists (
    select 1 from public.relationship_rulesets rs
    where rs.relationship_id=session_row.relationship_id
      and rs.mode='in_person' and rs.status='accepted'
      and rs.hide_after_acceptance=true and rs.concrete_rules <> '{}'::jsonb and rs.created_by=auth.uid()
      and rs.version = (
        select max(rs_latest.version) from public.relationship_rulesets rs_latest
        where rs_latest.relationship_id = rs.relationship_id
          and rs_latest.mode = 'in_person'
      )
  ) then
    raise exception 'The accepted physical ruleset no longer permits top-only display';
  end if;
  update public.roulette_sessions
  set status=target_decision,
      resolved_at=case when target_decision='declined' then now() else null end,
      top_only_confirmed_by=case when target_decision='accepted' then auth.uid() else null end,
      top_only_confirmed_at=case when target_decision='accepted' then now() else null end
  where id=target_session_id;
  return target_decision;
end;
$$;

revoke all on function public.confirm_top_only_roulette_session(uuid,text) from public,anon;
grant execute on function public.confirm_top_only_roulette_session(uuid,text) to authenticated;

-- Keep top-only sessions outside the shared two-person response/cancel RPCs.
create or replace function public.respond_roulette(target_session_id uuid, target_decision text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  accepted_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid response'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or session_row.display_mode <> 'shared'
     or not public.is_relationship_participant(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
  end if;
  if session_row.status <> 'revealed' then raise exception 'Roulette result is not awaiting a response'; end if;
  if target_decision = 'accepted' then
    select * into relationship_row from public.relationships r
    where r.id = session_row.relationship_id for update;
    if not found or relationship_row.status <> 'active'
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id) then
      raise exception 'Both verified adults must remain in an active relationship';
    end if;
  end if;
  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision);
  if target_decision='declined' then
    update public.roulette_sessions set status='declined',resolved_at=now() where id=target_session_id;
    return 'declined';
  end if;
  select count(*) into accepted_count from public.roulette_responses rr
  where rr.session_id=target_session_id and rr.decision='accepted';
  if accepted_count=2 then
    update public.roulette_sessions set status='accepted',resolved_at=now() where id=target_session_id;
    return 'accepted';
  end if;
  return 'awaiting_other';
end;
$$;

create or replace function public.cancel_roulette_session(target_session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or (session_row.display_mode='top_only' and session_row.created_by<>auth.uid()) then
    raise exception 'Roulette session not found';
  end if;
  if session_row.status not in ('waiting','revealed') then return false; end if;
  update public.roulette_sessions set status='cancelled',resolved_at=now() where id=target_session_id;
  return true;
end;
$$;

create or replace function public.get_my_roulette_state(target_session_id uuid)
returns table(is_ready boolean, my_decision text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for share;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or (session_row.display_mode='top_only' and session_row.created_by<>auth.uid()) then
    raise exception 'Roulette session not found';
  end if;
  return query select
    exists(select 1 from public.roulette_ready rr where rr.session_id=target_session_id and rr.user_id=auth.uid()),
    (select rp.decision from public.roulette_responses rp where rp.session_id=target_session_id and rp.user_id=auth.uid());
end;
$$;

revoke all on function public.respond_roulette(uuid,text) from public,anon;
revoke all on function public.cancel_roulette_session(uuid) from public,anon;
revoke all on function public.get_my_roulette_state(uuid) from public,anon;
grant execute on function public.respond_roulette(uuid,text) to authenticated;
grant execute on function public.cancel_roulette_session(uuid) to authenticated;
grant execute on function public.get_my_roulette_state(uuid) to authenticated;

create or replace function public.stop_roulette_session(target_session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id = target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if session_row.status <> 'accepted' then
    raise exception 'Only an accepted activity can be stopped';
  end if;
  update public.roulette_sessions set status='stopped',resolved_at=now()
  where id=target_session_id;
  return true;
end;
$$;

revoke all on function public.stop_roulette_session(uuid) from public,anon;
grant execute on function public.stop_roulette_session(uuid) to authenticated;

comment on column public.roulette_sessions.interaction_mode is
  'Context selected by the user: remote or in_person. The activity pool is filtered to this context or hybrid.';
comment on column public.roulette_sessions.display_mode is
  'shared requires the normal two-person ready/accept flow; top_only is a private physical session visible only to its Dominant creator.';


-- Let the non-viewing participant stop a private physical activity without
-- revealing its identifier or contents to that participant.
create or replace function public.stop_active_top_only_roulette_session(target_relationship_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not public.is_relationship_participant(target_relationship_id) then
    raise exception 'Active relationship not found';
  end if;
  select * into session_row
  from public.roulette_sessions s
  where s.relationship_id = target_relationship_id
    and s.display_mode = 'top_only'
    and s.status = 'accepted'
  order by s.created_at desc
  limit 1
  for update;
  if not found then return false; end if;
  update public.roulette_sessions
  set status = 'stopped', resolved_at = now()
  where id = session_row.id;
  return true;
end;
$$;

revoke all on function public.stop_active_top_only_roulette_session(uuid) from public,anon;
grant execute on function public.stop_active_top_only_roulette_session(uuid) to authenticated;

-- ===== supabase/migrations/202612050024_restrict_ruleset_guard_execution.sql =====

-- The ruleset context guard is invoked only by its table trigger.
-- It is not an application RPC and must not be callable through PostgREST.
revoke all on function public.guard_relationship_ruleset_context() from public, anon, authenticated;

-- ===== supabase/migrations/202612050025_restrict_ruleset_trigger_function_execute.sql =====

-- Trigger functions are invoked by PostgreSQL through their trigger,
-- not through the public PostgREST RPC surface. Existing trigger execution
-- is unaffected when direct EXECUTE grants are revoked.
revoke all on function public.guard_relationship_ruleset_context() from public, anon, authenticated;

-- ===== supabase/migrations/202612050026_restrict_chat_trigger_function_execute.sql =====

-- Chat trigger functions are internal implementation details. PostgreSQL invokes
-- them through their triggers; browser roles must not call them through RPC.
revoke all on function public.guard_chat_conversation_state() from public, anon, authenticated;
revoke all on function public.guard_chat_message_insert() from public, anon, authenticated;

-- ===== supabase/migrations/202612050027_optimize_rls_auth_uid_evaluation.sql =====

-- Avoid per-row evaluation of auth.uid() in RLS policies.
-- Supabase/Postgres can evaluate the scalar subquery once per statement.
-- Policy semantics, roles, commands, and predicates are preserved.
do $$
declare
  policy_record record;
  roles_sql text;
  using_sql text;
  check_sql text;
  create_sql text;
begin
  for policy_record in
    select schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
    from pg_policies
    where schemaname = 'public'
      and (
        coalesce(qual, '') ~* 'auth[.]uid[[:space:]]*[(][[:space:]]*[)]'
        or coalesce(with_check, '') ~* 'auth[.]uid[[:space:]]*[(][[:space:]]*[)]'
      )
  loop
    select string_agg(quote_ident(role_name), ', ' order by role_name)
      into roles_sql
    from unnest(policy_record.roles) as role_name;

    using_sql := case
      when policy_record.qual is null then ''
      else ' using (' || regexp_replace(
        policy_record.qual,
        'auth[.]uid[[:space:]]*[(][[:space:]]*[)]',
        '(select auth.uid())',
        'gi'
      ) || ')'
    end;

    check_sql := case
      when policy_record.with_check is null then ''
      else ' with check (' || regexp_replace(
        policy_record.with_check,
        'auth[.]uid[[:space:]]*[(][[:space:]]*[)]',
        '(select auth.uid())',
        'gi'
      ) || ')'
    end;

    execute format(
      'drop policy %I on %I.%I',
      policy_record.policyname,
      policy_record.schemaname,
      policy_record.tablename
    );

    create_sql := format(
      'create policy %I on %I.%I as %s for %s to %s%s%s',
      policy_record.policyname,
      policy_record.schemaname,
      policy_record.tablename,
      lower(policy_record.permissive),
      policy_record.cmd,
      roles_sql,
      using_sql,
      check_sql
    );
    execute create_sql;
  end loop;
end
$$;

-- ===== supabase/migrations/202612050028_ruleset_response_rpc.sql =====

-- Allow the assigned recipient to accept a top-only physical ruleset.
-- Once accepted, the SELECT policy intentionally hides the row from that recipient.
-- A SECURITY DEFINER RPC performs the state transition without exposing the row.

create or replace function public.respond_relationship_ruleset(
  target_ruleset_id uuid,
  target_response text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  ruleset_row public.relationship_rulesets%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if target_response not in ('accepted','declined','changes_requested') then
    raise exception 'Invalid ruleset response';
  end if;

  select * into ruleset_row
  from public.relationship_rulesets rs
  where rs.id = target_ruleset_id
    and rs.assigned_to = auth.uid()
    and rs.status = 'proposed'
  for update;

  if not found then
    raise exception 'Proposed ruleset not found';
  end if;

  update public.relationship_rulesets
  set status = target_response
  where id = target_ruleset_id;

  return target_response;
end;
$$;

revoke all on function public.respond_relationship_ruleset(uuid,text) from public, anon;
grant execute on function public.respond_relationship_ruleset(uuid,text) to authenticated;

comment on function public.respond_relationship_ruleset(uuid,text) is
  'Lets only the assigned recipient respond to a proposed ruleset. Supports hidden-after-acceptance rulesets without exposing their accepted row.';

-- ===== supabase/migrations/202612050029_validate_ruleset_acceptance_context.sql =====

-- Revalidate relationship and age assurance at the moment a ruleset is accepted.
-- Declining or requesting changes remains possible so a participant can close a
-- pending proposal even if the relationship is no longer active.

create or replace function public.respond_relationship_ruleset(
  target_ruleset_id uuid,
  target_response text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  ruleset_row public.relationship_rulesets%rowtype;
  relationship_row public.relationships%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if target_response is null
     or target_response not in ('accepted','declined','changes_requested') then
    raise exception 'Invalid ruleset response';
  end if;

  select * into ruleset_row
  from public.relationship_rulesets rs
  where rs.id = target_ruleset_id
    and rs.assigned_to = auth.uid()
    and rs.status = 'proposed'
  for update;

  if not found then
    raise exception 'Proposed ruleset not found';
  end if;

  if target_response = 'accepted' then
    select * into relationship_row
    from public.relationships r
    where r.id = ruleset_row.relationship_id
    for update;

    if not found
       or relationship_row.status <> 'active'
       or auth.uid() not in (relationship_row.initiator_id, relationship_row.invitee_id)
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id) then
      raise exception 'An active relationship with current age assurance for both participants is required';
    end if;
  end if;

  update public.relationship_rulesets
  set status = target_response
  where id = target_ruleset_id;

  return target_response;
end;
$$;

revoke all on function public.respond_relationship_ruleset(uuid,text) from public, anon;
grant execute on function public.respond_relationship_ruleset(uuid,text) to authenticated;

-- ===== supabase/migrations/202612050030_require_visible_sender_for_connect_invites.sql =====

-- A direct Connect request is a deliberate contact request, not anonymous outreach.
-- Both parties must have an independently age-verified, consented, visible profile.
drop policy if exists "verified adults may send direct invitations" on public.relationships;

create policy "visible verified adults may send direct invitations"
on public.relationships for insert to authenticated
with check (
  initiator_id = (select auth.uid())
  and status = 'pending'
  and public.can_create_own_profile()
  and exists (
    select 1
    from public.profiles own_profile
    where own_profile.id = (select auth.uid())
      and own_profile.is_visible = true
  )
  and public.can_view_profile(invitee_id)
);

-- ===== supabase/migrations/202612050031_guard_direct_ruleset_acceptance.sql =====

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

-- ===== supabase/migrations/20261206082313_relationship_ruleset_requests.sql =====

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

-- ===== supabase/migrations/20261206083230_allow_repeat_ruleset_requests_after_response.sql =====

drop index if exists public.relationship_ruleset_requests_one_open_per_mode;
create unique index relationship_ruleset_requests_one_pending_per_mode
on public.relationship_ruleset_requests(relationship_id, requested_by, requested_from, mode)
where status = 'pending';

-- ===== supabase/migrations/20261206083336_harden_ruleset_request_acceptance.sql =====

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

-- ===== supabase/migrations/20261206084028_optimize_ruleset_request_rls.sql =====

-- Keep auth.uid() evaluation statement-scoped for the ruleset request policies.
-- This mirrors the existing RLS performance optimization for policies added later.
drop policy if exists "participants read their ruleset requests" on public.relationship_ruleset_requests;
create policy "participants read their ruleset requests"
on public.relationship_ruleset_requests for select to authenticated
using (requested_by = (select auth.uid()) or requested_from = (select auth.uid()));

drop policy if exists "submissives request rulesets" on public.relationship_ruleset_requests;
create policy "submissives request rulesets"
on public.relationship_ruleset_requests for insert to authenticated
with check (
  requested_by = (select auth.uid())
  and public.is_relationship_participant(relationship_id)
);

drop policy if exists "participants update their ruleset request state" on public.relationship_ruleset_requests;
create policy "participants update their ruleset request state"
on public.relationship_ruleset_requests for update to authenticated
using (requested_by = (select auth.uid()) or requested_from = (select auth.uid()))
with check (requested_by = (select auth.uid()) or requested_from = (select auth.uid()));

-- ===== supabase/migrations/20261206100000_relationship_role_assignments.sql =====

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

  if new.initiator_relation_role is distinct from old.initiator_relation_role
     or new.invitee_relation_role is distinct from old.invitee_relation_role then
    if old.status <> 'pending'
       or new.status <> 'active'
       or auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee may set the final role pairing while accepting';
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

-- ===== supabase/migrations/20261206110000_enforce_relationship_specific_roles.sql =====

-- Enforce the roles agreed for this specific relationship.
-- Profile roles are discovery preferences and must never override relationship consent.

create or replace function public.guard_relationship_ruleset()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  creator_role text;
  recipient_role text;
begin
  if tg_op = 'INSERT' then
    if new.created_by <> auth.uid() or new.status <> 'draft'
       or new.proposed_at is not null or new.accepted_at is not null or new.responded_at is not null then
      raise exception 'A ruleset draft must be created by its author';
    end if;
    select * into rel from public.relationships r
    where r.id=new.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.assigned_to in (r.initiator_id,r.invitee_id)
      and new.assigned_to<>auth.uid();
    if not found then raise exception 'Rulesets require an active relationship and the other participant'; end if;
    if rel.initiator_id=new.created_by then
      creator_role:=rel.initiator_relation_role; recipient_role:=rel.invitee_relation_role;
    else
      creator_role:=rel.invitee_relation_role; recipient_role:=rel.initiator_relation_role;
    end if;
    if creator_role is distinct from 'dominant' or recipient_role is null or recipient_role not in ('sub','slave') then
      raise exception 'A ruleset can only be proposed by the relationship Dominant to its Sub or Slave';
    end if;
    return new;
  end if;
  if new.id<>old.id or new.relationship_id<>old.relationship_id or new.version<>old.version
     or new.created_by<>old.created_by or new.assigned_to<>old.assigned_to or new.created_at<>old.created_at then
    raise exception 'Ruleset identity is immutable';
  end if;
  if (new.title is distinct from old.title or new.answers is distinct from old.answers or new.document is distinct from old.document)
     and (auth.uid()<>old.created_by or old.status not in ('draft','changes_requested')) then
    raise exception 'Only the author may edit a draft or requested changes';
  end if;
  if new.status=old.status then
    if new.proposed_at is distinct from old.proposed_at or new.accepted_at is distinct from old.accepted_at
       or new.responded_at is distinct from old.responded_at then
      raise exception 'Ruleset timestamps are system-managed';
    end if;
    new.updated_at:=now(); return new;
  end if;
  if old.status='draft' and new.status in ('proposed','withdrawn') then
    if auth.uid()<>old.created_by then raise exception 'Only the author may submit or withdraw a ruleset'; end if;
    if new.status='proposed' then new.proposed_at:=now(); end if;
  elsif old.status='proposed' and new.status in ('accepted','declined','changes_requested') then
    if auth.uid()<>old.assigned_to then raise exception 'Only the recipient may respond to a proposed ruleset'; end if;
    if new.status='accepted' then
      select * into rel from public.relationships r where r.id=old.relationship_id for update;
      if not found or rel.status<>'active'
         or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then
        raise exception 'Rulesets can only be accepted in an active, age-verified relationship';
      end if;
      new.accepted_at:=now();
    else new.responded_at:=now(); end if;
  elsif old.status='proposed' and new.status='withdrawn' then
    if auth.uid()<>old.created_by then raise exception 'Only the author may withdraw a proposed ruleset'; end if;
    new.proposed_at:=null;
  elsif old.status='changes_requested' and new.status in ('proposed','withdrawn') then
    if auth.uid()<>old.created_by then raise exception 'Only the author may revise or withdraw a ruleset'; end if;
    if new.status='proposed' then new.proposed_at:=now(); new.responded_at:=null; end if;
  else raise exception 'Invalid ruleset state transition';
  end if;
  new.updated_at:=now(); return new;
end;
$$;

create or replace function public.guard_relationship_ruleset_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  requester_role text;
  recipient_role text;
begin
  if tg_op='INSERT' then
    if new.requested_by<>auth.uid() or new.status<>'pending' or new.responded_at is not null then
      raise exception 'Ruleset requests must be created by the requesting participant';
    end if;
    select * into rel from public.relationships r where r.id=new.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id) and new.requested_from in (r.initiator_id,r.invitee_id)
      and new.requested_from<>auth.uid();
    if not found then raise exception 'An active relationship is required'; end if;
    if rel.initiator_id=new.requested_by then
      requester_role:=rel.initiator_relation_role; recipient_role:=rel.invitee_relation_role;
    else requester_role:=rel.invitee_relation_role; recipient_role:=rel.initiator_relation_role; end if;
    if requester_role is null or requester_role not in ('sub','slave') or recipient_role is distinct from 'dominant' then
      raise exception 'Only the relationship Sub or Slave can request a ruleset from its Dominant';
    end if;
    return new;
  end if;
  if new.id<>old.id or new.relationship_id<>old.relationship_id or new.requested_by<>old.requested_by
     or new.requested_from<>old.requested_from or new.mode<>old.mode or new.created_at<>old.created_at then
    raise exception 'Ruleset request identity is immutable';
  end if;
  if new.status=old.status then
    if new.responded_at is distinct from old.responded_at then raise exception 'Ruleset request timestamps are system-managed'; end if;
    return new;
  end if;
  if old.status='pending' and new.status in ('accepted','declined') then
    if auth.uid()<>old.requested_from then raise exception 'Only the relationship Dominant can respond to a ruleset request'; end if;
    if new.status='accepted' then
      select * into rel from public.relationships r where r.id=old.relationship_id for update;
      if not found or rel.status<>'active' or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then
        raise exception 'An active relationship with current age assurance for both participants is required';
      end if;
      if rel.initiator_id=old.requested_by then
        requester_role:=rel.initiator_relation_role; recipient_role:=rel.invitee_relation_role;
      else requester_role:=rel.invitee_relation_role; recipient_role:=rel.initiator_relation_role; end if;
      if requester_role is null or requester_role not in ('sub','slave') or recipient_role is distinct from 'dominant' then
        raise exception 'The agreed relationship roles no longer permit this request';
      end if;
    end if;
    new.responded_at:=now();
  elsif old.status='pending' and new.status='cancelled' then
    if auth.uid()<>old.requested_by then raise exception 'Only the requester can cancel a ruleset request'; end if;
    new.responded_at:=now();
  else raise exception 'Invalid ruleset request state transition';
  end if;
  return new;
end;
$$;

revoke all on function public.guard_relationship_ruleset() from public, anon, authenticated;
revoke all on function public.guard_relationship_ruleset_request() from public, anon, authenticated;


-- Top-only physical Roulette must use the roles accepted for this relationship,
-- not the participants' global profile preferences.
create or replace function public.create_top_only_roulette_session(
  target_relationship_id uuid,
  target_category text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  my_relation_role text;
  new_session_id uuid;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise') then
    raise exception 'Invalid Roulette category';
  end if;
  select * into rel from public.relationships r where r.id=target_relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  my_relation_role:=case when rel.initiator_id=auth.uid() then rel.initiator_relation_role else rel.invitee_relation_role end;
  if my_relation_role is distinct from 'dominant' then
    raise exception 'Only the relationship Dominant may start a top-only physical round';
  end if;
  if not exists (
    select 1 from public.relationship_rulesets rs
    where rs.relationship_id=target_relationship_id and rs.mode='in_person' and rs.status='accepted'
      and rs.hide_after_acceptance=true and rs.concrete_rules <> '{}'::jsonb and rs.created_by=auth.uid()
      and rs.version=(select max(latest.version) from public.relationship_rulesets latest
        where latest.relationship_id=rs.relationship_id and latest.mode='in_person')
  ) then raise exception 'An accepted physical ruleset with top-only display must be in place'; end if;
  select * into chosen from public.roulette_activity_pool p
  where p.category=target_category and p.active=true and p.mode in ('in_person','hybrid')
  order by random() limit 1;
  if not found then raise exception 'No physical Roulette activities in this category'; end if;
  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,duration_minutes,intensity,mode,
    completion_criteria,revealed_at,resolved_at,interaction_mode,display_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,chosen.title,chosen.description,
    chosen.duration_minutes,chosen.intensity,chosen.mode,chosen.completion_criteria,now(),null,'in_person','top_only'
  ) returning id into new_session_id;
  return new_session_id;
end;
$$;
revoke all on function public.create_top_only_roulette_session(uuid,text) from public,anon;
grant execute on function public.create_top_only_roulette_session(uuid,text) to authenticated;

create or replace function public.confirm_top_only_roulette_session(
  target_session_id uuid,
  target_decision text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  rel public.relationships%rowtype;
  my_relation_role text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid decision'; end if;
  select * into session_row from public.roulette_sessions s where s.id=target_session_id for update;
  if not found or session_row.created_by<>auth.uid() or session_row.display_mode<>'top_only'
     or session_row.interaction_mode<>'in_person' or session_row.status<>'revealed' then
    raise exception 'Private physical Roulette result not found';
  end if;
  select * into rel from public.relationships r where r.id=session_row.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;
  my_relation_role:=case when rel.initiator_id=auth.uid() then rel.initiator_relation_role else rel.invitee_relation_role end;
  if my_relation_role is distinct from 'dominant' then
    raise exception 'Only the relationship Dominant may confirm a top-only physical result';
  end if;
  if not exists (
    select 1 from public.relationship_rulesets rs
    where rs.relationship_id=session_row.relationship_id and rs.mode='in_person' and rs.status='accepted'
      and rs.hide_after_acceptance=true and rs.concrete_rules <> '{}'::jsonb and rs.created_by=auth.uid()
      and rs.version=(select max(latest.version) from public.relationship_rulesets latest
        where latest.relationship_id=rs.relationship_id and latest.mode='in_person')
  ) then raise exception 'The accepted physical ruleset no longer permits top-only display'; end if;
  update public.roulette_sessions set status=target_decision,
    resolved_at=case when target_decision='declined' then now() else null end,
    top_only_confirmed_by=case when target_decision='accepted' then auth.uid() else null end,
    top_only_confirmed_at=case when target_decision='accepted' then now() else null end
  where id=target_session_id;
  return target_decision;
end;
$$;
revoke all on function public.confirm_top_only_roulette_session(uuid,text) from public,anon;
grant execute on function public.confirm_top_only_roulette_session(uuid,text) to authenticated;


-- Task creation and completion follow the accepted role pairing in this relationship.
create or replace function public.guard_relationship_task_state()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  creator_role text;
  assignee_role text;
begin
  if tg_op='INSERT' then
    if new.created_by<>auth.uid() or new.status<>'proposed'
       or new.accepted_at is not null or new.completed_at is not null
       or new.cancelled_at is not null or new.response_note is not null then
      raise exception 'Tasks must be created by the sender in proposed state';
    end if;
    select * into rel from public.relationships r
    where r.id=new.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.assigned_to in (r.initiator_id,r.invitee_id)
      and new.assigned_to<>auth.uid();
    if not found then raise exception 'Tasks require an active relationship and the other participant as assignee'; end if;
    if rel.initiator_id=new.created_by then
      creator_role:=rel.initiator_relation_role; assignee_role:=rel.invitee_relation_role;
    else creator_role:=rel.invitee_relation_role; assignee_role:=rel.initiator_relation_role; end if;
    if creator_role is distinct from 'dominant' or assignee_role is null or assignee_role not in ('sub','slave') then
      raise exception 'Only the relationship Dominant can assign a task to its Sub or Slave';
    end if;
    return new;
  end if;
  if new.id<>old.id or new.relationship_id<>old.relationship_id or new.created_by<>old.created_by
     or new.assigned_to<>old.assigned_to or new.title<>old.title
     or new.description is distinct from old.description or new.due_at is distinct from old.due_at
     or new.mode<>old.mode or new.intensity<>old.intensity or new.created_at<>old.created_at then
    raise exception 'Task content is immutable after creation';
  end if;
  if new.response_note is distinct from old.response_note and auth.uid()<>old.assigned_to then
    raise exception 'Only the assignee may add a response note';
  end if;
  if new.status in ('accepted','completed') then
    select * into rel from public.relationships r where r.id=old.relationship_id;
    if not found or rel.status<>'active' then
      raise exception 'Tasks can only be accepted or completed in an active relationship';
    end if;
    if rel.initiator_id=old.created_by then
      creator_role:=rel.initiator_relation_role; assignee_role:=rel.invitee_relation_role;
    else creator_role:=rel.invitee_relation_role; assignee_role:=rel.initiator_relation_role; end if;
    if creator_role is distinct from 'dominant' or assignee_role is null or assignee_role not in ('sub','slave') then
      raise exception 'The accepted relationship roles no longer permit this task';
    end if;
  end if;
  if new.status=old.status then
    if new.accepted_at is distinct from old.accepted_at or new.completed_at is distinct from old.completed_at
       or new.cancelled_at is distinct from old.cancelled_at then
      raise exception 'Task timestamps are system-managed';
    end if;
    return new;
  end if;
  if old.status='proposed' and new.status in ('accepted','declined') then
    if auth.uid()<>old.assigned_to then raise exception 'Only the assignee can accept or decline a task'; end if;
    if new.status='accepted' then new.accepted_at:=now(); end if;
  elsif old.status='proposed' and new.status='cancelled' then
    if auth.uid()<>old.created_by then raise exception 'Only the sender can cancel a proposed task'; end if;
    new.cancelled_at:=now();
  elsif old.status='accepted' and new.status='completed' then
    if auth.uid()<>old.assigned_to then raise exception 'Only the assignee can mark a task completed'; end if;
    new.completed_at:=now();
  elsif old.status='accepted' and new.status='cancelled' then
    if auth.uid() not in (old.created_by,old.assigned_to) then raise exception 'Only a task participant can cancel an accepted task'; end if;
    new.cancelled_at:=now();
  else raise exception 'Invalid task state transition';
  end if;
  return new;
end;
$$;

-- ===== supabase/migrations/20261206120000_expand_ruleset_questionnaire.sql =====

-- Expand DYNAMIC rulesets with separate structured physical and Remote questionnaires.
-- Existing answers/document/concrete_rules remain compatible; the new fields hold
-- the complete questionnaire response and machine-readable proposed rules.

alter table public.relationship_rulesets
  add column if not exists questionnaire_answers jsonb not null default '{}'::jsonb,
  add column if not exists structured_rules jsonb not null default '[]'::jsonb;

alter table public.relationship_rulesets
  add constraint relationship_rulesets_questionnaire_answers_shape check (
    jsonb_typeof(questionnaire_answers) = 'object'
    and jsonb_array_length(jsonb_path_query_array(questionnaire_answers, '$.*')) <= 80
  ),
  add constraint relationship_rulesets_structured_rules_shape check (
    jsonb_typeof(structured_rules) = 'array'
    and jsonb_array_length(structured_rules) <= 80
  );

create or replace function public.guard_relationship_ruleset_questionnaire()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  item jsonb;
  answer_value jsonb;
  item_count integer;
  unique_item_count integer;
begin
  if jsonb_typeof(new.questionnaire_answers) <> 'object'
     or jsonb_array_length(jsonb_path_query_array(new.questionnaire_answers, '$.*')) > 80
     or jsonb_typeof(new.structured_rules) <> 'array'
     or jsonb_array_length(new.structured_rules) > 80 then
    raise exception 'Invalid structured ruleset questionnaire';
  end if;

  for answer_value in
    select value from jsonb_each(new.questionnaire_answers)
  loop
    if jsonb_typeof(answer_value) <> 'string'
       or char_length(btrim(answer_value #>> '{}')) > 1000 then
      raise exception 'Questionnaire answers must be strings of at most 1000 characters';
    end if;
  end loop;

  for item in
    select value from jsonb_array_elements(new.structured_rules)
  loop
    if jsonb_typeof(item) <> 'object'
       or not (item ?& array['id','category','label','value','scope'])
       or (item - array['id','category','label','value','scope']::text[]) <> '{}'::jsonb
       or jsonb_typeof(item->'id') <> 'string'
       or jsonb_typeof(item->'category') <> 'string'
       or jsonb_typeof(item->'label') <> 'string'
       or jsonb_typeof(item->'value') <> 'string'
       or jsonb_typeof(item->'scope') <> 'string'
       or char_length(btrim(item->>'id')) not between 1 and 80
       or char_length(btrim(item->>'category')) not between 1 and 80
       or char_length(btrim(item->>'label')) not between 1 and 200
       or char_length(btrim(item->>'value')) not between 1 and 1000
       or item->>'scope' <> new.mode then
      raise exception 'Invalid structured rule or mismatched ruleset context';
    end if;
  end loop;

  select count(*), count(distinct value->>'id')
    into item_count, unique_item_count
  from jsonb_array_elements(new.structured_rules);

  if item_count <> unique_item_count then
    raise exception 'Structured rule identifiers must be unique';
  end if;

  if tg_op = 'INSERT' then
    -- The row is inserted as a draft with its complete questionnaire payload.
    -- The existing ruleset guard requires draft status and author identity;
    -- the following state transition to proposed requires at least one rule.
    return new;
  end if;

  if new.questionnaire_answers is distinct from old.questionnaire_answers
     or new.structured_rules is distinct from old.structured_rules then
    if auth.uid() <> old.created_by or old.status not in ('draft','changes_requested') then
      raise exception 'Only the author may edit questionnaire answers before resubmission';
    end if;
  end if;

  if new.status = 'proposed'
     and old.status in ('draft','changes_requested')
     and jsonb_array_length(new.structured_rules) = 0 then
    raise exception 'A ruleset proposal must contain at least one concrete selected rule';
  end if;

  return new;
end;
$$;

create trigger relationship_rulesets_questionnaire_guard
before insert or update on public.relationship_rulesets
for each row execute function public.guard_relationship_ruleset_questionnaire();

grant update (questionnaire_answers, structured_rules)
  on public.relationship_rulesets to authenticated;

revoke execute on function public.guard_relationship_ruleset_questionnaire()
  from public, anon, authenticated;

comment on column public.relationship_rulesets.questionnaire_answers is
  'Answers from the separate Remote or physical question bank, keyed by stable question id.';
comment on column public.relationship_rulesets.structured_rules is
  'Machine-readable concrete proposed rules derived from questionnaire answers; all entries are scoped to the ruleset mode.';

-- ===== supabase/migrations/20261206130000_roulette_activity_expansion.sql =====

-- Expand the curated Roulette pool from five to seven reviewed activities per category.
-- Every activity keeps the submissive participant as the central actor/recipient.
-- Activities are low intensity, bounded, and have a measurable completion criterion.

insert into public.roulette_activity_pool
  (category,title,description,duration_minutes,intensity,mode,completion_criteria)
values
  ('discipline','Fem minutters overblik',
   'Sub gennemgår ét aftalt område i fem minutter og skriver de tre vigtigste næste handlinger ned. Området vælges af Sub inden start.',
   10,'low','remote',
   'Tre konkrete næste handlinger er skrevet ned. Sub kan afslutte tidligere eller springe over uden negative konsekvenser.'),
  ('discipline','Den lille afslutning',
   'Sub vælger én påbegyndt, ufarlig hverdagsopgave og arbejder på den i højst 15 minutter. Opgaven må ikke kræve køb eller kontakt til andre.',
   15,'low','hybrid',
   'Sub har arbejdet på den valgte opgave i op til 15 minutter og meldt status; opgaven behøver ikke være færdig.'),
  ('reward','Vælg din pause',
   'Sub vælger frit én pause blandt tre på forhånd godkendte, gratis muligheder og holder pausen i eget tempo.',
   15,'low','hybrid',
   'Sub har valgt og holdt en pause i op til 15 minutter eller afsluttet tidligere efter eget ønske.'),
  ('reward','Et øjeblik til dig',
   'Sub vælger én lille, behagelig aktivitet, som kun er for Sub, og gennemfører den uden krav om at dokumentere oplevelsen.',
   15,'low','hybrid',
   'Sub har gennemført eller frivilligt afsluttet den valgte aktivitet. Ingen dokumentation eller deling kræves.'),
  ('challenge','Skift perspektiv',
   'Sub vælger én mindre hverdagssituation og skriver to alternative måder at anskue den på. Indholdet kan holdes privat.',
   10,'low','remote',
   'To alternative perspektiver er skrevet ned. Sub bestemmer selv, om noget deles.'),
  ('challenge','Den rolige udfordring',
   'Sub vælger én ufarlig opgave, der normalt bliver udskudt, og tager det første lille skridt i højst ti minutter.',
   10,'low','hybrid',
   'Sub har taget ét konkret første skridt eller valgt at stoppe. Begge udfald afslutter aktiviteten gyldigt.'),
  ('service','Gør klar til i morgen',
   'Sub vælger én lille forberedelse til næste dag, fx at lægge egne ting frem eller skrive en kort huskeliste.',
   10,'low','hybrid',
   'Én forberedelse er gennemført, eller huskelisten er skrevet. Opgaven må ikke skabe udgifter.'),
  ('service','Den aftalte detalje',
   'Sub udfører én lille, på forhånd afgrænset praktisk detalje, som begge har godkendt, og giver en kort status bagefter.',
   10,'low','in_person',
   'Den aftalte detalje er udført inden for ti minutter, eller Sub har meldt tilbage, hvorfor den blev stoppet.'),
  ('mental','Dagens temperatur',
   'Sub vurderer egen energi og trivsel på en skala fra 1 til 5 og vælger ét behov, der kan gøre resten af dagen lettere.',
   5,'low','remote',
   'En score og ét muligt behov er noteret. Sub behøver ikke forklare eller dele svaret.'),
  ('mental','Det gode øjeblik',
   'Sub tænker på én positiv oplevelse fra dagen og noterer, hvad der gjorde den god. Deling er frivillig.',
   5,'low','remote',
   'Én oplevelse og én konkret detalje er noteret privat eller delt efter Sub’s eget valg.'),
  ('competition','Hurtig ordleg',
   'Sub finder fem ord inden for et fælles, ufarligt emne på to minutter. Sub kan vælge emnet eller springe aktiviteten over.',
   5,'low','remote',
   'Fem ord er fundet, eller Sub har afsluttet forsøget efter to minutter. Resultatet bedømmes ikke.'),
  ('competition','Mønsterjagten',
   'Sub finder tre fælles træk ved fem hverdagsgenstande eller billeder, som er tilgængelige uden særligt udstyr.',
   10,'low','hybrid',
   'Tre fælles træk er identificeret. Der er ingen tidsstraf eller konsekvens ved at springe over.'),
  ('surprise','Et venligt valg',
   'Sub vælger én lille, gratis og positiv ting at gøre for sig selv i dag. Valget skal kunne gennemføres uden at ændre andre personers planer.',
   10,'low','hybrid',
   'Sub har valgt og gennemført handlingen eller besluttet, at i dag ikke er dagen. Begge valg er gyldige.'),
  ('surprise','Tre muligheder',
   'Sub finder på tre korte forslag til en fælles aktivitet, som begge frit kan acceptere, ændre eller afslå.',
   10,'low','remote',
   'Tre forslag med en kort beskrivelse er skrevet ned. Ingen aktivitet er automatisk accepteret.');

comment on table public.roulette_activity_pool is
  'Curated low-intensity Roulette activities. Additions require a migration, a concrete completion criterion, and Sub as the central actor or recipient.';

-- ===== supabase/migrations/20261206140000_bind_roulette_to_ruleset.sql =====

-- Bind every Roulette round to the latest mutually accepted ruleset.
-- A Roulette spin is unavailable until both participants have accepted a concrete
-- ruleset for the same interaction context. Revalidate it at reveal time.

alter table public.roulette_sessions
  add column if not exists ruleset_id uuid
  references public.relationship_rulesets(id) on delete restrict;

create index if not exists roulette_sessions_ruleset_idx
  on public.roulette_sessions(ruleset_id)
  where ruleset_id is not null;

create or replace function public.bind_roulette_ruleset()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  selected_ruleset public.relationship_rulesets%rowtype;
begin
  if tg_op = 'INSERT' then
    if new.ruleset_id is null then
      select rs.* into selected_ruleset
      from public.relationship_rulesets rs
      where rs.relationship_id = new.relationship_id
        and rs.mode = new.interaction_mode
        and rs.status = 'accepted'
        and jsonb_typeof(rs.structured_rules) = 'array'
        and jsonb_array_length(rs.structured_rules) > 0
        and rs.version = (
          select max(latest.version)
          from public.relationship_rulesets latest
          where latest.relationship_id = rs.relationship_id
            and latest.mode = rs.mode
            and latest.status = 'accepted'
        )
      order by rs.version desc
      limit 1;
      if not found then
        raise exception 'An accepted concrete ruleset for this Roulette context is required';
      end if;
      new.ruleset_id := selected_ruleset.id;
    else
      select rs.* into selected_ruleset
      from public.relationship_rulesets rs
      where rs.id = new.ruleset_id
        and rs.relationship_id = new.relationship_id
        and rs.mode = new.interaction_mode
        and rs.status = 'accepted'
        and jsonb_typeof(rs.structured_rules) = 'array'
        and jsonb_array_length(rs.structured_rules) > 0
        and rs.version = (
          select max(latest.version)
          from public.relationship_rulesets latest
          where latest.relationship_id = rs.relationship_id
            and latest.mode = rs.mode
            and latest.status = 'accepted'
        );
      if not found then
        raise exception 'The selected ruleset must be the latest accepted concrete ruleset for this context';
      end if;
    end if;
    return new;
  end if;

  if new.ruleset_id is distinct from old.ruleset_id
     or new.relationship_id is distinct from old.relationship_id
     or new.interaction_mode is distinct from old.interaction_mode then
    raise exception 'A Roulette round cannot change its relationship, context or ruleset';
  end if;

  if new.status = 'revealed' and old.status = 'waiting' then
    perform 1
    from public.relationship_rulesets rs
    where rs.id = new.ruleset_id
      and rs.relationship_id = new.relationship_id
      and rs.mode = new.interaction_mode
      and rs.status = 'accepted'
      and jsonb_typeof(rs.structured_rules) = 'array'
      and jsonb_array_length(rs.structured_rules) > 0
      and rs.version = (
        select max(latest.version)
        from public.relationship_rulesets latest
        where latest.relationship_id = rs.relationship_id
          and latest.mode = rs.mode
            and latest.status = 'accepted'
      );
    if not found then
      raise exception 'The accepted ruleset changed; create a new Roulette round after both participants accept the current version';
    end if;
  end if;

  return new;
end;
$$;

create trigger roulette_sessions_ruleset_guard
before insert or update on public.roulette_sessions
for each row execute function public.bind_roulette_ruleset();

revoke execute on function public.bind_roulette_ruleset() from public, anon, authenticated;

comment on column public.roulette_sessions.ruleset_id is
  'The latest mutually accepted, context-matching DYNAMIC ruleset that governed this Roulette round. Immutable after creation.';

-- ===== supabase/migrations/20261206160000_roulette_optional_rulesets_and_role_permissions.sql =====

-- Roulette is an independent spontaneous activity feature; DYNAMIC rulesets are optional.
-- Only the Dominant/top or undefined relation role may create Roulette rounds.
-- Submissive participants can still mark ready, accept/decline and stop activities.

drop trigger if exists roulette_sessions_ruleset_guard on public.roulette_sessions;
drop function if exists public.bind_roulette_ruleset();
alter table public.roulette_sessions drop column if exists ruleset_id;

create or replace function public.create_roulette_session(
  target_relationship_id uuid,
  target_category text,
  target_mode text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_session_id uuid;
  rel public.relationships%rowtype;
  caller_relation_role text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise')
     or target_mode not in ('remote','in_person') then
    raise exception 'Invalid Roulette category or context';
  end if;
  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  if caller_relation_role not in ('dominant','undefined') then
    raise exception 'Only the Dominant or an undefined role may start Roulette';
  end if;
  insert into public.roulette_sessions(relationship_id,created_by,category,interaction_mode,display_mode)
  values(target_relationship_id,auth.uid(),target_category,target_mode,'shared')
  returning id into new_session_id;
  return new_session_id;
end;
$$;
revoke all on function public.create_roulette_session(uuid,text,text) from public,anon;
grant execute on function public.create_roulette_session(uuid,text,text) to authenticated;

create or replace function public.create_top_only_roulette_session(
  target_relationship_id uuid,
  target_category text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  new_session_id uuid;
  chosen public.roulette_activity_pool%rowtype;
  caller_relation_role text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise') then
    raise exception 'Invalid Roulette category';
  end if;
  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  if caller_relation_role <> 'dominant' then
    raise exception 'Only the Dominant may start private top-only Roulette';
  end if;

  select * into chosen from public.roulette_activity_pool p
  where p.category = target_category and p.active = true
    and p.mode in ('in_person','hybrid')
  order by random() limit 1;
  if not found then raise exception 'No physical Roulette activities in this category'; end if;
  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,
    duration_minutes,intensity,mode,completion_criteria,revealed_at,resolved_at,
    interaction_mode,display_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,chosen.title,
    chosen.description,chosen.duration_minutes,chosen.intensity,chosen.mode,
    chosen.completion_criteria,now(),null,'in_person','top_only'
  ) returning id into new_session_id;
  return new_session_id;
end;
$$;
revoke all on function public.create_top_only_roulette_session(uuid,text) from public,anon;
grant execute on function public.create_top_only_roulette_session(uuid,text) to authenticated;

create or replace function public.confirm_top_only_roulette_session(
  target_session_id uuid,
  target_decision text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  rel public.relationships%rowtype;
  caller_relation_role text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then
    raise exception 'Invalid decision';
  end if;
  select * into session_row from public.roulette_sessions s
  where s.id = target_session_id for update;
  if not found or session_row.created_by <> auth.uid()
     or session_row.display_mode <> 'top_only'
     or session_row.interaction_mode <> 'in_person'
     or session_row.status <> 'revealed'
     then
    raise exception 'Private physical Roulette result not found';
  end if;
  select * into rel from public.relationships r
  where r.id=session_row.relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;
  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  if caller_relation_role <> 'dominant' then
    raise exception 'Only the Dominant may confirm private top-only Roulette';
  end if;

  update public.roulette_sessions
  set status=target_decision,
      resolved_at=case when target_decision='declined' then now() else null end,
      top_only_confirmed_by=case when target_decision='accepted' then auth.uid() else null end,
      top_only_confirmed_at=case when target_decision='accepted' then now() else null end
  where id=target_session_id;
  return target_decision;
end;
$$;
revoke all on function public.confirm_top_only_roulette_session(uuid,text) from public,anon;
grant execute on function public.confirm_top_only_roulette_session(uuid,text) to authenticated;

comment on table public.roulette_sessions is
  'Spontaneous Roulette rounds within a relationship. DYNAMIC rulesets are optional and do not gate Roulette.';

-- ===== supabase/migrations/20261206180000_18_plus_self_declaration.sql =====

-- DOMINUS: replace third-party age verification gate with an 18+ self-declaration.
-- The user supplies date of birth and explicitly confirms adulthood. This is
-- self-declaration, not identity verification; date of birth remains private.

alter table public.age_assurance
  add column if not exists date_of_birth date;

create or replace function public.record_self_declared_age(
  target_user_id uuid,
  birth_date date
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  existing_provider text;
  existing_birth_date date;
begin
  if target_user_id is null or birth_date is null then
    raise exception 'Date of birth is required';
  end if;
  if birth_date > current_date - interval '18 years' then
    raise exception 'You must be at least 18 years old';
  end if;
  if birth_date > current_date then
    raise exception 'Date of birth cannot be in the future';
  end if;

  select aa.provider, aa.date_of_birth
    into existing_provider, existing_birth_date
  from public.age_assurance aa
  where aa.user_id = target_user_id
  for update;

  if found then
    if existing_provider <> 'self_declaration' then
      return public.is_age_verified(target_user_id);
    end if;
    if existing_birth_date is not null and existing_birth_date <> birth_date then
      raise exception 'Date of birth is already recorded; contact support to correct it';
    end if;

    update public.age_assurance
       set date_of_birth = birth_date,
           status = 'verified',
           verified_at = coalesce(verified_at, now()),
           expires_at = null
     where user_id = target_user_id;
  else
    insert into public.age_assurance(user_id, provider, status, verified_at, expires_at, date_of_birth)
    values (target_user_id, 'self_declaration', 'verified', now(), null, birth_date);
  end if;

  return true;
end;
$$;

revoke all on function public.record_self_declared_age(uuid,date) from public, anon, authenticated;

create or replace function public.declare_adult(p_date_of_birth date)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  return public.record_self_declared_age(auth.uid(), p_date_of_birth);
end;
$$;

revoke all on function public.declare_adult(date) from public, anon;
grant execute on function public.declare_adult(date) to authenticated;

create or replace function public.handle_new_user_age_declaration()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  birth_date date;
begin
  if coalesce(new.raw_user_meta_data ->> 'age_declaration', 'false') <> 'true' then
    return new;
  end if;

  begin
    birth_date := (new.raw_user_meta_data ->> 'date_of_birth')::date;
    perform public.record_self_declared_age(new.id, birth_date);
  exception when others then
    -- Do not abort account creation because of invalid or absent age metadata.
    -- The user can complete the declaration after signing in.
    null;
  end;
  return new;
end;
$$;

revoke all on function public.handle_new_user_age_declaration() from public, anon, authenticated;

drop trigger if exists on_auth_user_created_age_declaration on auth.users;
create trigger on_auth_user_created_age_declaration
  after insert on auth.users
  for each row execute function public.handle_new_user_age_declaration();

comment on column public.age_assurance.date_of_birth is
  'Private date of birth used only to evaluate the user''s 18+ self-declaration; never expose through profile or discovery APIs.';

-- ===== supabase/migrations/20261206190000_private_profile_photos.sql =====

-- Private profile-photo storage. Only the owner and age-verified users viewing
-- an actively consented, publicly visible profile may read an image.
alter table public.profiles
  add column if not exists avatar_path text;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('profile-photos','profile-photos',false,5242880,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update
set public=false,file_size_limit=5242880,allowed_mime_types=array['image/jpeg','image/png','image/webp'];

drop policy if exists "DOMINUS profile photos read" on storage.objects;
create policy "DOMINUS profile photos read"
on storage.objects for select to authenticated
using (
  bucket_id = 'profile-photos'
  and (
    split_part(name,'/',1) = auth.uid()::text
    or (
      public.is_age_verified(auth.uid())
      and exists (
        select 1
        from public.profiles p
        where p.id::text = split_part(storage.objects.name,'/',1)
          and p.is_visible = true
          and public.is_age_verified(p.id)
          and public.has_active_profile_consent(p.id)
      )
    )
  )
);

drop policy if exists "DOMINUS profile photos upload" on storage.objects;
create policy "DOMINUS profile photos upload"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'profile-photos'
  and split_part(name,'/',1) = auth.uid()::text
  and public.is_age_verified(auth.uid())
  and public.has_active_profile_consent(auth.uid())
);

drop policy if exists "DOMINUS profile photos delete" on storage.objects;
create policy "DOMINUS profile photos delete"
on storage.objects for delete to authenticated
using (
  bucket_id = 'profile-photos'
  and split_part(name,'/',1) = auth.uid()::text
);

comment on column public.profiles.avatar_path is
  'Private Storage object path for the profile photo; never store public URLs.';

-- ===== supabase/migrations/20261206200000_match_view_avatar_path.sql =====

-- Expose only the private storage path (never a public URL) through the
-- existing mutual-match view. Signed URLs are generated client-side after RLS.
create or replace view public.matches
with (security_invoker = true)
as
select
  outgoing.recipient_id as match_user_id,
  greatest(outgoing.created_at, incoming.created_at) as matched_at,
  profile.handle,
  profile.display_name,
  profile.role,
  profile.city,
  profile.bio,
  profile.avatar_path
from public.likes outgoing
join public.likes incoming
  on incoming.sender_id = outgoing.recipient_id
 and incoming.recipient_id = outgoing.sender_id
join public.profiles profile
  on profile.id = outgoing.recipient_id
where outgoing.sender_id = auth.uid()
  and public.can_view_profile(outgoing.recipient_id);

-- ===== supabase/migrations/20261206210000_index_relationship_foreign_keys.sql =====

-- Cover the FK access patterns used by moderation, chat, rules and roulette.
create index if not exists blocks_blocked_id_idx on public.blocks(blocked_id);
create index if not exists chat_messages_sender_id_idx on public.chat_messages(sender_id);
create index if not exists relationship_ruleset_requests_requested_by_idx on public.relationship_ruleset_requests(requested_by);
create index if not exists relationship_ruleset_requests_requested_from_idx on public.relationship_ruleset_requests(requested_from);
create index if not exists relationship_rulesets_assigned_to_idx on public.relationship_rulesets(assigned_to);
create index if not exists relationship_rulesets_created_by_idx on public.relationship_rulesets(created_by);
create index if not exists relationship_tasks_created_by_idx on public.relationship_tasks(created_by);
create index if not exists report_moderation_events_moderator_id_idx on public.report_moderation_events(moderator_id);
create index if not exists reports_reported_user_id_idx on public.reports(reported_user_id);
create index if not exists reports_reporter_id_idx on public.reports(reporter_id);
create index if not exists reports_reviewed_by_idx on public.reports(reviewed_by);
create index if not exists roulette_ready_user_id_idx on public.roulette_ready(user_id);
create index if not exists roulette_responses_user_id_idx on public.roulette_responses(user_id);
create index if not exists roulette_sessions_activity_id_idx on public.roulette_sessions(activity_id);
create index if not exists roulette_sessions_created_by_idx on public.roulette_sessions(created_by);
create index if not exists roulette_sessions_top_only_confirmed_by_idx on public.roulette_sessions(top_only_confirmed_by);

-- ===== supabase/migrations/20261206220000_stop_roulette_when_relationship_paused_or_ended.sql =====

-- A paused or ended relationship must not leave a Roulette round running.
-- Pending rounds are cancelled; already accepted activities are stopped.
create or replace function public.stop_roulette_when_relationship_inactive()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status in ('paused','ended') and old.status is distinct from new.status then
    update public.roulette_sessions
       set status = case
             when status = 'accepted' then 'stopped'
             else 'cancelled'
           end,
           resolved_at = now()
     where relationship_id = new.id
       and status in ('waiting','revealed','accepted');
  end if;
  return new;
end;
$$;

revoke all on function public.stop_roulette_when_relationship_inactive() from public, anon, authenticated;

drop trigger if exists relationships_stop_roulette_on_inactive on public.relationships;
create trigger relationships_stop_roulette_on_inactive
after update of status on public.relationships
for each row
when (new.status in ('paused','ended') and old.status is distinct from new.status)
execute function public.stop_roulette_when_relationship_inactive();

comment on function public.stop_roulette_when_relationship_inactive() is
  'Automatically cancels pending Roulette rounds and stops accepted activities when a relationship is paused or ended.';

-- ===== supabase/migrations/20261206223831_revoke_birthdate_age_rpc.sql =====

-- DOMINUS only uses an explicit 18+ self-declaration in this release.
-- Prevent legacy browser RPCs from collecting or recording a date of birth.
revoke all on function public.declare_adult(date) from public, anon, authenticated;
revoke all on function public.record_self_declared_age(uuid, date) from public, anon, authenticated;

comment on function public.declare_adult(date) is
  'Legacy date-of-birth RPC retained for compatibility but unavailable to browser roles; use declare_adult() for the 18+ self-declaration.';

-- ===== supabase/migrations/20261207072000_stop_roulette_when_relationship_inactive.sql =====

-- Close active Roulette sessions when a relationship is paused or ended.
-- Waiting/revealed rounds are cancelled; mutually accepted activities are stopped.
create or replace function public.stop_roulette_when_relationship_inactive()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.status in ('paused', 'ended') and old.status is distinct from new.status then
    update public.roulette_sessions
       set status = case when status = 'accepted' then 'stopped' else 'cancelled' end,
           resolved_at = coalesce(resolved_at, now())
     where relationship_id = new.id
       and status in ('waiting', 'revealed', 'accepted');
  end if;
  return new;
end;
$function$;

revoke all on function public.stop_roulette_when_relationship_inactive() from public, anon, authenticated;

drop trigger if exists relationships_stop_roulette_on_inactive on public.relationships;
create trigger relationships_stop_roulette_on_inactive
after update of status on public.relationships
for each row execute function public.stop_roulette_when_relationship_inactive();

-- ===== supabase/migrations/20261207090000_harden_ruleset_content_immutability.sql =====

-- Protect every structured ruleset field, not only the legacy text columns.
-- Once a proposal is accepted, its exact content and context become immutable history.
create or replace function public.guard_relationship_ruleset()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  rel public.relationships%rowtype;
  creator_role text;
  recipient_role text;
begin
  if tg_op = 'INSERT' then
    if new.created_by <> auth.uid() or new.status <> 'draft'
       or new.proposed_at is not null or new.accepted_at is not null or new.responded_at is not null then
      raise exception 'A ruleset draft must be created by its author';
    end if;
    select * into rel from public.relationships r
    where r.id=new.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.assigned_to in (r.initiator_id,r.invitee_id)
      and new.assigned_to<>auth.uid();
    if not found then raise exception 'Rulesets require an active relationship and the other participant'; end if;
    if rel.initiator_id=new.created_by then
      creator_role:=rel.initiator_relation_role; recipient_role:=rel.invitee_relation_role;
    else
      creator_role:=rel.invitee_relation_role; recipient_role:=rel.initiator_relation_role;
    end if;
    if creator_role is distinct from 'dominant' or recipient_role is null or recipient_role not in ('sub','slave') then
      raise exception 'A ruleset can only be proposed by the relationship Dominant to its Sub or Slave';
    end if;
    return new;
  end if;

  if new.id is distinct from old.id
     or new.relationship_id is distinct from old.relationship_id
     or new.version is distinct from old.version
     or new.created_by is distinct from old.created_by
     or new.assigned_to is distinct from old.assigned_to
     or new.mode is distinct from old.mode
     or new.created_at is distinct from old.created_at then
    raise exception 'Ruleset identity is immutable';
  end if;

  if (
       new.title is distinct from old.title
       or new.answers is distinct from old.answers
       or new.questionnaire_answers is distinct from old.questionnaire_answers
       or new.structured_rules is distinct from old.structured_rules
       or new.concrete_rules is distinct from old.concrete_rules
       or new.document is distinct from old.document
       or new.hide_after_acceptance is distinct from old.hide_after_acceptance
     )
     and (auth.uid() <> old.created_by or old.status not in ('draft','changes_requested')) then
    raise exception 'Only the author may edit a draft or requested changes';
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
    if auth.uid() <> old.created_by then raise exception 'Only the author may submit or withdraw a ruleset'; end if;
    if new.status = 'proposed' then new.proposed_at := now(); end if;
  elsif old.status = 'proposed' and new.status in ('accepted','declined','changes_requested') then
    if auth.uid() <> old.assigned_to then raise exception 'Only the recipient may respond to a proposed ruleset'; end if;
    if new.status = 'accepted' then
      select * into rel from public.relationships r where r.id=old.relationship_id for update;
      if not found or rel.status <> 'active'
         or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then
        raise exception 'Rulesets can only be accepted in an active, age-verified relationship';
      end if;
      new.accepted_at := now();
    else
      new.responded_at := now();
    end if;
  elsif old.status = 'proposed' and new.status = 'withdrawn' then
    if auth.uid() <> old.created_by then raise exception 'Only the author may withdraw a proposed ruleset'; end if;
    new.proposed_at := null;
  elsif old.status = 'changes_requested' and new.status in ('proposed','withdrawn') then
    if auth.uid() <> old.created_by then raise exception 'Only the author may revise or withdraw a ruleset'; end if;
    if new.status = 'proposed' then new.proposed_at := now(); new.responded_at := null; end if;
  else
    raise exception 'Invalid ruleset state transition';
  end if;

  new.updated_at := now();
  return new;
end;
$function$;

revoke all on function public.guard_relationship_ruleset() from public, anon, authenticated;

-- ===== supabase/migrations/20261207120000_close_chat_on_relationship_end.sql =====

-- Close an open pair chat when its DOMINUS relationship is permanently ended.
-- A later relationship between the same two members can then start a fresh chat.

create or replace function public.close_chat_when_relationship_ended()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status is distinct from 'ended' and new.status = 'ended' then
    update public.chat_conversations c
       set status = 'closed',
           closed_at = now()
     where c.status in ('pending','active')
       and (
         (c.requester_id = new.initiator_id and c.recipient_id = new.invitee_id)
         or
         (c.requester_id = new.invitee_id and c.recipient_id = new.initiator_id)
       );
  end if;
  return new;
end;
$$;

revoke all on function public.close_chat_when_relationship_ended() from public, anon, authenticated;

drop trigger if exists close_chat_after_relationship_ended on public.relationships;
create trigger close_chat_after_relationship_ended
after update of status on public.relationships
for each row
when (old.status is distinct from new.status and new.status = 'ended')
execute function public.close_chat_when_relationship_ended();

comment on function public.close_chat_when_relationship_ended() is
  'Closes pending or active pair chat when their DOMINUS relationship is permanently ended, allowing a later relationship to begin a fresh chat.';

-- ===== supabase/migrations/20261207130000_scope_chat_to_relationship.sql =====

-- Scope new CONNECT conversations to one accepted DOMINUS relationship.
-- Existing pair chats remain readable as legacy records; all new invitations
-- must reference an active relationship between the two matched adults.

alter table public.chat_conversations
  add column if not exists relationship_id uuid
  references public.relationships(id) on delete set null;

drop index if exists public.chat_one_open_conversation_per_pair;

create unique index if not exists chat_one_open_conversation_per_relationship
  on public.chat_conversations (relationship_id)
  where relationship_id is not null and status in ('pending','active');

create unique index if not exists chat_one_open_legacy_conversation_per_pair
  on public.chat_conversations (
    least(requester_id, recipient_id),
    greatest(requester_id, recipient_id)
  )
  where relationship_id is null and status in ('pending','active');

create index if not exists chat_conversations_relationship_idx
  on public.chat_conversations (relationship_id, created_at desc);

create or replace function public.guard_chat_conversation_state()
returns trigger
language plpgsql
set search_path = ''
as $$
declare rel public.relationships%rowtype;
begin
  if tg_op = 'UPDATE' and new.status = 'closed' and current_user = 'postgres' then
    new.closed_at := coalesce(new.closed_at, now());
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.requester_id <> auth.uid() or new.status <> 'pending'
       or new.responded_at is not null or new.closed_at is not null
       or new.relationship_id is null or not public.can_chat_with(new.recipient_id) then
      raise exception 'A chat invitation requires an active relationship and mutual match';
    end if;
    select * into rel from public.relationships r
     where r.id = new.relationship_id and r.status = 'active'
       and auth.uid() in (r.initiator_id,r.invitee_id)
       and new.recipient_id in (r.initiator_id,r.invitee_id)
       and auth.uid() <> new.recipient_id;
    if not found then raise exception 'The selected active relationship does not belong to both chat participants'; end if;
    return new;
  end if;

  if new.id <> old.id or new.requester_id <> old.requester_id
     or new.recipient_id <> old.recipient_id
     or new.relationship_id is distinct from old.relationship_id
     or new.created_at <> old.created_at then
    raise exception 'Conversation identity and relationship are immutable';
  end if;
  if new.status = old.status then
    if new.responded_at is distinct from old.responded_at or new.closed_at is distinct from old.closed_at then
      raise exception 'Conversation timestamps are system-managed';
    end if;
    return new;
  end if;
  if old.status = 'pending' and new.status in ('active','declined') then
    if auth.uid() <> old.recipient_id or not public.can_chat_with(old.requester_id) then
      raise exception 'Only an eligible recipient can accept or decline a chat invitation';
    end if;
    select * into rel from public.relationships r
     where r.id = old.relationship_id and r.status = 'active'
       and auth.uid() in (r.initiator_id,r.invitee_id)
       and old.requester_id in (r.initiator_id,r.invitee_id);
    if not found then raise exception 'The relationship is no longer active'; end if;
    new.responded_at := now();
    if new.status = 'declined' then new.closed_at := now(); end if;
  elsif old.status = 'pending' and new.status = 'closed' then
    if auth.uid() <> old.requester_id then raise exception 'Only the requester can withdraw a pending invitation'; end if;
    new.closed_at := now();
  elsif old.status = 'active' and new.status = 'closed' then
    if auth.uid() not in (old.requester_id,old.recipient_id) then raise exception 'Only a participant can close the chat'; end if;
    new.closed_at := now();
  else
    raise exception 'Invalid chat conversation state transition';
  end if;
  return new;
end;
$$;

create or replace function public.close_chat_when_relationship_ended()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status is distinct from 'ended' and new.status = 'ended' then
    update public.chat_conversations c set status = 'closed', closed_at = now()
     where c.relationship_id = new.id and c.status in ('pending','active');
  end if;
  return new;
end;
$$;

create or replace function public.guard_chat_message_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  other_user_id uuid;
  relationship_status text;
begin
  if new.sender_id <> auth.uid() then raise exception 'Messages must be sent by the authenticated participant'; end if;
  select * into conversation_row from public.chat_conversations c
   where c.id = new.conversation_id for update;
  if not found or conversation_row.status <> 'active'
     or auth.uid() not in (conversation_row.requester_id,conversation_row.recipient_id) then
    raise exception 'An active chat conversation is required';
  end if;
  select r.status into relationship_status from public.relationships r
   where r.id = conversation_row.relationship_id
     and auth.uid() in (r.initiator_id,r.invitee_id)
     and conversation_row.requester_id in (r.initiator_id,r.invitee_id)
     and conversation_row.recipient_id in (r.initiator_id,r.invitee_id);
  if relationship_status is distinct from 'active' then
    raise exception 'The relationship must be active to send messages';
  end if;
  other_user_id := case when auth.uid() = conversation_row.requester_id then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then raise exception 'Chat eligibility or consent changed'; end if;
  new.created_at := now();
  return new;
end;
$$;

drop policy if exists "participants read active chat messages" on public.chat_messages;
create policy "participants read active chat messages"
on public.chat_messages for select to authenticated
using (
  exists (
    select 1 from public.chat_conversations c
    join public.relationships r on r.id = c.relationship_id
    where c.id = conversation_id and c.status in ('active','closed')
      and r.status in ('active','paused','ended')
      and (c.requester_id = auth.uid() or c.recipient_id = auth.uid())
      and public.can_chat_with(case when c.requester_id = auth.uid() then c.recipient_id else c.requester_id end)
  )
);

drop policy if exists "participants send messages in active chats" on public.chat_messages;
create policy "participants send messages in active chats"
on public.chat_messages for insert to authenticated
with check (
  sender_id = auth.uid() and exists (
    select 1 from public.chat_conversations c
    join public.relationships r on r.id = c.relationship_id
    where c.id = conversation_id and c.status = 'active' and r.status = 'active'
      and (c.requester_id = auth.uid() or c.recipient_id = auth.uid())
      and public.can_chat_with(case when c.requester_id = auth.uid() then c.recipient_id else c.requester_id end)
  )
);

comment on column public.chat_conversations.relationship_id is
  'DOMINUS relationship that owns this conversation. Null only for legacy pair chats created before relationship-scoped chat.';

-- ===== supabase/migrations/20261207133000_chat_per_relationship.sql =====

-- Bind every new chat to exactly one accepted DOMINUS relationship.
-- Legacy conversations are associated with the most recent matching relationship
-- where possible; conversations without a relationship remain legacy records.

alter table public.chat_conversations
  add column if not exists relationship_id uuid references public.relationships(id) on delete set null;

update public.chat_conversations c
set relationship_id = (
  select r.id
  from public.relationships r
  where (r.initiator_id = c.requester_id and r.invitee_id = c.recipient_id)
     or (r.initiator_id = c.recipient_id and r.invitee_id = c.requester_id)
  order by r.created_at desc
  limit 1
)
where c.relationship_id is null
  and exists (
    select 1
    from public.relationships r
    where (r.initiator_id = c.requester_id and r.invitee_id = c.recipient_id)
       or (r.initiator_id = c.recipient_id and r.invitee_id = c.requester_id)
  );

drop index if exists public.chat_one_open_conversation_per_pair;
create unique index if not exists chat_one_open_conversation_per_relationship
  on public.chat_conversations (relationship_id)
  where relationship_id is not null and status in ('pending','active');

create index if not exists chat_conversations_relationship_idx
  on public.chat_conversations (relationship_id, created_at desc);

create or replace function public.guard_chat_conversation_state()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  relationship_row public.relationships%rowtype;
begin
  if tg_op = 'UPDATE' and new.status = 'closed' and current_user = 'postgres' then
    new.closed_at := coalesce(new.closed_at, now());
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.requester_id <> auth.uid()
       or new.status <> 'pending'
       or new.responded_at is not null
       or new.closed_at is not null
       or new.relationship_id is null
       or not public.can_chat_with(new.recipient_id) then
      raise exception 'A chat invitation requires an eligible mutual match and an accepted relationship';
    end if;

    select * into relationship_row
    from public.relationships r
    where r.id = new.relationship_id
      and r.status = 'active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.recipient_id in (r.initiator_id,r.invitee_id)
      and new.recipient_id <> auth.uid();

    if not found then
      raise exception 'A chat invitation must belong to the selected active relationship';
    end if;
    return new;
  end if;

  if new.id <> old.id
     or new.requester_id <> old.requester_id
     or new.recipient_id <> old.recipient_id
     or new.relationship_id is distinct from old.relationship_id
     or new.created_at <> old.created_at then
    raise exception 'Conversation identity is immutable';
  end if;

  if new.status = old.status then
    if new.responded_at is distinct from old.responded_at
       or new.closed_at is distinct from old.closed_at then
      raise exception 'Conversation timestamps are system-managed';
    end if;
    return new;
  end if;

  if old.status = 'pending' and new.status in ('active','declined') then
    if auth.uid() <> old.recipient_id then
      raise exception 'Only the recipient can accept or decline a chat invitation';
    end if;
    select * into relationship_row
    from public.relationships r
    where r.id = old.relationship_id and r.status = 'active'
      and auth.uid() in (r.initiator_id,r.invitee_id);
    if not found or not public.can_chat_with(old.requester_id) then
      raise exception 'Chat eligibility or relationship state has changed';
    end if;
    new.responded_at := now();
    if new.status = 'declined' then new.closed_at := now(); end if;
  elsif old.status = 'pending' and new.status = 'closed' then
    if auth.uid() <> old.requester_id then
      raise exception 'Only the requester can withdraw a pending invitation';
    end if;
    new.closed_at := now();
  elsif old.status = 'active' and new.status = 'closed' then
    if auth.uid() not in (old.requester_id, old.recipient_id) then
      raise exception 'Only a conversation participant can close the chat';
    end if;
    new.closed_at := now();
  else
    raise exception 'Invalid chat conversation state transition';
  end if;
  return new;
end;
$$;

drop policy if exists "participants read active chat messages" on public.chat_messages;
drop policy if exists "participants read active or closed chat messages" on public.chat_messages;
create policy "participants read active chat messages"
on public.chat_messages for select to authenticated
using (
  exists (
    select 1
    from public.chat_conversations c
    join public.relationships r on r.id = c.relationship_id
    where c.id = conversation_id
      and c.status in ('active','closed')
      and r.status in ('active','paused','ended')
      and (c.requester_id = auth.uid() or c.recipient_id = auth.uid())
      and public.can_chat_with(case when c.requester_id = auth.uid() then c.recipient_id else c.requester_id end)
  )
);

create or replace function public.close_chat_when_relationship_ended()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status is distinct from 'ended' and new.status = 'ended' then
    update public.chat_conversations c
       set status = 'closed',
           closed_at = now()
     where c.relationship_id = new.id
       and c.status in ('pending','active');
  end if;
  return new;
end;
$$;

revoke all on function public.close_chat_when_relationship_ended() from public, anon, authenticated;

comment on column public.chat_conversations.relationship_id is
  'The accepted DOMINUS relationship that owns this conversation. New conversations must reference an active relationship; legacy rows may be null.';

-- ===== supabase/migrations/20261207140000_refine_chat_history_rls.sql =====

-- Preserve message history only for relationships paused or permanently ended.
-- A manually closed chat or a chat closed for a safety/eligibility event is not
-- made readable again just because its parent relationship still exists.

drop policy if exists "participants read active chat messages" on public.chat_messages;
create policy "participants read active chat messages"
on public.chat_messages for select to authenticated
using (
  exists (
    select 1
    from public.chat_conversations c
    join public.relationships r on r.id = c.relationship_id
    where c.id = conversation_id
      and (
        (c.status = 'active' and r.status in ('active','paused'))
        or (c.status = 'closed' and r.status = 'ended')
      )
      and ((c.requester_id = (select auth.uid())) or (c.recipient_id = (select auth.uid())))
      and public.can_chat_with(
        case when c.requester_id = (select auth.uid()) then c.recipient_id else c.requester_id end
      )
  )
);

drop policy if exists "participants send messages in active chats" on public.chat_messages;
create policy "participants send messages in active chats"
on public.chat_messages for insert to authenticated
with check (
  sender_id = (select auth.uid())
  and exists (
    select 1
    from public.chat_conversations c
    join public.relationships r on r.id = c.relationship_id
    where c.id = conversation_id
      and c.status = 'active'
      and r.status = 'active'
      and ((c.requester_id = (select auth.uid())) or (c.recipient_id = (select auth.uid())))
      and public.can_chat_with(
        case when c.requester_id = (select auth.uid()) then c.recipient_id else c.requester_id end
      )
  )
);

-- ===== supabase/migrations/20261207150000_roulette_completion_subject.sql =====

-- Make the submissive participant explicit in every curated Roulette
-- completion criterion without changing the existing measurable requirement.
update public.roulette_activity_pool
set completion_criteria =
  'Sub har afsluttet sin del af aktiviteten, når ' ||
  lower(left(trim(completion_criteria), 1)) ||
  substr(trim(completion_criteria), 2)
where active = true
  and position('Sub' in coalesce(completion_criteria, '')) = 0
  and nullif(trim(completion_criteria), '') is not null;

do $$
begin
  if exists (
    select 1
    from public.roulette_activity_pool
    where active = true
      and position('Sub' in coalesce(completion_criteria, '')) = 0
  ) then
    raise exception 'Every active Roulette completion criterion must explicitly name Sub';
  end if;
end
$$;

-- ===== supabase/migrations/20261207170000_unique_dominus_public_ids.sql =====

-- Give every profile a permanent, independently random public identifier.
-- Do not derive it from auth.users.id: the public ID must never reveal the
-- account UUID. A random UUID supplies 122 bits of unguessable entropy.
alter table public.profiles
  add column if not exists public_id text
  default ('DOM-' || upper(replace(gen_random_uuid()::text, '-', '')));

update public.profiles
set public_id = 'DOM-' || upper(replace(gen_random_uuid()::text, '-', ''))
where public_id is null;

alter table public.profiles
  alter column public_id set not null,
  alter column public_id set default ('DOM-' || upper(replace(gen_random_uuid()::text, '-', '')));

create unique index if not exists profiles_public_id_unique
  on public.profiles (public_id);

create or replace function public.guard_profile_public_id()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.public_id := 'DOM-' || upper(replace(gen_random_uuid()::text, '-', ''));
  elsif new.public_id is distinct from old.public_id then
    raise exception 'DOMINUS public ID is immutable';
  end if;
  return new;
end;
$$;

drop trigger if exists profiles_guard_public_id on public.profiles;
create trigger profiles_guard_public_id
before insert or update of public_id on public.profiles
for each row execute function public.guard_profile_public_id();

revoke all on function public.guard_profile_public_id() from public, anon, authenticated;

comment on column public.profiles.public_id is
  'Permanent random DOMINUS identifier, independent of the auth UUID. Share only with people the user wants to be discoverable by.';

-- ===== supabase/migrations/20261207170100_relationship_chat_without_match.sql =====

-- Let an accepted DOMINUS relationship authorize private chat without a CONNECT match.
-- Mutual likes remain a separate route for future discovery-based chat, but are not
-- required once both people have accepted a relationship invitation.

create or replace function public.can_chat_with(target_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    auth.uid() is not null
    and target_user_id is not null
    and target_user_id <> auth.uid()
    and public.is_age_verified(auth.uid())
    and public.is_age_verified(target_user_id)
    and public.has_active_profile_consent(auth.uid())
    and public.has_active_profile_consent(target_user_id)
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.is_visible = true
    )
    and exists (
      select 1 from public.profiles p
      where p.id = target_user_id and p.is_visible = true
    )
    and not exists (
      select 1 from public.blocks bl
      where (bl.blocker_id = auth.uid() and bl.blocked_id = target_user_id)
         or (bl.blocker_id = target_user_id and bl.blocked_id = auth.uid())
    )
    and (
      exists (
        select 1 from public.relationships r
        where r.status in ('active','paused','ended')
          and auth.uid() in (r.initiator_id,r.invitee_id)
          and target_user_id in (r.initiator_id,r.invitee_id)
          and r.initiator_id <> r.invitee_id
      )
      or exists (
        select 1 from public.likes a
        join public.likes b
          on b.sender_id = a.recipient_id
         and b.recipient_id = a.sender_id
        where a.sender_id = auth.uid()
          and a.recipient_id = target_user_id
      )
    );
$$;

-- Preserve the existing cleanup trigger, but make its access test aware of
-- accepted relationships. Removing a discovery like must not terminate a chat
-- independently authorized by an active relationship. Other safeguards remain.
create or replace function public.close_chats_for_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  target_user_id uuid;
begin
  if tg_table_name = 'blocks' then
    target_user_id := new.blocker_id;
  elsif tg_table_name = 'profile_consents' then
    target_user_id := new.user_id;
  elsif tg_table_name = 'age_assurance' then
    target_user_id := new.user_id;
  elsif tg_table_name = 'likes' then
    target_user_id := old.sender_id;
  elsif tg_table_name = 'profiles' then
    target_user_id := new.id;
  end if;

  if target_user_id is not null then
    update public.chat_conversations c
       set status = 'closed', closed_at = now()
     where c.status in ('pending','active')
       and (c.requester_id = target_user_id or c.recipient_id = target_user_id)
       and (
         not public.is_age_verified(c.requester_id)
         or not public.is_age_verified(c.recipient_id)
         or not public.has_active_profile_consent(c.requester_id)
         or not public.has_active_profile_consent(c.recipient_id)
         or not exists (select 1 from public.profiles p where p.id = c.requester_id and p.is_visible = true)
         or not exists (select 1 from public.profiles p where p.id = c.recipient_id and p.is_visible = true)
         or (
           not exists (
             select 1 from public.likes a
             join public.likes b on b.sender_id = a.recipient_id and b.recipient_id = a.sender_id
             where a.sender_id = c.requester_id and a.recipient_id = c.recipient_id
           )
           and not exists (
             select 1 from public.relationships r
             where r.status in ('active','paused','ended')
               and c.requester_id in (r.initiator_id,r.invitee_id)
               and c.recipient_id in (r.initiator_id,r.invitee_id)
           )
         )
         or exists (
           select 1 from public.blocks b
           where (b.blocker_id = c.requester_id and b.blocked_id = c.recipient_id)
              or (b.blocker_id = c.recipient_id and b.blocked_id = c.requester_id)
         )
       );
  end if;
  return new;
end;
$function$;

-- ===== supabase/migrations/20261207170200_allow_chat_invitation_decline_when_paused.sql =====

-- A pending chat invitation must remain dismissible if its relationship is paused.
-- Acceptance still requires an active relationship; decline is allowed while paused.

create or replace function public.guard_chat_conversation_state()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  relationship_row public.relationships%rowtype;
begin
  if tg_op = 'UPDATE' and new.status = 'closed' and current_user = 'postgres' then
    new.closed_at := coalesce(new.closed_at, now());
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.requester_id <> auth.uid()
       or new.status <> 'pending'
       or new.responded_at is not null
       or new.closed_at is not null
       or new.relationship_id is null
       or not public.can_chat_with(new.recipient_id) then
      raise exception 'A chat invitation requires an eligible participant and accepted relationship';
    end if;
    select * into relationship_row
    from public.relationships r
    where r.id = new.relationship_id
      and r.status = 'active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.recipient_id in (r.initiator_id,r.invitee_id)
      and new.recipient_id <> auth.uid();
    if not found then
      raise exception 'A chat invitation must belong to the selected active relationship';
    end if;
    return new;
  end if;

  if new.id <> old.id
     or new.requester_id <> old.requester_id
     or new.recipient_id <> old.recipient_id
     or new.relationship_id is distinct from old.relationship_id
     or new.created_at <> old.created_at then
    raise exception 'Conversation identity and relationship are immutable';
  end if;

  if new.status = old.status then
    if new.responded_at is distinct from old.responded_at
       or new.closed_at is distinct from old.closed_at then
      raise exception 'Conversation timestamps are system-managed';
    end if;
    return new;
  end if;

  if old.status = 'pending' and new.status in ('active','declined') then
    if auth.uid() <> old.recipient_id or not public.can_chat_with(old.requester_id) then
      raise exception 'Only an eligible recipient can accept or decline a chat invitation';
    end if;
    select * into relationship_row
    from public.relationships r
    where r.id = old.relationship_id
      and r.status in ('active','paused')
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and old.requester_id in (r.initiator_id,r.invitee_id);
    if not found then
      raise exception 'The relationship is no longer available for this invitation';
    end if;
    if new.status = 'active' and relationship_row.status <> 'active' then
      raise exception 'A paused relationship cannot open a new chat';
    end if;
    new.responded_at := now();
    if new.status = 'declined' then new.closed_at := now(); end if;
  elsif old.status = 'pending' and new.status = 'closed' then
    if auth.uid() <> old.requester_id then
      raise exception 'Only the requester can withdraw a pending invitation';
    end if;
    new.closed_at := now();
  elsif old.status = 'active' and new.status = 'closed' then
    if auth.uid() not in (old.requester_id,old.recipient_id) then
      raise exception 'Only a participant can close the chat';
    end if;
    new.closed_at := now();
  else
    raise exception 'Invalid chat conversation state transition';
  end if;
  return new;
end;
$$;

-- ===== supabase/migrations/20261207180000_private_public_id_lookup.sql =====

-- Keep public IDs unenumerable through the general profiles REST endpoint.
-- Users can only retrieve their own ID or resolve one exact ID through a
-- narrowly scoped function that reuses the established profile visibility rules.

revoke select on table public.profiles from public, anon, authenticated;

grant select (
  id, handle, display_name, role, city, bio, is_visible,
  show_online_status, created_at, updated_at, avatar_path
) on table public.profiles to authenticated;

create or replace function public.get_my_public_id()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select p.public_id
  from public.profiles p
  where auth.uid() is not null
    and p.id = auth.uid()
  limit 1;
$$;

create or replace function public.lookup_profile_by_public_id(p_public_id text)
returns table (
  id uuid,
  handle text,
  display_name text,
  role text,
  city text,
  bio text,
  avatar_path text,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.handle, p.display_name, p.role, p.city, p.bio, p.avatar_path, p.created_at
  from public.profiles p
  where auth.uid() is not null
    and p_public_id ~ '^DOM-[0-9A-F]{32}$'
    and p.public_id = p_public_id
    and p.is_visible = true
    and public.can_view_profile(p.id)
  limit 1;
$$;

revoke all on function public.get_my_public_id() from public, anon, authenticated;
revoke all on function public.lookup_profile_by_public_id(text) from public, anon, authenticated;
grant execute on function public.get_my_public_id() to authenticated;
grant execute on function public.lookup_profile_by_public_id(text) to authenticated;

comment on function public.get_my_public_id() is
  'Returns only the authenticated user own permanent DOMINUS public ID.';
comment on function public.lookup_profile_by_public_id(text) is
  'Resolves one exact shared DOMINUS ID, subject to existing profile visibility, adult eligibility, consent and block checks.';

-- ===== supabase/migrations/20261207190000_lock_public_profile_id_writes.sql =====

-- Restrict profile writes to editable columns; public_id and account timestamps
-- are server-managed. INSERT/UPDATE table grants would otherwise implicitly
-- grant column-level writes to public_id despite its trigger.
revoke insert, update on table public.profiles from public, anon, authenticated;

grant insert (
  id, handle, display_name, role, city, bio, is_visible, show_online_status, avatar_path
) on table public.profiles to authenticated;

grant update (
  handle, display_name, role, city, bio, is_visible, show_online_status, avatar_path
) on table public.profiles to authenticated;

-- ===== supabase/migrations/20261207200000_persistent_discovery_passes.sql =====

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

-- ===== supabase/migrations/20261207210000_remove_untrusted_signup_age_metadata.sql =====

-- Age assurance must be recorded only through the authenticated,
-- explicit 18+ declaration flow. Never trust user-editable signup metadata.

-- The active UI uses an explicit checkbox declaration without collecting
-- date of birth. Keep this RPC self-scoped to auth.uid(); it is not identity
-- verification and cannot be invoked for another account.
create or replace function public.declare_adult()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  existing_provider text;
  existing_status text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select aa.provider, aa.status
    into existing_provider, existing_status
  from public.age_assurance aa
  where aa.user_id = auth.uid()
  for update;

  if found then
    if existing_status = 'verified' and existing_provider <> 'self_declaration' then
      return true;
    end if;
    update public.age_assurance
       set provider = 'self_declaration',
           status = 'verified',
           verified_at = coalesce(verified_at, now()),
           expires_at = null,
           date_of_birth = null
     where user_id = auth.uid();
  else
    insert into public.age_assurance(user_id, provider, status, verified_at, expires_at, date_of_birth)
    values (auth.uid(), 'self_declaration', 'verified', now(), null, null);
  end if;

  return true;
end;
$$;

revoke all on function public.declare_adult() from public, anon;
grant execute on function public.declare_adult() to authenticated;

drop trigger if exists on_auth_user_created_age_declaration on auth.users;
drop function if exists public.handle_new_user_age_declaration();

comment on function public.declare_adult() is
  'Records the signed-in user''s explicit 18+ self-declaration. Signup metadata is never trusted.';

-- ===== supabase/migrations/20261207230000_exact_private_id_lookup.sql =====

-- Exact, privately shared DOMINUS IDs resolve profiles even when the owner
-- has disabled public discovery. This does not bypass age, consent or block checks.
-- General discovery continues to use can_view_profile() and its visibility gate.

create or replace function public.lookup_profile_by_public_id(p_public_id text)
returns table (
  id uuid,
  handle text,
  display_name text,
  role text,
  city text,
  bio text,
  avatar_path text,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.handle, p.display_name, p.role, p.city, p.bio, p.avatar_path, p.created_at
  from public.profiles p
  where auth.uid() is not null
    and p_public_id ~ '^DOM-[0-9A-F]{32}$'
    and p.public_id = p_public_id
    and p.id <> auth.uid()
    and public.is_age_verified(auth.uid())
    and public.is_age_verified(p.id)
    and public.has_active_profile_consent(p.id)
    and not exists (
      select 1 from public.blocks b
      where (b.blocker_id = auth.uid() and b.blocked_id = p.id)
         or (b.blocker_id = p.id and b.blocked_id = auth.uid())
    )
  limit 1;
$$;

revoke all on function public.lookup_profile_by_public_id(text) from public, anon, authenticated;
grant execute on function public.lookup_profile_by_public_id(text) to authenticated;

comment on function public.lookup_profile_by_public_id(text) is
  'Resolves one exact privately shared DOMINUS ID regardless of discovery visibility, while preserving age assurance, active profile consent and mutual block protections.';

-- ===== supabase/migrations/20261207240000_dominant_led_roulette.sql =====

-- Dominant-led Roulette: the Dominant can spin without the submissive
-- being online or marking readiness. The result is revealed to both participants;
-- the Dominant's explicit approval is recorded separately from the Slave's decision.

create or replace function public.create_dominant_roulette_session(
  target_relationship_id uuid,
  target_category text,
  target_mode text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  caller_relation_role text;
  chosen public.roulette_activity_pool%rowtype;
  new_session_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise')
     or target_mode not in ('remote','in_person') then
    raise exception 'Invalid Roulette category or context';
  end if;

  select * into rel
  from public.relationships r
  where r.id = target_relationship_id
  for update;

  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;

  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;

  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;

  if caller_relation_role <> 'dominant' then
    raise exception 'Only the Dominant may spin a Dominant-led Roulette round';
  end if;

  select * into chosen
  from public.roulette_activity_pool p
  where p.category = target_category
    and p.active = true
    and p.mode in (target_mode,'hybrid')
  order by random()
  limit 1;

  if not found then
    raise exception 'No Roulette activities available for this category and context';
  end if;

  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,
    duration_minutes,intensity,mode,completion_criteria,revealed_at,resolved_at,
    interaction_mode,display_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,
    chosen.title,chosen.description,chosen.duration_minutes,chosen.intensity,
    chosen.mode,chosen.completion_criteria,now(),null,target_mode,'shared'
  )
  returning id into new_session_id;

  return new_session_id;
end;
$$;

revoke all on function public.create_dominant_roulette_session(uuid,text,text) from public,anon;
grant execute on function public.create_dominant_roulette_session(uuid,text,text) to authenticated;

comment on function public.create_dominant_roulette_session(uuid,text,text) is
  'Lets the Dominant spin without the other participant being online. Reveals the result to both participants; the Dominant must explicitly approve it and the assignee may independently accept or decline.';

-- ===== supabase/migrations/20261207250000_roulette_task_chat_approval.sql =====

-- Dominant approval sends the task into the existing relationship chat.
alter table public.roulette_sessions
  add column if not exists dominant_approved_at timestamptz,
  add column if not exists task_sent_at timestamptz;

create or replace function public.approve_roulette_and_send_task(target_session_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  c public.chat_conversations%rowtype;
  message_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into s from public.roulette_sessions
  where id = target_session_id for update;
  if not found or s.status <> 'revealed' or s.display_mode <> 'shared'
     or s.created_by <> auth.uid() then
    raise exception 'Only the Dominant who created a revealed shared task can approve it';
  end if;

  select * into r from public.relationships
  where id = s.relationship_id for update;
  if not found or r.status <> 'active'
     or auth.uid() not in (r.initiator_id,r.invitee_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  if not (
    (r.initiator_id = auth.uid() and r.initiator_relation_role = 'dominant')
    or (r.invitee_id = auth.uid() and r.invitee_relation_role = 'dominant')
  ) then
    raise exception 'Only the assigned Dominant can approve this task';
  end if;

  if s.task_sent_at is not null then
    raise exception 'This task has already been sent';
  end if;

  select * into c from public.chat_conversations
  where relationship_id = s.relationship_id and status = 'active'
    and (requester_id = auth.uid() or recipient_id = auth.uid())
  order by created_at desc limit 1 for update;

  if not found then
    raise exception 'An active chat must be opened before sending a Roulette task';
  end if;

  insert into public.chat_messages(conversation_id,sender_id,body)
  values (
    c.id,
    auth.uid(),
    'Roulette-opgave: ' || coalesce(s.title,'Aktivitet') || E'\n\n' ||
    coalesce(s.description,'') || E'\n\n' ||
    'Afslutningskriterium: ' || coalesce(s.completion_criteria,'Følg den aftalte opgave.') ||
    E'\n\n' || 'Varighed: ' || coalesce(s.duration_minutes::text,'Ikke angivet') || ' minutter.'
  ) returning id into message_id;

  update public.roulette_sessions
  set dominant_approved_at = now(), task_sent_at = now()
  where id = target_session_id;

  return message_id;
end;
$$;

create or replace function public.respond_to_dominant_roulette_task(
  target_session_id uuid,
  target_decision text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then
    raise exception 'Invalid task response';
  end if;

  select * into s from public.roulette_sessions
  where id = target_session_id for update;
  if not found or s.status <> 'revealed' or s.task_sent_at is null then
    raise exception 'No sent task is awaiting your response';
  end if;

  select * into r from public.relationships
  where id = s.relationship_id for update;
  if not found or r.status <> 'active'
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'The relationship is no longer active';
  end if;

  if not (
    (r.initiator_id = auth.uid() and r.initiator_relation_role in ('sub','slave'))
    or (r.invitee_id = auth.uid() and r.invitee_relation_role in ('sub','slave'))
  ) then
    raise exception 'Only the assigned Sub can respond to this task';
  end if;

  update public.roulette_sessions
  set status = target_decision, resolved_at = now()
  where id = target_session_id;

  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision)
  on conflict (session_id,user_id) do update
    set decision = excluded.decision, responded_at = now();

  return target_decision;
end;
$$;

revoke all on function public.approve_roulette_and_send_task(uuid) from public,anon;
revoke all on function public.respond_to_dominant_roulette_task(uuid,text) from public,anon;
grant execute on function public.approve_roulette_and_send_task(uuid) to authenticated;
grant execute on function public.respond_to_dominant_roulette_task(uuid,text) to authenticated;

-- ===== supabase/migrations/20261208080000_connect_role_preferences.sql =====

-- CONNECT role intent is separate from the user's general profile role.
alter table public.profiles
  add column if not exists connect_role_preference text not null default 'undetermined'
  check (connect_role_preference in ('dominant','slave','undetermined'));

comment on column public.profiles.connect_role_preference is
  'Preferred role when matching on CONNECT. A dominant preference is paired with slave preference and vice versa; undetermined users use unrestricted discovery.';

-- ===== supabase/migrations/20261208142000_profile_pair_connect_intents.sql =====

-- Relationship intent belongs to a specific profile pair, never to the user's profile.
alter table public.likes
  add column if not exists relation_intent text not null default 'normal'
  check (relation_intent in ('slave', 'dominant', 'normal'));

comment on column public.likes.relation_intent is
  'The sender intent for this specific recipient: slave, dominant, or normal. It is not a permanent profile role.';

-- Profile roles are not part of profile creation; relationship roles are agreed later.
alter table public.profiles alter column role drop not null;

-- Remove the earlier, now-obsolete profile-level preference if that migration was applied.
alter table public.profiles drop column if exists connect_role_preference;

create index if not exists likes_recipient_intent_created_idx
  on public.likes (recipient_id, relation_intent, created_at desc);

-- The recipient can browse only people who explicitly selected "slave for me".
-- SECURITY INVOKER preserves the existing RLS rules on likes, profiles and relationships.
create or replace function public.get_slave_interest_pool()
returns table (
  id uuid,
  handle text,
  display_name text,
  city text,
  bio text,
  avatar_path text,
  created_at timestamptz
)
language sql
stable
security invoker
set search_path = ''
as $$
  select p.id, p.handle, p.display_name, p.city, p.bio, p.avatar_path, p.created_at
  from public.likes l
  join public.profiles p on p.id = l.sender_id
  where auth.uid() is not null
    and l.recipient_id = auth.uid()
    and l.relation_intent = 'slave'
    and public.can_view_profile(p.id)
    and not exists (
      select 1
      from public.relationships r
      where (r.initiator_id = auth.uid() and r.invitee_id = p.id)
         or (r.initiator_id = p.id and r.invitee_id = auth.uid())
    )
  order by l.created_at desc
  limit 500;
$$;

revoke all on function public.get_slave_interest_pool() from public, anon;
grant execute on function public.get_slave_interest_pool() to authenticated;

comment on function public.get_slave_interest_pool() is
  'Returns profiles that have explicitly selected the current user as the person they want to be a slave for, subject to normal profile visibility, age, consent, and block policies.';

-- ===== supabase/migrations/20261208153000_match_intent_context.sql =====

-- Expose both sides' per-profile swipe intent on mutual matches.
create or replace view public.matches as
select
  outgoing.recipient_id as match_user_id,
  greatest(outgoing.created_at, incoming.created_at) as matched_at,
  profile.handle,
  profile.display_name,
  profile.role,
  profile.city,
  profile.bio,
  profile.avatar_path,
  outgoing.relation_intent as my_intent,
  incoming.relation_intent as their_intent
from public.likes outgoing
join public.likes incoming
  on incoming.sender_id = outgoing.recipient_id
 and incoming.recipient_id = outgoing.sender_id
join public.profiles profile on profile.id = outgoing.recipient_id
where outgoing.sender_id = auth.uid()
  and public.can_view_profile(outgoing.recipient_id);

comment on view public.matches is
  'Mutual likes with each participant’s intent for this specific profile pair.';

-- ===== supabase/migrations/20261208170000_relationship_counterproposal_acceptance.sql =====

-- A counterproposal must be accepted by the original proposer before activation.
alter table public.relationships
  drop constraint if exists relationships_status_check;

alter table public.relationships
  add constraint relationships_status_check
  check (status in ('pending','counter_proposed','active','paused','ended','declined','cancelled'));

create or replace function public.respond_to_relationship_invitation(
  target_relationship_id uuid,
  response text,
  chosen_initiator_role text default null,
  chosen_invitee_role text default null
)
returns public.relationships
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select * into rel
  from public.relationships
  where id = target_relationship_id
  for update;

  if not found then raise exception 'Relationship not found'; end if;

  if response = 'accept' then
    if rel.status <> 'pending' or rel.invitee_id <> auth.uid() then
      raise exception 'Only the invitee can accept a pending invitation';
    end if;
    update public.relationships
      set status='active', accepted_at=now()
      where id=rel.id
      returning * into rel;
  elsif response = 'counter' then
    if rel.status <> 'pending' or rel.invitee_id <> auth.uid() then
      raise exception 'Only the invitee can counter a pending invitation';
    end if;
    if chosen_initiator_role not in ('dominant','slave','undefined')
       or chosen_invitee_role not in ('dominant','slave','undefined') then
      raise exception 'Invalid role selection';
    end if;
    if chosen_initiator_role='dominant' and chosen_invitee_role<>'slave'
       or chosen_initiator_role='slave' and chosen_invitee_role<>'dominant'
       or chosen_initiator_role='undefined' and chosen_invitee_role<>'undefined' then
      raise exception 'Role pairing is not complementary';
    end if;
    update public.relationships
      set status='counter_proposed',
          initiator_relation_role=chosen_initiator_role,
          invitee_relation_role=chosen_invitee_role
      where id=rel.id
      returning * into rel;
  elsif response = 'accept_counter' then
    if rel.status <> 'counter_proposed' or rel.initiator_id <> auth.uid() then
      raise exception 'Only the original proposer can accept a counterproposal';
    end if;
    update public.relationships
      set status='active', accepted_at=now()
      where id=rel.id
      returning * into rel;
  elsif response = 'decline' then
    if rel.status not in ('pending','counter_proposed')
       or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
      raise exception 'Invitation cannot be declined by this user';
    end if;
    update public.relationships set status='declined'
      where id=rel.id returning * into rel;
  else
    raise exception 'Unsupported response';
  end if;
  return rel;
end;
$$;

revoke all on function public.respond_to_relationship_invitation(uuid,text,text,text) from public, anon;
grant execute on function public.respond_to_relationship_invitation(uuid,text,text,text) to authenticated;

-- ===== supabase/migrations/20261208183000_counterproposal_acceptance_constraint.sql =====

-- Counterproposals remain pending until the original proposer accepts them.
alter table public.relationships
  drop constraint if exists relationships_acceptance_time;

alter table public.relationships
  add constraint relationships_acceptance_time
  check (
    ((status in ('pending','counter_proposed','declined','cancelled')) and accepted_at is null)
    or
    ((status in ('active','paused','ended')) and accepted_at is not null)
  );

-- Ensure every transition to active is only possible after an explicit acceptance.
create or replace function public.respond_to_relationship_invitation(
  target_relationship_id uuid,
  response text,
  chosen_initiator_role text default null,
  chosen_invitee_role text default null
)
returns public.relationships
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into rel from public.relationships
  where id = target_relationship_id for update;
  if not found then raise exception 'Relationship not found'; end if;

  if response = 'accept' then
    if rel.status <> 'pending' or rel.invitee_id <> auth.uid() then
      raise exception 'Only the invitee can accept a pending invitation';
    end if;
    update public.relationships set status='active', accepted_at=now()
      where id=rel.id returning * into rel;

  elsif response = 'counter' then
    if rel.status <> 'pending' or rel.invitee_id <> auth.uid() then
      raise exception 'Only the invitee can counter a pending invitation';
    end if;
    if chosen_initiator_role not in ('dominant','slave','undefined')
       or chosen_invitee_role not in ('dominant','slave','undefined') then
      raise exception 'Invalid role selection';
    end if;
    if not (
      (chosen_initiator_role='undefined' and chosen_invitee_role='undefined')
      or (chosen_initiator_role='dominant' and chosen_invitee_role='slave')
      or (chosen_initiator_role='slave' and chosen_invitee_role='dominant')
    ) then raise exception 'Role pairing is not complementary'; end if;

    update public.relationships
      set status='counter_proposed',
          initiator_relation_role=chosen_initiator_role,
          invitee_relation_role=chosen_invitee_role,
          accepted_at=null
      where id=rel.id returning * into rel;

  elsif response = 'accept_counter' then
    if rel.status <> 'counter_proposed' or rel.initiator_id <> auth.uid() then
      raise exception 'Only the original proposer can accept a counterproposal';
    end if;
    update public.relationships set status='active', accepted_at=now()
      where id=rel.id returning * into rel;

  elsif response = 'decline' then
    if rel.status not in ('pending','counter_proposed')
       or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
      raise exception 'Invitation cannot be declined by this user';
    end if;
    update public.relationships set status='declined', ended_at=now()
      where id=rel.id returning * into rel;
  else
    raise exception 'Unsupported response';
  end if;
  return rel;
end;
$$;

revoke all on function public.respond_to_relationship_invitation(uuid,text,text,text) from public, anon;
grant execute on function public.respond_to_relationship_invitation(uuid,text,text,text) to authenticated;

-- ===== supabase/migrations/20261208190000_matches_security_invoker.sql =====

-- Keep match results subject to the querying user's RLS policies.
alter view public.matches set (security_invoker = true);

-- ===== supabase/migrations/20261208191000_guard_counterproposal_transitions.sql =====

-- Permit a relationship counterproposal while preserving explicit two-party acceptance.
-- The invitee may counter with a valid role pairing; only the original initiator
-- may accept that counterproposal. Either participant may decline it.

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
    if old.status <> 'pending'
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
      raise exception 'Relationship roles cannot change without an explicit response';
    end if;
    return new;
  end if;

  if old.status = 'pending' and new.status = 'active' then
    if auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee can accept a relationship invitation';
    end if;
    new.accepted_at := now();
    new.ended_at := null;
  elsif old.status = 'pending' and new.status = 'counter_proposed' then
    if auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee can counter a relationship invitation';
    end if;
    new.accepted_at := null;
    new.ended_at := null;
  elsif old.status = 'counter_proposed' and new.status = 'active' then
    if auth.uid() <> old.initiator_id then
      raise exception 'Only the original proposer can accept a counterproposal';
    end if;
    new.accepted_at := now();
    new.ended_at := null;
  elsif old.status = 'pending' and new.status = 'declined' then
    if auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee can decline a relationship invitation';
    end if;
    new.accepted_at := null;
    new.ended_at := now();
  elsif old.status = 'counter_proposed' and new.status = 'declined' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can decline a counterproposal';
    end if;
    new.accepted_at := null;
    new.ended_at := now();
  elsif old.status = 'pending' and new.status = 'cancelled' then
    if auth.uid() <> old.initiator_id then
      raise exception 'Only the initiator can cancel a pending relationship invitation';
    end if;
    new.accepted_at := null;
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
    new.ended_at := null;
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

-- ===== supabase/migrations/20261209100000_connect_interest_pools.sql =====

-- CONNECT role intent is selected per profile pair. Keep the general swipe pool
-- inclusive, and expose separate incoming slave / dominant interest pools.
create or replace function public.get_connect_interest_pool(target_intent text default null)
returns table (
  id uuid,
  handle text,
  display_name text,
  city text,
  bio text,
  avatar_path text,
  created_at timestamptz,
  relation_intent text
)
language sql
stable
security invoker
set search_path = ''
as $$
  select p.id, p.handle, p.display_name, p.city, p.bio, p.avatar_path,
         p.created_at, l.relation_intent
  from public.likes l
  join public.profiles p on p.id = l.sender_id
  where auth.uid() is not null
    and l.recipient_id = auth.uid()
    and (target_intent is null or l.relation_intent = target_intent)
    and (target_intent is null or target_intent in ('slave','dominant'))
    and public.can_view_profile(p.id)
    and not exists (
      select 1
      from public.relationships r
      where (r.initiator_id = auth.uid() and r.invitee_id = p.id)
         or (r.initiator_id = p.id and r.invitee_id = auth.uid())
    )
  order by l.created_at desc
  limit 500;
$$;

revoke all on function public.get_connect_interest_pool(text) from public, anon;
grant execute on function public.get_connect_interest_pool(text) to authenticated;

comment on function public.get_connect_interest_pool(text) is
  'Returns profiles who explicitly selected the authenticated user as their intended relationship role, or all incoming intents when target_intent is null. Profile visibility, consent, age and block checks still apply.';

-- ===== supabase/migrations/20261209110000_roulette_task_options.sql =====

-- Roulette options belong to the generated round and can be adjusted by
-- the relationship Dominant both before approval and after the spin.
alter table public.roulette_sessions
  add column if not exists task_options jsonb not null default '{}'::jsonb;

alter table public.roulette_sessions
  add constraint roulette_sessions_task_options_shape
  check (
    jsonb_typeof(task_options) = 'object'
    and (task_options - array['clothing','equipment','timeframe']) = '{}'::jsonb
    and coalesce(length(task_options->>'clothing'),0) <= 200
    and coalesce(length(task_options->>'equipment'),0) <= 200
    and coalesce(length(task_options->>'timeframe'),0) <= 40
  );

create or replace function public.update_dominant_roulette_options(
  target_session_id uuid,
  target_options jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  normalized jsonb;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if jsonb_typeof(target_options) <> 'object'
     or (target_options - array['clothing','equipment','timeframe']) <> '{}'::jsonb
     or coalesce(length(target_options->>'clothing'),0) > 200
     or coalesce(length(target_options->>'equipment'),0) > 200
     or coalesce(length(target_options->>'timeframe'),0) > 40 then
    raise exception 'Invalid Roulette options';
  end if;

  normalized := jsonb_strip_nulls(jsonb_build_object(
    'clothing', nullif(btrim(target_options->>'clothing'),''),
    'equipment', nullif(btrim(target_options->>'equipment'),''),
    'timeframe', nullif(btrim(target_options->>'timeframe'),'')
  ));

  select * into s from public.roulette_sessions
  where id=target_session_id for update;
  if not found or s.status <> 'revealed' or s.task_sent_at is not null
     or s.display_mode <> 'shared' or s.created_by <> auth.uid() then
    raise exception 'Only the Dominant may adjust an unsent Roulette task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status <> 'active'
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id)
     or not (
       (r.initiator_id=auth.uid() and r.initiator_relation_role='dominant')
       or (r.invitee_id=auth.uid() and r.invitee_relation_role='dominant')
     ) then
    raise exception 'Only the assigned Dominant in an active relationship may adjust this task';
  end if;

  update public.roulette_sessions set task_options=normalized where id=target_session_id;
  return normalized;
end;
$$;

create or replace function public.approve_roulette_and_send_task(target_session_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  c public.chat_conversations%rowtype;
  message_id uuid;
  message_body text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into s from public.roulette_sessions
  where id=target_session_id for update;
  if not found or s.status <> 'revealed' or s.display_mode <> 'shared'
     or s.created_by <> auth.uid() or s.task_sent_at is not null then
    raise exception 'Only the Dominant who created an unsent revealed task can approve it';
  end if;

  select * into r from public.relationships
  where id=s.relationship_id for update;
  if not found or r.status <> 'active'
     or auth.uid() not in (r.initiator_id,r.invitee_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id)
     or not (
       (r.initiator_id=auth.uid() and r.initiator_relation_role='dominant')
       or (r.invitee_id=auth.uid() and r.invitee_relation_role='dominant')
     ) then
    raise exception 'An active, age-verified relationship and its Dominant are required';
  end if;

  select * into c from public.chat_conversations
  where relationship_id=s.relationship_id and status='active'
    and (requester_id=auth.uid() or recipient_id=auth.uid())
  order by created_at desc limit 1 for update;
  if not found then raise exception 'An active chat must be opened before sending a Roulette task'; end if;

  message_body := 'Roulette-opgave: ' || coalesce(s.title,'Aktivitet') || E'\n\n' ||
    coalesce(s.description,'') || E'\n\n' ||
    'Afslutningskriterium: ' || coalesce(s.completion_criteria,'Følg den aftalte opgave.') ||
    E'\n\n' || 'Varighed: ' || coalesce(s.duration_minutes::text,'Ikke angivet') || ' minutter.';

  if nullif(s.task_options->>'clothing','') is not null then
    message_body := message_body || E'\n' || 'Påklædning: ' || (s.task_options->>'clothing');
  end if;
  if nullif(s.task_options->>'equipment','') is not null then
    message_body := message_body || E'\n' || 'Remedier: ' || (s.task_options->>'equipment');
  end if;
  if nullif(s.task_options->>'timeframe','') is not null then
    message_body := message_body || E'\n' || 'Tidshorisont: ' || (s.task_options->>'timeframe');
  end if;

  insert into public.chat_messages(conversation_id,sender_id,body)
  values(c.id,auth.uid(),message_body) returning id into message_id;

  update public.roulette_sessions
  set dominant_approved_at=now(), task_sent_at=now()
  where id=target_session_id;
  return message_id;
end;
$$;

revoke all on function public.update_dominant_roulette_options(uuid,jsonb) from public,anon;
grant execute on function public.update_dominant_roulette_options(uuid,jsonb) to authenticated;
revoke all on function public.approve_roulette_and_send_task(uuid) from public,anon;
grant execute on function public.approve_roulette_and_send_task(uuid) to authenticated;

-- ===== supabase/migrations/20261209120000_auto_relationship_chat_and_ruleset_notices.sql =====

-- Every mutually accepted DOMINUS relationship gets its own open chat.
-- The invitation is the relationship itself; no second chat-acceptance step.
create or replace function public.guard_chat_conversation_state()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
begin
  if tg_op='INSERT' and current_user='postgres' and new.status='active' then
    select * into rel from public.relationships
    where id=new.relationship_id and status='active'
      and new.requester_id=initiator_id and new.recipient_id=invitee_id;
    if not found or new.responded_at is null or new.closed_at is not null then
      raise exception 'Automatic chat creation requires an active accepted relationship';
    end if;
    return new;
  end if;

  if tg_op='UPDATE' and new.status='closed' and current_user='postgres' then
    new.closed_at := coalesce(new.closed_at, now());
    return new;
  end if;

  if tg_op='INSERT' then
    if new.requester_id <> auth.uid()
       or new.status <> 'pending'
       or new.responded_at is not null
       or new.closed_at is not null
       or new.relationship_id is null
       or not public.can_chat_with(new.recipient_id) then
      raise exception 'A chat invitation requires an eligible mutual match and an accepted relationship';
    end if;
    select * into rel
    from public.relationships r
    where r.id=new.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.recipient_id in (r.initiator_id,r.invitee_id)
      and new.recipient_id<>auth.uid();
    if not found then raise exception 'A chat invitation must belong to the selected active relationship'; end if;
    return new;
  end if;

  if new.id<>old.id or new.requester_id<>old.requester_id
     or new.recipient_id<>old.recipient_id
     or new.relationship_id is distinct from old.relationship_id
     or new.created_at<>old.created_at then
    raise exception 'Conversation identity is immutable';
  end if;
  if new.status=old.status then
    if new.responded_at is distinct from old.responded_at or new.closed_at is distinct from old.closed_at then
      raise exception 'Conversation timestamps are system-managed';
    end if;
    return new;
  end if;
  if old.status='pending' and new.status in ('active','declined') then
    if auth.uid()<>old.recipient_id then raise exception 'Only the recipient can accept or decline a chat invitation'; end if;
    select * into rel from public.relationships r where r.id=old.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id);
    if not found or not public.can_chat_with(old.requester_id) then raise exception 'Chat eligibility or relationship state has changed'; end if;
    new.responded_at:=now();
    if new.status='declined' then new.closed_at:=now(); end if;
  elsif old.status='pending' and new.status='closed' then
    if auth.uid()<>old.requester_id then raise exception 'Only the requester can withdraw a pending invitation'; end if;
    new.closed_at:=now();
  elsif old.status='active' and new.status='closed' then
    if auth.uid() not in (old.requester_id,old.recipient_id) then raise exception 'Only a conversation participant can close the chat'; end if;
    new.closed_at:=now();
  else
    raise exception 'Invalid chat conversation state transition';
  end if;
  return new;
end;
$$;

create or replace function public.open_chat_when_relationship_activated()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status='active'
     and (tg_op='INSERT' or old.status is distinct from 'active') then
    insert into public.chat_conversations(
      requester_id,recipient_id,relationship_id,status,responded_at
    ) values (
      new.initiator_id,new.invitee_id,new.id,'active',now()
    )
    on conflict (relationship_id)
      where relationship_id is not null and status in ('pending','active')
      do nothing;
  end if;
  return new;
end;
$$;

revoke all on function public.open_chat_when_relationship_activated() from public,anon,authenticated;
drop trigger if exists open_chat_after_relationship_activated on public.relationships;
create trigger open_chat_after_relationship_activated
after insert or update of status on public.relationships
for each row
when (new.status='active')
execute function public.open_chat_when_relationship_activated();

-- A newly proposed ruleset is announced in the relationship's existing chat.
create or replace function public.notify_ruleset_proposal_in_chat()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  conversation_id uuid;
  mode_label text;
begin
  if new.status='proposed' and (tg_op='INSERT' or old.status is distinct from 'proposed') then
    select id into conversation_id
    from public.chat_conversations
    where relationship_id=new.relationship_id and status='active'
    order by created_at desc limit 1;

    if conversation_id is not null then
      mode_label:=case when new.mode='remote' then 'Remote' else 'fysisk' end;
      insert into public.chat_messages(conversation_id,sender_id,body)
      values(
        conversation_id,
        new.created_by,
        'Din herskerinde har lavet et regelsæt, der kræver din opmærksomhed. Se mere under Regelsæt ('||mode_label||'). Du kan gennemgå og acceptere eller afslå forslaget.'
      );
    end if;
  end if;
  return new;
end;
$$;

revoke all on function public.notify_ruleset_proposal_in_chat() from public,anon,authenticated;
drop trigger if exists notify_ruleset_proposal_in_chat on public.relationship_rulesets;
create trigger notify_ruleset_proposal_in_chat
after insert or update of status on public.relationship_rulesets
for each row
when (new.status='proposed')
execute function public.notify_ruleset_proposal_in_chat();

comment on function public.open_chat_when_relationship_activated() is
  'Creates the relationship-scoped chat as soon as both participants accept the relationship and its role pairing.';
comment on function public.notify_ruleset_proposal_in_chat() is
  'Notifies the ruleset recipient in their relationship chat when a new ruleset proposal is submitted.';

-- ===== supabase/migrations/20261209130000_relationship_display_names.sql =====

-- Relationship-specific display names are controlled by the agreed Dominant.
alter table public.relationships
  add column if not exists dominant_display_name text,
  add column if not exists submissive_display_name text;

alter table public.relationships
  add constraint relationships_display_names_length
  check (
    dominant_display_name is null or char_length(btrim(dominant_display_name)) between 1 and 32
  ) not valid;
alter table public.relationships
  add constraint relationships_submissive_display_name_length
  check (
    submissive_display_name is null or char_length(btrim(submissive_display_name)) between 1 and 32
  ) not valid;

create or replace function public.update_relationship_display_names(
  target_relationship_id uuid,
  target_dominant_name text,
  target_submissive_name text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  dominant_name text;
  submissive_name text;
  conversation_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  dominant_name:=nullif(btrim(target_dominant_name),'');
  submissive_name:=nullif(btrim(target_submissive_name),'');
  if dominant_name is null or submissive_name is null
     or char_length(dominant_name)>32 or char_length(submissive_name)>32 then
    raise exception 'Both display names must contain 1 to 32 characters';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status not in ('active','paused')
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
     ) then
    raise exception 'Only the Dominant in this relationship may change its display names';
  end if;

  update public.relationships
  set dominant_display_name=dominant_name,
      submissive_display_name=submissive_name
  where id=target_relationship_id
  returning * into rel;

  select id into conversation_id from public.chat_conversations
  where relationship_id=target_relationship_id and status='active'
  order by created_at desc limit 1;

  if conversation_id is not null and rel.status='active' then
    insert into public.chat_messages(conversation_id,sender_id,body)
    values(
      conversation_id,
      auth.uid(),
      'Visningsnavne ændret: Du vises fremover som "'||dominant_name||'", og din slave vises som "'||submissive_name||'".'
    );
  end if;

  return jsonb_build_object(
    'dominant_display_name',rel.dominant_display_name,
    'submissive_display_name',rel.submissive_display_name
  );
end;
$$;

revoke all on function public.update_relationship_display_names(uuid,text,text) from public,anon;
grant execute on function public.update_relationship_display_names(uuid,text,text) to authenticated;

-- ===== supabase/migrations/20261209140000_chat_controls.sql =====

-- The Dominant can configure how many consecutive messages the Sub/Slave
-- may send and can temporarily pause their ability to write in chat.
alter table public.relationships
  add column if not exists submissive_message_limit smallint,
  add column if not exists submissive_silenced_until timestamptz;

alter table public.relationships
  add constraint relationships_submissive_message_limit_check
  check (submissive_message_limit is null or submissive_message_limit between 1 and 3)
  not valid;

create or replace function public.update_submissive_chat_controls(
  target_relationship_id uuid,
  target_message_limit smallint
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_message_limit is not null and target_message_limit not between 1 and 3 then
    raise exception 'Message limit must be unlimited or between one and three';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
     ) then
    raise exception 'Only the Dominant in an active, age-verified relationship may set chat controls';
  end if;

  update public.relationships
  set submissive_message_limit=target_message_limit
  where id=target_relationship_id
  returning * into rel;

  return jsonb_build_object(
    'submissive_message_limit',rel.submissive_message_limit,
    'submissive_silenced_until',rel.submissive_silenced_until
  );
end;
$$;

create or replace function public.set_submissive_chat_silence(
  target_relationship_id uuid,
  target_duration_minutes integer
)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  silence_end timestamptz;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_duration_minutes is null or target_duration_minutes not between 0 and 1440 then
    raise exception 'Silence duration must be between zero and 1440 minutes';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
     ) then
    raise exception 'Only the Dominant in an active, age-verified relationship may set chat silence';
  end if;

  silence_end:=case when target_duration_minutes=0 then null
    else clock_timestamp()+make_interval(mins=>target_duration_minutes) end;
  update public.relationships
  set submissive_silenced_until=silence_end
  where id=target_relationship_id;

  return silence_end;
end;
$$;

create or replace function public.guard_chat_message_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  relationship_row public.relationships%rowtype;
  other_user_id uuid;
  my_relationship_role text;
  dominant_user_id uuid;
  message_limit smallint;
  silence_until timestamptz;
  last_dominant_message_at timestamptz;
  submissive_messages_since_reply integer;
begin
  if new.sender_id <> auth.uid() then
    raise exception 'Messages must be sent by the authenticated participant';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.id=new.conversation_id for update;
  if not found or conversation_row.status<>'active'
     or auth.uid() not in (conversation_row.requester_id,conversation_row.recipient_id) then
    raise exception 'An active chat conversation is required';
  end if;

  select * into relationship_row
  from public.relationships r
  where r.id=conversation_row.relationship_id
    and auth.uid() in (r.initiator_id,r.invitee_id)
    and conversation_row.requester_id in (r.initiator_id,r.invitee_id)
    and conversation_row.recipient_id in (r.initiator_id,r.invitee_id)
  for update;

  if not found or relationship_row.status<>'active' then
    raise exception 'The relationship must be active to send messages';
  end if;

  other_user_id:=case when auth.uid()=conversation_row.requester_id
    then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then
    raise exception 'Chat eligibility or consent changed';
  end if;

  my_relationship_role:=case when auth.uid()=relationship_row.initiator_id
    then relationship_row.initiator_relation_role else relationship_row.invitee_relation_role end;

  if my_relationship_role in ('sub','slave') then
    silence_until:=relationship_row.submissive_silenced_until;
    if silence_until is not null and silence_until>clock_timestamp() then
      raise exception 'Chat is paused until %', silence_until;
    end if;

    message_limit:=relationship_row.submissive_message_limit;
    if message_limit is not null then
      dominant_user_id:=case when relationship_row.initiator_relation_role='dominant'
        then relationship_row.initiator_id else relationship_row.invitee_id end;

      select max(m.created_at) into last_dominant_message_at
      from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.sender_id=dominant_user_id;

      select count(*)::integer into submissive_messages_since_reply
      from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.sender_id=auth.uid()
        and (last_dominant_message_at is null or m.created_at>last_dominant_message_at);

      if submissive_messages_since_reply>=message_limit then
        raise exception 'You have reached the consecutive message limit. Wait for the Dominant to reply.';
      end if;
    end if;
  end if;

  new.created_at:=clock_timestamp();
  return new;
end;
$$;

revoke all on function public.update_submissive_chat_controls(uuid,smallint) from public,anon;
grant execute on function public.update_submissive_chat_controls(uuid,smallint) to authenticated;
revoke all on function public.set_submissive_chat_silence(uuid,integer) from public,anon;
grant execute on function public.set_submissive_chat_silence(uuid,integer) to authenticated;

comment on column public.relationships.submissive_message_limit is
  'Optional maximum number of consecutive Sub/Slave messages allowed before a Dominant reply; null means unlimited.';
comment on column public.relationships.submissive_silenced_until is
  'Timestamp until which the Sub/Slave is unable to send chat messages; only the assigned Dominant can change it.';

-- ===== supabase/migrations/20261209150000_roulette_task_responses_in_chat.sql =====

-- Link an approved Roulette task to its chat message so the Sub/Slave
-- can respond from Chat without opening or accessing the Roulette feature.
alter table public.chat_messages
  add column if not exists roulette_session_id uuid
  references public.roulette_sessions(id) on delete set null;

create index if not exists chat_messages_roulette_session_idx
  on public.chat_messages(roulette_session_id)
  where roulette_session_id is not null;

create or replace function public.approve_roulette_and_send_task(target_session_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  c public.chat_conversations%rowtype;
  message_id uuid;
  message_body text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into s from public.roulette_sessions
  where id=target_session_id for update;
  if not found or s.status<>'revealed' or s.display_mode<>'shared'
     or s.created_by<>auth.uid() or s.task_sent_at is not null then
    raise exception 'Only the Dominant who created an unsent revealed task can approve it';
  end if;

  select * into r from public.relationships
  where id=s.relationship_id for update;
  if not found or r.status<>'active'
     or auth.uid() not in (r.initiator_id,r.invitee_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id)
     or not (
       (r.initiator_id=auth.uid() and r.initiator_relation_role='dominant')
       or (r.invitee_id=auth.uid() and r.invitee_relation_role='dominant')
     ) then
    raise exception 'An active, age-verified relationship and its Dominant are required';
  end if;

  select * into c from public.chat_conversations
  where relationship_id=s.relationship_id and status='active'
    and (requester_id=auth.uid() or recipient_id=auth.uid())
  order by created_at desc limit 1 for update;
  if not found then raise exception 'An active relationship chat is required'; end if;

  message_body := 'Roulette-opgave: ' || coalesce(s.title,'Aktivitet') || E'\n\n' ||
    coalesce(s.description,'') || E'\n\n' ||
    'Afslutningskriterium: ' || coalesce(s.completion_criteria,'Følg den aftalte opgave.') ||
    E'\n\n' || 'Varighed: ' || coalesce(s.duration_minutes::text,'Ikke angivet') || ' minutter.';

  if nullif(s.task_options->>'clothing','') is not null then
    message_body := message_body || E'\n' || 'Påklædning: ' || (s.task_options->>'clothing');
  end if;
  if nullif(s.task_options->>'equipment','') is not null then
    message_body := message_body || E'\n' || 'Remedier: ' || (s.task_options->>'equipment');
  end if;
  if nullif(s.task_options->>'timeframe','') is not null then
    message_body := message_body || E'\n' || 'Tidshorisont: ' || (s.task_options->>'timeframe');
  end if;

  insert into public.chat_messages(conversation_id,sender_id,body,roulette_session_id)
  values(c.id,auth.uid(),message_body,target_session_id)
  returning id into message_id;

  update public.roulette_sessions
  set dominant_approved_at=now(),task_sent_at=now()
  where id=target_session_id;
  return message_id;
end;
$$;

revoke all on function public.approve_roulette_and_send_task(uuid) from public,anon;
grant execute on function public.approve_roulette_and_send_task(uuid) to authenticated;

-- ===== supabase/migrations/20261209160000_ruleset_notice_neutral_top.sql =====

-- Use the product's inclusive role term in ruleset notices.
create or replace function public.notify_ruleset_proposal_in_chat()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  conversation_id uuid;
  mode_label text;
begin
  if new.status='proposed' and (tg_op='INSERT' or old.status is distinct from 'proposed') then
    select id into conversation_id
    from public.chat_conversations
    where relationship_id=new.relationship_id and status='active'
    order by created_at desc limit 1;

    if conversation_id is not null then
      mode_label:=case when new.mode='remote' then 'Remote' else 'fysisk' end;
      insert into public.chat_messages(conversation_id,sender_id,body)
      values(
        conversation_id,
        new.created_by,
        'Din Top har lavet et regelsæt, der kræver din opmærksomhed. Se mere under Regelsæt ('||mode_label||'). Du kan gennemgå og acceptere eller afslå forslaget.'
      );
    end if;
  end if;
  return new;
end;
$$;

revoke all on function public.notify_ruleset_proposal_in_chat() from public,anon,authenticated;

comment on function public.notify_ruleset_proposal_in_chat() is
  'Notifies the ruleset recipient in their relationship chat when a new ruleset proposal is submitted.';

-- ===== supabase/migrations/20261209170000_connect_by_private_id.sql =====

-- A privately shared DOMINUS ID is a bearer invitation address. It may
-- create a Connect request even when the recipient opted out of public discovery.
-- Age assurance, active profile consent, sender visibility, and mutual blocks
-- remain mandatory.
create or replace function public.create_connect_invitation_by_public_id(
  target_public_id text,
  target_initiator_role text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  recipient_id uuid;
  recipient_role text;
  relationship_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_public_id is null or target_public_id !~ '^DOM-[0-9A-F]{32}$' then
    raise exception 'A valid, exact DOMINUS ID is required';
  end if;
  if target_initiator_role not in ('dominant','slave','undefined') then
    raise exception 'Invalid relationship role proposal';
  end if;
  if not public.is_age_verified(auth.uid())
     or not public.has_active_profile_consent(auth.uid())
     or not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_visible=true) then
    raise exception 'Your visible, age-verified profile and active consent are required';
  end if;

  select p.id into recipient_id
  from public.profiles p
  where p.public_id=target_public_id
    and p.id<>auth.uid();
  if not found
     or not public.is_age_verified(recipient_id)
     or not public.has_active_profile_consent(recipient_id) then
    raise exception 'The shared DOMINUS ID is invalid or its owner is not eligible';
  end if;

  if exists(
    select 1 from public.blocks b
    where (b.blocker_id=auth.uid() and b.blocked_id=recipient_id)
       or (b.blocker_id=recipient_id and b.blocked_id=auth.uid())
  ) then
    raise exception 'This profile is not available for Connect';
  end if;

  if exists(
    select 1 from public.relationships r
    where r.status in ('pending','counter_proposed','active','paused')
      and ((r.initiator_id=auth.uid() and r.invitee_id=recipient_id)
        or (r.initiator_id=recipient_id and r.invitee_id=auth.uid()))
  ) then
    raise exception 'A pending or active relationship already exists';
  end if;

  recipient_role:=case
    when target_initiator_role='dominant' then 'slave'
    when target_initiator_role='slave' then 'dominant'
    else 'undefined'
  end;

  insert into public.relationships(
    initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role
  ) values (
    auth.uid(),recipient_id,'pending',target_initiator_role,recipient_role
  ) returning id into relationship_id;

  return relationship_id;
end;
$$;

revoke all on function public.create_connect_invitation_by_public_id(text,text) from public,anon;
grant execute on function public.create_connect_invitation_by_public_id(text,text) to authenticated;

comment on function public.create_connect_invitation_by_public_id(text,text) is
  'Creates a Connect invitation using an exact privately shared DOMINUS ID, even when the recipient is hidden from public discovery, while preserving age, consent, visibility of the sender and block safeguards.';

-- ===== supabase/migrations/20261209180000_connect_private_id_hidden_sender.sql =====

-- A private ID is a two-way, explicitly shared invitation address.
-- Neither participant needs public discovery visibility; both must retain
-- age assurance and active profile consent, and mutual blocks still apply.
create or replace function public.create_connect_invitation_by_public_id(
  target_public_id text,
  target_initiator_role text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  recipient_id uuid;
  recipient_role text;
  relationship_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_public_id is null or target_public_id !~ '^DOM-[0-9A-F]{32}$' then
    raise exception 'A valid, exact DOMINUS ID is required';
  end if;
  if target_initiator_role not in ('dominant','slave','undefined') then
    raise exception 'Invalid relationship role proposal';
  end if;
  if not public.is_age_verified(auth.uid())
     or not public.has_active_profile_consent(auth.uid()) then
    raise exception 'Your age verification and active profile consent are required';
  end if;

  select p.id into recipient_id
  from public.profiles p
  where p.public_id=target_public_id
    and p.id<>auth.uid();
  if not found
     or not public.is_age_verified(recipient_id)
     or not public.has_active_profile_consent(recipient_id) then
    raise exception 'The shared DOMINUS ID is invalid or its owner is not eligible';
  end if;

  if exists(
    select 1 from public.blocks b
    where (b.blocker_id=auth.uid() and b.blocked_id=recipient_id)
       or (b.blocker_id=recipient_id and b.blocked_id=auth.uid())
  ) then
    raise exception 'This profile is not available for Connect';
  end if;

  if exists(
    select 1 from public.relationships r
    where r.status in ('pending','counter_proposed','active','paused')
      and ((r.initiator_id=auth.uid() and r.invitee_id=recipient_id)
        or (r.initiator_id=recipient_id and r.invitee_id=auth.uid()))
  ) then
    raise exception 'A pending or active relationship already exists';
  end if;

  recipient_role:=case
    when target_initiator_role='dominant' then 'slave'
    when target_initiator_role='slave' then 'dominant'
    else 'undefined'
  end;

  insert into public.relationships(
    initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role
  ) values (
    auth.uid(),recipient_id,'pending',target_initiator_role,recipient_role
  ) returning id into relationship_id;

  return relationship_id;
end;
$$;

revoke all on function public.create_connect_invitation_by_public_id(text,text) from public,anon;
grant execute on function public.create_connect_invitation_by_public_id(text,text) to authenticated;

comment on function public.create_connect_invitation_by_public_id(text,text) is
  'Creates a Connect invitation through an exact privately shared DOMINUS ID even when both participants are hidden from public discovery, while requiring age assurance, active profile consent and no mutual block.';

-- ===== supabase/migrations/20261209190000_slave_roulette_access_policy.sql =====

-- A Sub/Slave does not have access to the Roulette feature in a
-- relationship with an assigned submissive role. Approved tasks are delivered
-- as messages in the relationship chat. Undefined relationships remain equal:
-- both participants can read and use their shared Roulette rounds.
drop policy if exists "participants read shared or own private roulette sessions"
  on public.roulette_sessions;
drop policy if exists "top and undefined participants read roulette sessions"
  on public.roulette_sessions;

create policy "top and undefined participants read roulette sessions"
on public.roulette_sessions
for select
to authenticated
using (
  is_relationship_participant(relationship_id)
  and exists (
    select 1
    from public.relationships r
    where r.id = roulette_sessions.relationship_id
      and (
        (r.initiator_id = (select auth.uid())
          and coalesce(r.initiator_relation_role,'undefined') not in ('sub','slave'))
        or
        (r.invitee_id = (select auth.uid())
          and coalesce(r.invitee_relation_role,'undefined') not in ('sub','slave'))
      )
      and (
        roulette_sessions.created_by = (select auth.uid())
        or roulette_sessions.display_mode = 'shared'
      )
  )
);

comment on policy "top and undefined participants read roulette sessions" on public.roulette_sessions is
  'Only the Dominant/Top or either participant in an undefined relationship can read Roulette rows. Sub/Slave receives approved tasks through chat and cannot access Roulette.';

-- ===== supabase/migrations/20261209200000_chat_roulette_task_status_rpc.sql =====

-- Chat needs a narrow, relationship-scoped view of Roulette task status.
-- Sub/Slave participants must not read Roulette tables directly; this RPC only
-- returns status for task rows already delivered to their own active chat.
create or replace function public.get_my_roulette_task_states(
  target_conversation_id uuid,
  target_session_ids uuid[]
)
returns table(
  id uuid,
  status text,
  task_sent_at timestamptz,
  relationship_id uuid
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_session_ids is null or cardinality(target_session_ids)>50 then
    raise exception 'Invalid task list';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.id=target_conversation_id
    and c.status='active'
    and auth.uid() in (c.requester_id,c.recipient_id)
  for share;

  if not found then raise exception 'An active participant chat is required'; end if;

  if not exists(
    select 1 from public.relationships r
    where r.id=conversation_row.relationship_id
      and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and public.can_chat_with(
        case when auth.uid()=conversation_row.requester_id
          then conversation_row.recipient_id else conversation_row.requester_id end
      )
  ) then
    raise exception 'An active, eligible relationship is required';
  end if;

  return query
  select s.id,s.status,s.task_sent_at,s.relationship_id
  from public.roulette_sessions s
  where s.relationship_id=conversation_row.relationship_id
    and s.id=any(target_session_ids)
    and s.task_sent_at is not null
    and exists(
      select 1 from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.roulette_session_id=s.id
    );
end;
$$;

revoke all on function public.get_my_roulette_task_states(uuid,uuid[]) from public,anon;
grant execute on function public.get_my_roulette_task_states(uuid,uuid[]) to authenticated;

comment on function public.get_my_roulette_task_states(uuid,uuid[]) is
  'Returns only the status of approved Roulette tasks already linked to messages in the caller active relationship chat. It does not grant access to Roulette sessions or the Roulette feature.';

-- ===== supabase/migrations/20261209210000_chat_pending_roulette_result.sql =====

-- Sub/Slave users do not open Roulette, but they can see the result
-- drawn by their Dominant in the relationship chat while it awaits approval.
-- This narrow RPC exposes only an unapproved shared result for the caller's
-- active relationship; it grants no access to the Roulette table or controls.
create or replace function public.get_my_pending_roulette_tasks(
  target_relationship_id uuid
)
returns table(
  id uuid,
  title text,
  description text,
  completion_criteria text,
  duration_minutes integer,
  interaction_mode text,
  task_options jsonb,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  conversation_row public.chat_conversations%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into rel
  from public.relationships r
  where r.id=target_relationship_id
    and r.status='active'
    and auth.uid() in (r.initiator_id,r.invitee_id)
  for share;
  if not found then raise exception 'An active relationship is required'; end if;

  if not (
    (rel.initiator_id=auth.uid() and rel.initiator_relation_role in ('sub','slave'))
    or (rel.invitee_id=auth.uid() and rel.invitee_relation_role in ('sub','slave'))
  ) then
    raise exception 'Only the Sub/Slave participant can view pending tasks here';
  end if;

  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Current age assurance is required';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.relationship_id=target_relationship_id
    and c.status='active'
    and auth.uid() in (c.requester_id,c.recipient_id)
  order by c.created_at desc
  limit 1;
  if not found or not public.can_chat_with(
    case when auth.uid()=conversation_row.requester_id
      then conversation_row.recipient_id else conversation_row.requester_id end
  ) then
    raise exception 'An active eligible relationship chat is required';
  end if;

  return query
  select s.id,s.title,s.description,s.completion_criteria,s.duration_minutes,
         s.interaction_mode,s.task_options,s.created_at
  from public.roulette_sessions s
  where s.relationship_id=target_relationship_id
    and s.display_mode='shared'
    and s.status='revealed'
    and s.task_sent_at is null
    and s.dominant_approved_at is null
    and s.created_by=case when rel.initiator_relation_role='dominant'
      then rel.initiator_id else rel.invitee_id end
  order by s.created_at desc
  limit 1;
end;
$$;

revoke all on function public.get_my_pending_roulette_tasks(uuid) from public,anon;
grant execute on function public.get_my_pending_roulette_tasks(uuid) to authenticated;

comment on function public.get_my_pending_roulette_tasks(uuid) is
  'Lets the Sub/Slave see the latest Dominant-drawn result in chat while it awaits approval, without granting Roulette feature or table access. No task can be accepted before the Dominant sends it.';

-- ===== supabase/migrations/20261209220000_roulette_private_delivery_and_undefined_permissions.sql =====

-- Private Roulette delivery and symmetric permissions while a relationship is undecided.
alter table public.roulette_sessions
  add column if not exists delivery_mode text not null default 'chat',
  add column if not exists local_approved_at timestamptz;

alter table public.roulette_sessions
  drop constraint if exists roulette_sessions_delivery_mode_check;
alter table public.roulette_sessions
  add constraint roulette_sessions_delivery_mode_check
  check (delivery_mode in ('local','chat'));

-- Preserve only rounds that were actually delivered to chat. Every
-- undelivered result remains creator-private, regardless of its legacy status.
update public.roulette_sessions
set delivery_mode = case when task_sent_at is not null then 'chat' else 'local' end;

-- Legacy shared rounds that were still waiting for both participants have no
-- generated result to approve. Cancel them instead of leaving an unfinishable
-- local round behind after the new private-delivery rules take effect.
update public.roulette_sessions
set status='cancelled',resolved_at=coalesce(resolved_at,now())
where status='waiting' and delivery_mode='local' and task_sent_at is null;

create or replace function public.create_dominant_roulette_session(
  target_relationship_id uuid,
  target_category text,
  target_mode text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  caller_relation_role text;
  other_relation_role text;
  undecided boolean;
  chosen public.roulette_activity_pool%rowtype;
  new_session_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise')
     or target_mode not in ('remote','in_person') then
    raise exception 'Invalid Roulette category or context';
  end if;

  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;

  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;

  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  other_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.invitee_relation_role,'undefined')
    else coalesce(rel.initiator_relation_role,'undefined') end;
  undecided := coalesce(rel.initiator_relation_role,'undefined') = 'undefined'
    and coalesce(rel.invitee_relation_role,'undefined') = 'undefined';

  if not (undecided or (caller_relation_role = 'dominant'
      and other_relation_role in ('sub','slave'))) then
    raise exception 'Roulette is available to both participants while undecided, or to the assigned Top';
  end if;

  select * into chosen from public.roulette_activity_pool p
  where p.category = target_category and p.active = true
    and p.mode in (target_mode,'hybrid')
  order by random() limit 1;
  if not found then
    raise exception 'No Roulette activities available for this category and context';
  end if;

  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,
    duration_minutes,intensity,mode,completion_criteria,revealed_at,resolved_at,
    interaction_mode,display_mode,delivery_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,
    chosen.title,chosen.description,chosen.duration_minutes,chosen.intensity,
    chosen.mode,chosen.completion_criteria,now(),null,target_mode,'shared','local'
  ) returning id into new_session_id;

  return new_session_id;
end;
$$;

create or replace function public.approve_roulette_local_task(target_session_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  caller_role text;
  other_role text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.created_by <> auth.uid() or s.status <> 'revealed'
     or s.delivery_mode <> 'local' or s.task_sent_at is not null
     or s.interaction_mode <> 'in_person' or s.display_mode<>'shared' then
    raise exception 'Only the creator can approve an unsent local physical task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status <> 'active'
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  caller_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  other_role := case when auth.uid()=r.initiator_id
    then coalesce(r.invitee_relation_role,'undefined')
    else coalesce(r.initiator_relation_role,'undefined') end;

  if not (
    (coalesce(r.initiator_relation_role,'undefined')='undefined'
      and coalesce(r.invitee_relation_role,'undefined')='undefined')
    or (caller_role='dominant' and other_role in ('sub','slave'))
  ) then
    raise exception 'Only an equal undecided participant or the assigned Top may approve this task';
  end if;

  update public.roulette_sessions
  set local_approved_at=coalesce(local_approved_at,now())
  where id=target_session_id
  returning local_approved_at into s.local_approved_at;
  return s.local_approved_at;
end;
$$;

create or replace function public.approve_roulette_and_send_task(target_session_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  c public.chat_conversations%rowtype;
  caller_role text;
  other_role text;
  message_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.status <> 'revealed' or s.created_by <> auth.uid()
     or s.task_sent_at is not null or s.delivery_mode not in ('local','chat') or s.display_mode<>'shared' then
    raise exception 'Only the creator can explicitly send an unsent revealed task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status <> 'active'
     or auth.uid() not in (r.initiator_id,r.invitee_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  caller_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  other_role := case when auth.uid()=r.initiator_id
    then coalesce(r.invitee_relation_role,'undefined')
    else coalesce(r.initiator_relation_role,'undefined') end;

  if not (
    (coalesce(r.initiator_relation_role,'undefined')='undefined'
      and coalesce(r.invitee_relation_role,'undefined')='undefined')
    or (caller_role='dominant' and other_role in ('sub','slave'))
  ) then
    raise exception 'Only an equal undecided participant or the assigned Top may send this task';
  end if;

  select * into c from public.chat_conversations
  where relationship_id=s.relationship_id and status='active'
    and (requester_id=auth.uid() or recipient_id=auth.uid())
  order by created_at desc limit 1 for update;
  if not found then raise exception 'An active chat must be opened before sending a Roulette task'; end if;

  insert into public.chat_messages(conversation_id,sender_id,body,roulette_session_id)
  values (
    c.id,auth.uid(),
    'Roulette-opgave: ' || coalesce(s.title,'Aktivitet') || E'\n\n' ||
    coalesce(s.description,'') || E'\n\n' ||
    'Afslutningskriterium: ' || coalesce(s.completion_criteria,'Følg den aftalte opgave.') ||
    E'\n\n' || 'Varighed: ' || coalesce(s.duration_minutes::text,'Ikke angivet') || ' minutter.' ||
    case when nullif(s.task_options->>'clothing','') is not null
      then E'\nPåklædning: ' || (s.task_options->>'clothing') else '' end ||
    case when nullif(s.task_options->>'equipment','') is not null
      then E'\nRemedier: ' || (s.task_options->>'equipment') else '' end ||
    case when nullif(s.task_options->>'timeframe','') is not null
      then E'\nTidshorisont: ' || (s.task_options->>'timeframe') else '' end,
    s.id
  ) returning id into message_id;

  update public.roulette_sessions
  set delivery_mode='chat',dominant_approved_at=now(),task_sent_at=now()
  where id=target_session_id;

  return message_id;
end;
$$;

create or replace function public.update_dominant_roulette_options(
  target_session_id uuid,
  target_options jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  caller_role text;
  other_role text;
  normalized jsonb;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if coalesce(jsonb_typeof(target_options),'') <> 'object'
     or (target_options - array['clothing','equipment','timeframe']) <> '{}'::jsonb
     or coalesce(length(target_options->>'clothing'),0)>200
     or coalesce(length(target_options->>'equipment'),0)>200
     or coalesce(length(target_options->>'timeframe'),0)>40 then
    raise exception 'Invalid Roulette options';
  end if;

  normalized := jsonb_strip_nulls(jsonb_build_object(
    'clothing',nullif(btrim(target_options->>'clothing'),''),
    'equipment',nullif(btrim(target_options->>'equipment'),''),
    'timeframe',nullif(btrim(target_options->>'timeframe'),'')
  ));

  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.created_by<>auth.uid() or s.status<>'revealed'
     or s.task_sent_at is not null or s.delivery_mode not in ('local','chat') or s.display_mode<>'shared' then
    raise exception 'Only the creator may adjust an unsent Roulette task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status<>'active'
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  caller_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  other_role := case when auth.uid()=r.initiator_id
    then coalesce(r.invitee_relation_role,'undefined')
    else coalesce(r.initiator_relation_role,'undefined') end;

  if not (
    (coalesce(r.initiator_relation_role,'undefined')='undefined'
      and coalesce(r.invitee_relation_role,'undefined')='undefined')
    or (caller_role='dominant' and other_role in ('sub','slave'))
  ) then
    raise exception 'Only an equal undecided participant or the assigned Top may adjust this task';
  end if;

  update public.roulette_sessions set task_options=normalized where id=target_session_id;
  return normalized;
end;
$$;

-- An unapproved result is never exposed through the chat-side helper.
create or replace function public.get_my_pending_roulette_tasks(target_relationship_id uuid)
returns table(
  id uuid,title text,description text,completion_criteria text,
  duration_minutes integer,interaction_mode text,task_options jsonb,created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not public.is_relationship_participant(target_relationship_id) then
    raise exception 'Relationship participant required';
  end if;
  return;
end;
$$;

-- Local results are visible only to their creator. Chat-delivered results are
-- visible to Top/undecided participants; assigned Sub/Slave sees the chat message.
drop policy if exists "top and undefined participants read roulette sessions" on public.roulette_sessions;
drop policy if exists "participants read shared or own private roulette sessions" on public.roulette_sessions;
create policy "participants read delivered or own local roulette sessions"
on public.roulette_sessions
for select to authenticated
using (
  public.is_relationship_participant(relationship_id)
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

-- Central role predicate: both participants are full Roulette managers while
-- the relationship is genuinely undecided; otherwise only the assigned Top.
create or replace function public.can_manage_roulette_relationship(target_relationship_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.relationships r
    where r.id=target_relationship_id
      and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and (
        (coalesce(r.initiator_relation_role,'undefined')='undefined'
          and coalesce(r.invitee_relation_role,'undefined')='undefined')
        or (r.initiator_id=auth.uid()
          and coalesce(r.initiator_relation_role,'undefined')='dominant'
          and coalesce(r.invitee_relation_role,'undefined') in ('sub','slave'))
        or (r.invitee_id=auth.uid()
          and coalesce(r.invitee_relation_role,'undefined')='dominant'
          and coalesce(r.initiator_relation_role,'undefined') in ('sub','slave'))
      )
  );
$$;
revoke all on function public.can_manage_roulette_relationship(uuid) from public,anon;
grant execute on function public.can_manage_roulette_relationship(uuid) to authenticated;


-- SECURITY DEFINER RPCs must enforce the same local-only boundary themselves.
create or replace function public.get_my_roulette_state(target_session_id uuid)
returns table(is_ready boolean,my_decision text)
language plpgsql
security definer
set search_path = ''
as $$
declare s public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id for share;
  if not found or not public.is_relationship_participant(s.relationship_id)
     or (s.delivery_mode='local' and s.created_by<>auth.uid())
     or (s.display_mode='top_only' and s.created_by<>auth.uid())
     or not public.can_manage_roulette_relationship(s.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  return query select
    exists(select 1 from public.roulette_ready rr where rr.session_id=target_session_id and rr.user_id=auth.uid()),
    (select rp.decision from public.roulette_responses rp where rp.session_id=target_session_id and rp.user_id=auth.uid());
end;
$$;

create or replace function public.cancel_roulette_session(target_session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare s public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or not public.is_relationship_participant(s.relationship_id)
     or (s.delivery_mode='local' and s.created_by<>auth.uid())
     or (s.display_mode='top_only' and s.created_by<>auth.uid())
     or not public.can_manage_roulette_relationship(s.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if s.status not in ('waiting','revealed') then return false; end if;
  update public.roulette_sessions set status='cancelled',resolved_at=now() where id=target_session_id;
  return true;
end;
$$;

revoke all on function public.approve_roulette_local_task(uuid) from public,anon;
revoke all on function public.approve_roulette_and_send_task(uuid) from public,anon;
revoke all on function public.get_my_pending_roulette_tasks(uuid) from public,anon;
grant execute on function public.approve_roulette_local_task(uuid) to authenticated;
grant execute on function public.approve_roulette_and_send_task(uuid) to authenticated;
grant execute on function public.get_my_pending_roulette_tasks(uuid) to authenticated;

comment on column public.roulette_sessions.delivery_mode is
  'local keeps the result creator-private; chat is set only by the explicit send-to-chat approval RPC.';


-- In an undecided relationship, the recipient may accept or decline a task
-- delivered to chat. Once roles are fixed, only the assigned Sub/Slave responds.
create or replace function public.respond_to_dominant_roulette_task(
  target_session_id uuid,
  target_decision text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  recipient_role text;
  creator_role text;
  undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid task response'; end if;

  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.status<>'revealed' or s.delivery_mode<>'chat'
     or s.task_sent_at is null or s.created_by=auth.uid() then
    raise exception 'No delivered task is awaiting your response';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status<>'active'
     or auth.uid() not in (r.initiator_id,r.invitee_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'The relationship is no longer active';
  end if;

  undecided := coalesce(r.initiator_relation_role,'undefined')='undefined'
    and coalesce(r.invitee_relation_role,'undefined')='undefined';
  recipient_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  creator_role := case when s.created_by=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;

  if not (
    (undecided)
    or (creator_role='dominant' and recipient_role in ('sub','slave'))
  ) then
    raise exception 'Only the task recipient may respond';
  end if;

  update public.roulette_sessions set status=target_decision,resolved_at=now()
  where id=target_session_id;

  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision)
  on conflict (session_id,user_id) do update
    set decision=excluded.decision,responded_at=now();

  return target_decision;
end;
$$;

revoke all on function public.respond_to_dominant_roulette_task(uuid,text) from public,anon;
grant execute on function public.respond_to_dominant_roulette_task(uuid,text) to authenticated;


-- The legacy readiness/response APIs are also role-gated. Sub/Slave task
-- responses in the new flow happen in chat through respond_to_dominant_roulette_task.
create or replace function public.mark_roulette_ready(target_session_id uuid)
returns table(session_status text,activity_title text,activity_description text,activity_duration integer,activity_intensity text,activity_mode text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  ready_count integer;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or session_row.display_mode<>'shared' or session_row.delivery_mode<>'chat'
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
  end if;
  select * into relationship_row from public.relationships r
  where r.id=session_row.relationship_id for update;
  if not found or relationship_row.status<>'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  if session_row.status<>'waiting' then
    return query select session_row.status,
      case when session_row.status in ('revealed','accepted','declined') then session_row.title else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.description else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.duration_minutes else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.intensity else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.mode else null end;
    return;
  end if;
  insert into public.roulette_ready(session_id,user_id)
  values(target_session_id,auth.uid()) on conflict do nothing;
  select count(*) into ready_count from public.roulette_ready rr where rr.session_id=target_session_id;
  if ready_count=2 then
    select * into chosen from public.roulette_activity_pool p
    where p.category=session_row.category and p.active=true
      and p.mode in (session_row.interaction_mode,'hybrid')
    order by random() limit 1;
    if not found then raise exception 'No active Roulette activities for this category and context'; end if;
    update public.roulette_sessions s set
      status='revealed',activity_id=chosen.id,title=chosen.title,description=chosen.description,
      duration_minutes=chosen.duration_minutes,intensity=chosen.intensity,mode=chosen.mode,
      completion_criteria=chosen.completion_criteria,revealed_at=now()
    where s.id=target_session_id returning * into session_row;
  end if;
  return query select session_row.status,
    case when session_row.status='revealed' then session_row.title else null end,
    case when session_row.status='revealed' then session_row.description else null end,
    case when session_row.status='revealed' then session_row.duration_minutes else null end,
    case when session_row.status='revealed' then session_row.intensity else null end,
    case when session_row.status='revealed' then session_row.mode else null end;
end;
$$;

create or replace function public.respond_roulette(target_session_id uuid,target_decision text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  accepted_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid response'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or session_row.display_mode<>'shared'
     or session_row.delivery_mode<>'chat'
     or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
  end if;
  if session_row.status<>'revealed' then raise exception 'Roulette result is not awaiting a response'; end if;
  select * into relationship_row from public.relationships r
  where r.id=session_row.relationship_id for update;
  if not found or relationship_row.status<>'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision);
  if target_decision='declined' then
    update public.roulette_sessions set status='declined',resolved_at=now() where id=target_session_id;
    return 'declined';
  end if;
  select count(*) into accepted_count from public.roulette_responses rr
  where rr.session_id=target_session_id and rr.decision='accepted';
  if accepted_count=2 then
    update public.roulette_sessions set status='accepted',resolved_at=now() where id=target_session_id;
    return 'accepted';
  end if;
  return 'awaiting_other';
end;
$$;

create or replace function public.create_top_only_roulette_session(target_relationship_id uuid,target_category text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  new_session_id uuid;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise') then
    raise exception 'Invalid Roulette category';
  end if;
  select * into rel from public.relationships r where r.id=target_relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then
    raise exception 'An active, eligible relationship is required';
  end if;
  if not public.can_manage_roulette_relationship(target_relationship_id) then
    raise exception 'Only the assigned Top or an undecided participant may start private top-only Roulette';
  end if;
  select * into chosen from public.roulette_activity_pool p
  where p.category=target_category and p.active=true and p.mode in ('in_person','hybrid')
  order by random() limit 1;
  if not found then raise exception 'No physical Roulette activities in this category'; end if;
  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,duration_minutes,
    intensity,mode,completion_criteria,revealed_at,resolved_at,interaction_mode,display_mode,delivery_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,chosen.title,chosen.description,
    chosen.duration_minutes,chosen.intensity,chosen.mode,chosen.completion_criteria,now(),null,
    'in_person','top_only','local'
  ) returning id into new_session_id;
  return new_session_id;
end;
$$;

create or replace function public.confirm_top_only_roulette_session(target_session_id uuid,target_decision text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid decision'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or session_row.created_by<>auth.uid()
     or session_row.display_mode<>'top_only' or session_row.interaction_mode<>'in_person'
     or session_row.status<>'revealed' then
    raise exception 'Private physical Roulette result not found';
  end if;
  select * into rel from public.relationships r where r.id=session_row.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id)
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'An active, eligible relationship is required';
  end if;
  update public.roulette_sessions
  set status=target_decision,
      resolved_at=case when target_decision='declined' then now() else null end,
      top_only_confirmed_by=case when target_decision='accepted' then auth.uid() else null end,
      top_only_confirmed_at=case when target_decision='accepted' then now() else null end
  where id=target_session_id;
  return target_decision;
end;
$$;

comment on function public.can_manage_roulette_relationship(uuid) is
  'True only for either participant in a genuinely undecided relationship, or the assigned Dominant in a fixed Top/Sub or Top/Slave relationship.';

-- If an undecided participant created a private round and later accepts the
-- Sub/Slave role, that round must not become an invisible, permanently open
-- session. Cancel only their still-undelivered rounds when role permissions
-- become fixed; already-sent chat tasks remain in the conversation.
create or replace function public.cancel_private_roulette_when_creator_loses_access()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.initiator_relation_role is distinct from old.initiator_relation_role
     or new.invitee_relation_role is distinct from old.invitee_relation_role then
    update public.roulette_sessions s
    set status='cancelled',resolved_at=coalesce(s.resolved_at,now())
    where s.relationship_id=new.id
      and s.status in ('waiting','revealed')
      and s.delivery_mode='local'
      and s.task_sent_at is null
      and (
        (s.created_by=new.initiator_id and coalesce(new.initiator_relation_role,'undefined') in ('sub','slave'))
        or
        (s.created_by=new.invitee_id and coalesce(new.invitee_relation_role,'undefined') in ('sub','slave'))
      );
  end if;
  return new;
end;
$function$;

drop trigger if exists cancel_private_roulette_when_creator_loses_access on public.relationships;
create trigger cancel_private_roulette_when_creator_loses_access
after update of initiator_relation_role,invitee_relation_role on public.relationships
for each row execute function public.cancel_private_roulette_when_creator_loses_access();

revoke all on function public.cancel_private_roulette_when_creator_loses_access() from public,anon;


-- Save the creator's prerequisites atomically with the private spin, before the
-- generated activity can be displayed. The creator may still edit them later.
create or replace function public.create_dominant_roulette_session_with_options(
  target_relationship_id uuid,
  target_category text,
  target_mode text,
  target_options jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  normalized jsonb;
  new_session_id uuid;
begin
  if jsonb_typeof(target_options) <> 'object'
     or (target_options - array['clothing','equipment','timeframe']) <> '{}'::jsonb
     or coalesce(length(target_options->>'clothing'),0)>200
     or coalesce(length(target_options->>'equipment'),0)>200
     or coalesce(length(target_options->>'timeframe'),0)>40 then
    raise exception 'Invalid Roulette options';
  end if;

  normalized := jsonb_strip_nulls(jsonb_build_object(
    'clothing',nullif(btrim(target_options->>'clothing'),''),
    'equipment',nullif(btrim(target_options->>'equipment'),''),
    'timeframe',nullif(btrim(target_options->>'timeframe'),'')
  ));

  new_session_id := public.create_dominant_roulette_session(
    target_relationship_id,target_category,target_mode
  );
  update public.roulette_sessions
  set task_options=normalized
  where id=new_session_id and created_by=auth.uid();

  return new_session_id;
end;
$$;
revoke all on function public.create_dominant_roulette_session_with_options(uuid,text,text,jsonb) from public,anon;
grant execute on function public.create_dominant_roulette_session_with_options(uuid,text,text,jsonb) to authenticated;

-- ===== supabase/migrations/20261209230000_roulette_chat_only_entry_and_privacy.sql =====

-- Finalize the chat-only entry point and remove the legacy pre-approval task leak.
-- New sessions must be private unless the creator explicitly sends them to chat.
alter table public.roulette_sessions
  alter column delivery_mode set default 'local';

-- The approved chat delivery RPC locks the session and checks task_sent_at.
-- This index is the final database-level guarantee against duplicate task messages.
create unique index if not exists chat_messages_one_roulette_delivery_idx
  on public.chat_messages(roulette_session_id)
  where roulette_session_id is not null;

-- The former pending-result RPC exposed an unapproved task to the other participant.
-- The new flow reveals task content only through an explicitly created chat message.
revoke all on function public.get_my_pending_roulette_tasks(uuid)
  from public, anon, authenticated;

-- Disable the former shared-round creator. All new rounds must use the
-- private-by-default creator and explicit delivery flow above.
revoke all on function public.create_roulette_session(uuid,text,text)
  from public, anon, authenticated;

-- Roulette can only be initiated from an active relationship chat. The browser
-- exposes the button only in the eligible participant's chat profile; this
-- database check prevents direct RPC calls from bypassing that placement rule.
create or replace function public.create_dominant_roulette_session(
  target_relationship_id uuid,
  target_category text,
  target_mode text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  caller_relation_role text;
  other_relation_role text;
  undecided boolean;
  chosen public.roulette_activity_pool%rowtype;
  new_session_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise')
     or target_mode not in ('remote','in_person') then
    raise exception 'Invalid Roulette category or context';
  end if;

  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;

  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  if not exists (
    select 1 from public.chat_conversations c
    where c.relationship_id=target_relationship_id
      and c.status='active'
      and auth.uid() in (c.requester_id,c.recipient_id)
  ) then
    raise exception 'Open the active relationship chat before using Roulette';
  end if;

  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  other_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.invitee_relation_role,'undefined')
    else coalesce(rel.initiator_relation_role,'undefined') end;
  undecided := coalesce(rel.initiator_relation_role,'undefined') = 'undefined'
    and coalesce(rel.invitee_relation_role,'undefined') = 'undefined';

  if not (undecided or (caller_relation_role = 'dominant'
      and other_relation_role in ('sub','slave'))) then
    raise exception 'Roulette is available to both participants while undecided, or to the assigned Top';
  end if;

  select * into chosen from public.roulette_activity_pool p
  where p.category = target_category and p.active = true
    and p.mode in (target_mode,'hybrid')
  order by random() limit 1;
  if not found then
    raise exception 'No Roulette activities available for this category and context';
  end if;

  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,
    duration_minutes,intensity,mode,completion_criteria,revealed_at,resolved_at,
    interaction_mode,display_mode,delivery_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,
    chosen.title,chosen.description,chosen.duration_minutes,chosen.intensity,
    chosen.mode,chosen.completion_criteria,now(),null,target_mode,'shared','local'
  ) returning id into new_session_id;

  return new_session_id;
end;
$$;

revoke all on function public.create_dominant_roulette_session(uuid,text,text) from public,anon;
grant execute on function public.create_dominant_roulette_session(uuid,text,text) to authenticated;

-- ===== supabase/migrations/20261210090000_relationship_role_change_approval.sql =====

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

-- ===== supabase/migrations/20261210100000_in_app_notifications.sql =====

-- In-app notifications are metadata only. Sensitive payloads (especially local
-- Roulette rounds) never enter this table.
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid not null references auth.users(id) on delete cascade,
  actor_id uuid references auth.users(id) on delete set null,
  relationship_id uuid references public.relationships(id) on delete cascade,
  conversation_id uuid references public.chat_conversations(id) on delete cascade,
  event_type text not null check (event_type in (
    'connect_interest','connect_request','connect_counterproposal','connect_response',
    'role_change','role_change_response','ruleset_request','ruleset_request_response','ruleset_proposal','ruleset_change_request','ruleset_response','roulette_task','roulette_task_response','safety_signal'
  )),
  title text not null check (length(title) between 1 and 100),
  body text not null check (length(body) between 1 and 240),
  target_tab text not null check (target_tab in ('connect','dynamic')),
  source_table text,
  source_id uuid,
  event_key text not null unique,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  constraint notifications_not_self check (actor_id is null or actor_id<>recipient_id)
);

create index if not exists notifications_recipient_unread_created_idx
  on public.notifications(recipient_id,created_at desc)
  where read_at is null;
create index if not exists notifications_recipient_created_idx
  on public.notifications(recipient_id,created_at desc);

alter table public.notifications enable row level security;
drop policy if exists notifications_read_own on public.notifications;
create policy notifications_read_own on public.notifications
  for select to authenticated
  using (recipient_id=(select auth.uid()));
drop policy if exists notifications_update_own_read_state on public.notifications;
create policy notifications_update_own_read_state on public.notifications
  for update to authenticated
  using (recipient_id=(select auth.uid()))
  with check (recipient_id=(select auth.uid()));

revoke all on public.notifications from public,anon,authenticated;
grant select on public.notifications to authenticated;
grant update (read_at) on public.notifications to authenticated;

create or replace function public.guard_notification_read_state()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op='DELETE' then
    raise exception 'Notifications cannot be deleted by clients';
  end if;
  if tg_op='UPDATE' then
    if old.recipient_id is distinct from auth.uid()
       or new.id is distinct from old.id
       or new.recipient_id is distinct from old.recipient_id
       or new.actor_id is distinct from old.actor_id
       or new.relationship_id is distinct from old.relationship_id
       or new.conversation_id is distinct from old.conversation_id
       or new.event_type is distinct from old.event_type
       or new.title is distinct from old.title
       or new.body is distinct from old.body
       or new.target_tab is distinct from old.target_tab
       or new.source_table is distinct from old.source_table
       or new.source_id is distinct from old.source_id
       or new.event_key is distinct from old.event_key
       or new.created_at is distinct from old.created_at then
      raise exception 'Only the recipient may update their notification read state';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists notifications_read_state_guard on public.notifications;
create trigger notifications_read_state_guard
before update or delete on public.notifications
for each row execute function public.guard_notification_read_state();
revoke all on function public.guard_notification_read_state() from public,anon,authenticated;

create or replace function public.enqueue_notification(
  target_recipient_id uuid,
  target_actor_id uuid,
  target_relationship_id uuid,
  target_conversation_id uuid,
  target_event_type text,
  target_title text,
  target_body text,
  target_tab text,
  target_source_table text,
  target_source_id uuid,
  target_event_key text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if target_recipient_id is null or target_recipient_id=target_actor_id
     or target_event_type not in (
       'connect_interest','connect_request','connect_counterproposal','connect_response',
       'role_change','role_change_response','ruleset_request','ruleset_request_response','ruleset_proposal','ruleset_change_request','ruleset_response','roulette_task','roulette_task_response','safety_signal'
     )
     or target_tab not in ('connect','dynamic')
     or target_event_key is null then
    return;
  end if;
  insert into public.notifications(
    recipient_id,actor_id,relationship_id,conversation_id,event_type,
    title,body,target_tab,source_table,source_id,event_key
  ) values (
    target_recipient_id,target_actor_id,target_relationship_id,target_conversation_id,
    target_event_type,target_title,target_body,target_tab,target_source_table,
    target_source_id,target_event_key
  ) on conflict(event_key) do nothing;
end;
$$;
revoke all on function public.enqueue_notification(uuid,uuid,uuid,uuid,text,text,text,text,text,uuid,text)
  from public,anon,authenticated;

-- A new incoming interest is an invitation to review the Connect profile,
-- not consent to a relationship or chat.
create or replace function public.notify_connect_interest()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.enqueue_notification(
    new.recipient_id,new.sender_id,null,null,'connect_interest',
    'Ny Connect-interesse',
    'En person har vist interesse. Åbn Connect for at se dine muligheder.',
    'connect','likes',null,
    'connect-interest:'||new.sender_id::text||':'||new.recipient_id::text
  );
  return new;
end;
$$;
drop trigger if exists notify_connect_interest on public.likes;
create trigger notify_connect_interest after insert on public.likes
for each row execute function public.notify_connect_interest();
revoke all on function public.notify_connect_interest() from public,anon,authenticated;

-- Relationship invitations and counterproposals are separate actionable events.
create or replace function public.notify_relationship_action()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  recipient uuid;
  actor uuid;
  event_key_value text;
begin
  if tg_op='INSERT' and new.status='pending' then
    perform public.enqueue_notification(
      new.invitee_id,new.initiator_id,new.id,null,'connect_request',
      'Ny Connect-anmodning',
      'Du har modtaget en relationsanmodning. Gennemgå den under Dynamic.',
      'dynamic','relationships',new.id,'connect-request:'||new.id::text
    );
  elsif tg_op='UPDATE' and old.status is distinct from new.status then
    if new.status='counter_proposed' then
      perform public.enqueue_notification(
        new.initiator_id,new.invitee_id,new.id,null,'connect_counterproposal',
        'Nyt rolleforslag',
        'Den anden part har foreslået en anden rollefordeling. Din godkendelse er nødvendig.',
        'dynamic','relationships',new.id,'connect-counterproposal:'||new.id::text
      );
    elsif new.status in ('active','declined')
       and old.status in ('pending','counter_proposed') then
      if old.status='pending' then
        recipient:=new.initiator_id;
        actor:=new.invitee_id;
      else
        recipient:=case when auth.uid()=new.initiator_id then new.invitee_id else new.initiator_id end;
        actor:=auth.uid();
      end if;
      event_key_value:='connect-response:'||new.id::text||':'||new.status;
      perform public.enqueue_notification(
        recipient,actor,new.id,null,'connect_response',
        case when new.status='active' then 'Connect-anmodning accepteret' else 'Connect-anmodning afslået' end,
        case when new.status='active'
          then 'Din relationsanmodning er accepteret. Åbn Dynamic for at se relationen.'
          else 'Din relationsanmodning er afslået. Du behøver ikke foretage dig mere.' end,
        'dynamic','relationships',new.id,event_key_value
      );
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.notify_relationship_action() from public,anon,authenticated;
drop trigger if exists notify_relationship_action on public.relationships;
create trigger notify_relationship_action
after insert or update of status on public.relationships
for each row execute function public.notify_relationship_action();


create or replace function public.notify_role_change_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  recipient uuid;
begin
  if tg_op='INSERT' and new.status='pending' then
    select case when new.requested_by=r.initiator_id then r.invitee_id else r.initiator_id end
      into recipient
    from public.relationships r where r.id=new.relationship_id;
    perform public.enqueue_notification(
      recipient,new.requested_by,new.relationship_id,null,'role_change',
      'Rolleforslag afventer dig',
      'Den anden part foreslår en ny rollefordeling. Intet ændres, før du godkender.',
      'dynamic','relationship_role_change_requests',new.id,'role-change:'||new.id::text
    );
  elsif tg_op='UPDATE' and old.status='pending' and new.status in ('approved','declined') then
    perform public.enqueue_notification(
      new.requested_by,new.responded_by,new.relationship_id,null,'role_change_response',
      case when new.status='approved' then 'Rolleforslaget er godkendt' else 'Rolleforslaget er afslået' end,
      case when new.status='approved'
        then 'Den anden part har godkendt den nye rollefordeling.'
        else 'Den anden part har afslået rolleforslaget. Den nuværende rollefordeling er uændret.' end,
      'dynamic','relationship_role_change_requests',new.id,
      'role-change-response:'||new.id::text||':'||new.status
    );
  end if;
  return new;
end;
$$;
drop trigger if exists notify_role_change_request on public.relationship_role_change_requests;
create trigger notify_role_change_request
after insert or update of status on public.relationship_role_change_requests
for each row execute function public.notify_role_change_request();
revoke all on function public.notify_role_change_request() from public,anon,authenticated;

create or replace function public.notify_ruleset_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op='INSERT' and new.status='pending' then
    perform public.enqueue_notification(
      new.requested_from,new.requested_by,new.relationship_id,null,'ruleset_request',
      'Regelsætanmodning',
      'Den anden part ønsker et regelsæt. Gennemgå anmodningen under Dynamic.',
      'dynamic','relationship_ruleset_requests',new.id,'ruleset-request:'||new.id::text
    );
  elsif tg_op='UPDATE' and old.status='pending' and new.status in ('accepted','declined') then
    perform public.enqueue_notification(
      new.requested_by,new.requested_from,new.relationship_id,null,'ruleset_request_response',
      case when new.status='accepted' then 'Regelsætanmodning accepteret' else 'Regelsætanmodning afslået' end,
      case when new.status='accepted'
        then 'Din anmodning er accepteret. I kan nu gennemgå et regelsæt under Dynamic.'
        else 'Din anmodning er afslået. Den nuværende aftale er uændret.' end,
      'dynamic','relationship_ruleset_requests',new.id,
      'ruleset-request-response:'||new.id::text||':'||new.status
    );
  end if;
  return new;
end;
$$;
drop trigger if exists notify_ruleset_request on public.relationship_ruleset_requests;
create trigger notify_ruleset_request
after insert or update of status on public.relationship_ruleset_requests
for each row execute function public.notify_ruleset_request();
revoke all on function public.notify_ruleset_request() from public,anon,authenticated;

create or replace function public.notify_ruleset_proposal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status='proposed' and (tg_op='INSERT' or old.status is distinct from 'proposed') then
    perform public.enqueue_notification(
      new.assigned_to,new.created_by,new.relationship_id,null,'ruleset_proposal',
      'Regelsæt kræver din opmærksomhed',
      'Den anden part har foreslået et regelsæt. Gennemgå det under Dynamic.',
      'dynamic','relationship_rulesets',new.id,
      'ruleset-proposal:'||new.id::text||':'||coalesce(new.proposed_at,new.updated_at,new.created_at)::text
    );
  elsif tg_op='UPDATE' and old.status='proposed' and new.status='changes_requested' then
    perform public.enqueue_notification(
      new.created_by,new.assigned_to,new.relationship_id,null,'ruleset_change_request',
      'Ændringer ønskes til regelsættet',
      'Modtageren ønsker ændringer, før regelsættet kan accepteres. Gennemgå det under Dynamic.',
      'dynamic','relationship_rulesets',new.id,
      'ruleset-changes:'||new.id::text||':'||coalesce(new.responded_at,new.updated_at)::text
    );
  elsif tg_op='UPDATE' and old.status='proposed' and new.status in ('accepted','declined') then
    perform public.enqueue_notification(
      new.created_by,new.assigned_to,new.relationship_id,null,'ruleset_response',
      case when new.status='accepted' then 'Regelsættet er accepteret' else 'Regelsættet er afslået' end,
      case when new.status='accepted'
        then 'Modtageren har accepteret regelsættet.'
        else 'Modtageren har afslået regelsættet. Tal sammen, hvis I ønsker at revidere det.' end,
      'dynamic','relationship_rulesets',new.id,
      'ruleset-response:'||new.id::text||':'||new.status
    );
  end if;
  return new;
end;
$$;
drop trigger if exists notify_ruleset_proposal_notification on public.relationship_rulesets;
create trigger notify_ruleset_proposal_notification
after insert or update of status on public.relationship_rulesets
for each row execute function public.notify_ruleset_proposal();
revoke all on function public.notify_ruleset_proposal() from public,anon,authenticated;

-- Only an explicitly delivered Roulette task has a chat message and therefore
-- produces a notification. Local/private rounds never touch this trigger.
create or replace function public.notify_roulette_task_delivery()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  task_message public.chat_messages%rowtype;
  conversation public.chat_conversations%rowtype;
  recipient uuid;
begin
  -- The send RPC inserts the message first, then flips delivery_mode and sets
  -- task_sent_at. Notify only after that explicit server-approved transition.
  if old.task_sent_at is not null or new.task_sent_at is null
     or new.delivery_mode<>'chat' then return new; end if;
  select * into task_message from public.chat_messages
    where roulette_session_id=new.id
    order by created_at desc limit 1;
  if not found or task_message.sender_id<>new.created_by then return new; end if;
  select * into conversation from public.chat_conversations
    where id=task_message.conversation_id
      and relationship_id=new.relationship_id
      and status='active';
  if not found or task_message.sender_id not in (conversation.requester_id,conversation.recipient_id) then return new; end if;
  recipient:=case when task_message.sender_id=conversation.requester_id
    then conversation.recipient_id else conversation.requester_id end;
  perform public.enqueue_notification(
    recipient,task_message.sender_id,conversation.relationship_id,conversation.id,
    'roulette_task','Ny Roulette-opgave',
    'Du har modtaget en Roulette-opgave. Gennemgå den i jeres chat; du kan acceptere eller afslå.',
    'connect','roulette_sessions',new.id,'roulette-task:'||new.id::text
  );
  return new;
end;
$$;
revoke all on function public.notify_roulette_task_delivery() from public,anon,authenticated;
drop trigger if exists notify_roulette_task_delivery on public.chat_messages;
drop trigger if exists notify_roulette_task_delivery on public.roulette_sessions;
create trigger notify_roulette_task_delivery
after update of task_sent_at on public.roulette_sessions
for each row execute function public.notify_roulette_task_delivery();


-- Realtime is used only for the recipient's own rows; RLS remains authoritative.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname='supabase_realtime' and schemaname='public' and tablename='notifications'
  ) then
    alter publication supabase_realtime add table public.notifications;
  end if;
end $$;

comment on table public.notifications is
  'Recipient-only in-app notification metadata. Never store private Roulette content or message bodies here.';


-- The assigned Top is notified when the recipient accepts or declines a task
-- that was explicitly delivered to chat. No local/private round is involved.
create or replace function public.notify_roulette_task_response()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  task_message public.chat_messages%rowtype;
begin
  if old.status is distinct from new.status
     and new.status in ('accepted','declined')
     and new.task_sent_at is not null then
    select * into task_message from public.chat_messages
      where roulette_session_id=new.id
      order by created_at desc limit 1;
    if found then
      perform public.enqueue_notification(
        new.created_by,
        case when task_message.sender_id=new.created_by then
          (select case when new.created_by=r.initiator_id then r.invitee_id else r.initiator_id end
           from public.relationships r where r.id=new.relationship_id)
        else task_message.sender_id end,
        new.relationship_id,task_message.conversation_id,
        'roulette_task_response','Svar på Roulette-opgave',
        case when new.status='accepted'
          then 'Modtageren har accepteret opgaven. Åbn jeres chat for at følge op.'
          else 'Modtageren har afslået opgaven. Respekter svaret, og tal sammen, hvis det er nødvendigt.' end,
        'connect','roulette_sessions',new.id,
        'roulette-task-response:'||new.id::text||':'||new.status
      );
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists notify_roulette_task_response on public.roulette_sessions;
create trigger notify_roulette_task_response
after update of status on public.roulette_sessions
for each row execute function public.notify_roulette_task_response();
revoke all on function public.notify_roulette_task_response() from public,anon,authenticated;

-- ===== supabase/migrations/20261210110000_chat_safety_signal_bypass.sql =====

-- Emergency communication must remain available even when the Top has
-- configured a temporary chat silence or consecutive-message limit.
-- STOP also stops every accepted Roulette activity in the relationship.
create or replace function public.guard_chat_message_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  relationship_row public.relationships%rowtype;
  other_user_id uuid;
  my_relationship_role text;
  dominant_user_id uuid;
  message_limit smallint;
  silence_until timestamptz;
  last_dominant_message_at timestamptz;
  submissive_messages_since_reply integer;
  is_safety_signal boolean;
begin
  if new.sender_id is distinct from auth.uid() then
    raise exception 'Messages must be sent by the authenticated participant';
  end if;

  is_safety_signal := upper(btrim(new.body)) in (
    '[SIKKERHEDSSIGNAL: STOP]','[SIKKERHEDSSIGNAL: HELP]'
  );

  select * into conversation_row
  from public.chat_conversations c
  where c.id=new.conversation_id for update;
  if not found or conversation_row.status<>'active'
     or auth.uid() not in (conversation_row.requester_id,conversation_row.recipient_id) then
    raise exception 'An active chat conversation is required';
  end if;

  select * into relationship_row
  from public.relationships r
  where r.id=conversation_row.relationship_id
    and auth.uid() in (r.initiator_id,r.invitee_id)
    and conversation_row.requester_id in (r.initiator_id,r.invitee_id)
    and conversation_row.recipient_id in (r.initiator_id,r.invitee_id)
  for update;

  if not found or (
    relationship_row.status<>'active'
    and not (is_safety_signal and relationship_row.status='paused')
  ) then
    raise exception 'The relationship must be active to send messages';
  end if;

  other_user_id:=case when auth.uid()=conversation_row.requester_id
    then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then
    raise exception 'Chat eligibility or consent changed';
  end if;

  my_relationship_role:=case when auth.uid()=relationship_row.initiator_id
    then relationship_row.initiator_relation_role else relationship_row.invitee_relation_role end;

  if not is_safety_signal and my_relationship_role in ('sub','slave') then
    silence_until:=relationship_row.submissive_silenced_until;
    if silence_until is not null and silence_until>clock_timestamp() then
      raise exception 'Chat is paused until %', silence_until;
    end if;

    message_limit:=relationship_row.submissive_message_limit;
    if message_limit is not null then
      dominant_user_id:=case when relationship_row.initiator_relation_role='dominant'
        then relationship_row.initiator_id else relationship_row.invitee_id end;

      select max(m.created_at) into last_dominant_message_at
      from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.sender_id=dominant_user_id;

      select count(*)::integer into submissive_messages_since_reply
      from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.sender_id=auth.uid()
        and (last_dominant_message_at is null or m.created_at>last_dominant_message_at);

      if submissive_messages_since_reply>=message_limit then
        raise exception 'You have reached the consecutive message limit. Wait for the Dominant to reply.';
      end if;
    end if;
  end if;

  new.created_at:=clock_timestamp();
  return new;
end;
$$;
revoke all on function public.guard_chat_message_insert() from public,anon,authenticated;

create or replace function public.send_chat_safety_signal(
  target_conversation_id uuid,
  target_signal text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  relationship_row public.relationships%rowtype;
  other_user_id uuid;
  signal_body text;
  new_message_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_signal not in ('stop','help') then
    raise exception 'Unsupported safety signal';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.id=target_conversation_id and c.status='active'
    and auth.uid() in (c.requester_id,c.recipient_id)
  for update;
  if not found then raise exception 'An active relationship chat is required'; end if;

  select * into relationship_row
  from public.relationships r
  where r.id=conversation_row.relationship_id
    and r.status in ('active','paused')
    and auth.uid() in (r.initiator_id,r.invitee_id)
  for update;
  if not found then raise exception 'The relationship is not available for a safety signal'; end if;

  other_user_id:=case when auth.uid()=conversation_row.requester_id
    then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then
    raise exception 'Chat eligibility or consent changed';
  end if;

  signal_body:=case when target_signal='stop'
    then '[SIKKERHEDSSIGNAL: STOP]' else '[SIKKERHEDSSIGNAL: HELP]' end;

  if target_signal='stop' then
    update public.roulette_sessions
    set status='stopped',resolved_at=now()
    where relationship_id=relationship_row.id and status='accepted';
  end if;

  insert into public.chat_messages(conversation_id,sender_id,body)
  values(target_conversation_id,auth.uid(),signal_body)
  returning id into new_message_id;
  return new_message_id;
end;
$$;
revoke all on function public.send_chat_safety_signal(uuid,text) from public,anon;
grant execute on function public.send_chat_safety_signal(uuid,text) to authenticated;

create or replace function public.notify_chat_safety_signal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  recipient uuid;
  signal_kind text;
begin
  if upper(btrim(new.body)) not in (
    '[SIKKERHEDSSIGNAL: STOP]','[SIKKERHEDSSIGNAL: HELP]'
  ) then return new; end if;
  select * into conversation_row from public.chat_conversations
    where id=new.conversation_id;
  if not found or new.sender_id not in (conversation_row.requester_id,conversation_row.recipient_id) then
    return new;
  end if;
  recipient:=case when new.sender_id=conversation_row.requester_id
    then conversation_row.recipient_id else conversation_row.requester_id end;
  signal_kind:=case when upper(btrim(new.body))='[SIKKERHEDSSIGNAL: STOP]' then 'STOP' else 'HJÆLP' end;
  perform public.enqueue_notification(
    recipient,new.sender_id,conversation_row.relationship_id,conversation_row.id,
    'safety_signal','Sikkerhedssignal: '||signal_kind,
    case when signal_kind='STOP'
      then 'Din relation har sendt STOP. Stop alle aktiviteter med det samme og kontakt personen.'
      else 'Din relation beder om hjælp. Kontakt personen og afklar, hvad der er brug for.' end,
    'connect','chat_messages',new.id,'safety-signal:'||new.id::text
  );
  return new;
end;
$$;
drop trigger if exists notify_chat_safety_signal on public.chat_messages;
create trigger notify_chat_safety_signal
after insert on public.chat_messages
for each row when (upper(btrim(new.body)) in (
  '[SIKKERHEDSSIGNAL: STOP]','[SIKKERHEDSSIGNAL: HELP]'
))
execute function public.notify_chat_safety_signal();
revoke all on function public.notify_chat_safety_signal() from public,anon,authenticated;

comment on function public.send_chat_safety_signal(uuid,text) is
  'Sends a fixed STOP or HELP signal independent of chat silence/message limits. STOP immediately stops accepted Roulette activities in the relationship.';

-- ===== supabase/migrations/20261210120000_remove_chat_safety_shortcuts.sql =====

-- Remove chat-level emergency shortcuts that undermine agreed roleplay protocols.
-- Participants retain their real-world ability to withdraw consent, leave, or end a relationship;
-- the app does not create an always-visible communication bypass during a configured silence.

drop trigger if exists notify_chat_safety_signal on public.chat_messages;
drop function if exists public.notify_chat_safety_signal();
drop function if exists public.send_chat_safety_signal(uuid,text);

create or replace function public.guard_chat_message_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  relationship_row public.relationships%rowtype;
  other_user_id uuid;
  my_relationship_role text;
  dominant_user_id uuid;
  message_limit smallint;
  silence_until timestamptz;
  last_dominant_message_at timestamptz;
  submissive_messages_since_reply integer;
begin
  if new.sender_id is distinct from auth.uid() then
    raise exception 'Messages must be sent by the authenticated participant';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.id=new.conversation_id for update;
  if not found or conversation_row.status<>'active'
     or auth.uid() not in (conversation_row.requester_id,conversation_row.recipient_id) then
    raise exception 'An active chat conversation is required';
  end if;

  select * into relationship_row
  from public.relationships r
  where r.id=conversation_row.relationship_id
    and auth.uid() in (r.initiator_id,r.invitee_id)
    and conversation_row.requester_id in (r.initiator_id,r.invitee_id)
    and conversation_row.recipient_id in (r.initiator_id,r.invitee_id)
  for update;

  if not found or relationship_row.status<>'active' then
    raise exception 'The relationship must be active to send messages';
  end if;

  other_user_id:=case when auth.uid()=conversation_row.requester_id
    then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then
    raise exception 'Chat eligibility or consent changed';
  end if;

  my_relationship_role:=case when auth.uid()=relationship_row.initiator_id
    then relationship_row.initiator_relation_role else relationship_row.invitee_relation_role end;

  if my_relationship_role in ('sub','slave') then
    silence_until:=relationship_row.submissive_silenced_until;
    if silence_until is not null and silence_until>clock_timestamp() then
      raise exception 'Chat is paused until %', silence_until;
    end if;

    message_limit:=relationship_row.submissive_message_limit;
    if message_limit is not null then
      dominant_user_id:=case when relationship_row.initiator_relation_role='dominant'
        then relationship_row.initiator_id else relationship_row.invitee_id end;

      select max(m.created_at) into last_dominant_message_at
      from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.sender_id=dominant_user_id;

      select count(*)::integer into submissive_messages_since_reply
      from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.sender_id=auth.uid()
        and (last_dominant_message_at is null or m.created_at>last_dominant_message_at);

      if submissive_messages_since_reply>=message_limit then
        raise exception 'You have reached the consecutive message limit. Wait for the Dominant to reply.';
      end if;
    end if;
  end if;

  new.created_at:=clock_timestamp();
  return new;
end;
$$;
revoke all on function public.guard_chat_message_insert() from public,anon,authenticated;

comment on function public.guard_chat_message_insert() is
  'Enforces active relationship, chat eligibility, and the agreed message limit/silence. There is no chat-level STOP or HELP bypass.';

-- ===== supabase/migrations/20261210130000_relationship_permission_requests.sql =====

-- Relationship-scoped permission requests with explicit Top decisions.
create table if not exists public.relationship_permission_requests (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  requested_by uuid not null references auth.users(id) on delete cascade,
  request_category text not null check (request_category in ('activity','schedule','purchase','communication','other')),
  title text not null check (length(btrim(title)) between 3 and 100),
  details text not null check (length(btrim(details)) between 3 and 1200),
  requested_for timestamptz,
  requester_follow_up text,
  status text not null default 'pending'
    check (status in ('pending','approved','declined','clarification_requested','withdrawn')),
  response_note text,
  responded_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  followed_up_at timestamptz,
  constraint relationship_permission_response_note_length
    check (response_note is null or length(response_note)<=500),
  constraint relationship_permission_follow_up_length
    check (requester_follow_up is null or length(requester_follow_up) between 3 and 1200)
);

create index if not exists relationship_permission_requests_room_created_idx
  on public.relationship_permission_requests(relationship_id,created_at desc);
create index if not exists relationship_permission_requests_pending_idx
  on public.relationship_permission_requests(relationship_id,created_at desc)
  where status in ('pending','clarification_requested');

alter table public.relationship_permission_requests enable row level security;
drop policy if exists relationship_permission_requests_participant_read
  on public.relationship_permission_requests;
create policy relationship_permission_requests_participant_read
  on public.relationship_permission_requests
  for select to authenticated
  using (exists (
    select 1 from public.relationships r
    where r.id=relationship_id
      and (select auth.uid()) in (r.initiator_id,r.invitee_id)
  ));
revoke all on public.relationship_permission_requests from public,anon,authenticated;
grant select on public.relationship_permission_requests to authenticated;

create or replace function public.request_relationship_permission(
  target_relationship_id uuid,
  request_category text,
  request_title text,
  request_details text,
  requested_for timestamptz default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
  my_role text;
  other_role text;
  request_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  if coalesce(my_role,'undefined') not in ('sub','slave') or coalesce(other_role,'undefined')<>'dominant' then
    raise exception 'Only the Sub/Slave can submit a permission request';
  end if;
  if request_category not in ('activity','schedule','purchase','communication','other') then
    raise exception 'Invalid permission request category';
  end if;
  if length(btrim(coalesce(request_title,''))) not between 3 and 100
     or length(btrim(coalesce(request_details,''))) not between 3 and 1200 then
    raise exception 'A title and details are required';
  end if;
  insert into public.relationship_permission_requests(
    relationship_id,requested_by,request_category,title,details,requested_for
  ) values (
    rel.id,auth.uid(),request_category,btrim(request_title),btrim(request_details),requested_for
  ) returning id into request_id;
  return request_id;
end;
$$;

create or replace function public.respond_relationship_permission(
  target_request_id uuid,
  decision text,
  response_note text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  req public.relationship_permission_requests;
  rel public.relationships;
  my_role text;
  other_role text;
  next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('approve','decline','clarification') then
    raise exception 'Unsupported permission decision';
  end if;
  if length(coalesce(response_note,''))>500
     or (decision='clarification' and length(btrim(coalesce(response_note,'')))<3) then
    raise exception 'A short clarification note is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'pending' then
    raise exception 'Permission request is no longer pending';
  end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or req.requested_by not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  if coalesce(my_role,'undefined')<>'dominant' or coalesce(other_role,'undefined') not in ('sub','slave')
     or auth.uid()=req.requested_by then
    raise exception 'Only the assigned Top can decide this request';
  end if;
  next_status:=case decision
    when 'approve' then 'approved'
    when 'decline' then 'declined'
    else 'clarification_requested' end;
  update public.relationship_permission_requests
    set status=next_status,response_note=nullif(btrim(coalesce(response_note,'')),''),
        responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  return next_status;
end;
$$;

create or replace function public.revise_relationship_permission_request(
  target_request_id uuid,
  follow_up text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  req public.relationship_permission_requests;
  rel public.relationships;
  my_role text;
  other_role text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if length(btrim(coalesce(follow_up,''))) not between 3 and 1200 then
    raise exception 'A follow-up explanation is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'clarification_requested' or req.requested_by<>auth.uid() then
    raise exception 'This request is not awaiting your clarification';
  end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  if coalesce(my_role,'undefined') not in ('sub','slave') or coalesce(other_role,'undefined')<>'dominant' then
    raise exception 'Only the assigned Sub/Slave can clarify this request';
  end if;
  update public.relationship_permission_requests
    set requester_follow_up=btrim(follow_up),followed_up_at=now(),status='pending'
    where id=req.id;
  return 'pending';
end;
$$;

create or replace function public.withdraw_relationship_permission_request(
  target_request_id uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  req public.relationship_permission_requests;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.requested_by<>auth.uid()
     or req.status not in ('pending','clarification_requested') then
    raise exception 'Only your open permission request can be withdrawn';
  end if;
  update public.relationship_permission_requests
    set status='withdrawn',responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  return 'withdrawn';
end;
$$;

revoke all on function public.request_relationship_permission(uuid,text,text,text,timestamptz) from public,anon;
revoke all on function public.respond_relationship_permission(uuid,text,text) from public,anon;
revoke all on function public.revise_relationship_permission_request(uuid,text) from public,anon;
revoke all on function public.withdraw_relationship_permission_request(uuid) from public,anon;
grant execute on function public.request_relationship_permission(uuid,text,text,text,timestamptz) to authenticated;
grant execute on function public.respond_relationship_permission(uuid,text,text) to authenticated;
grant execute on function public.revise_relationship_permission_request(uuid,text) to authenticated;
grant execute on function public.withdraw_relationship_permission_request(uuid) to authenticated;

alter publication supabase_realtime add table public.relationship_permission_requests;

-- ===== supabase/migrations/20261210140000_relationship_schedule_items.sql =====

-- Shared calendar proposals and recurring relationship routines.
create table if not exists public.relationship_schedule_items (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  created_by uuid not null references auth.users(id) on delete cascade,
  item_kind text not null check (item_kind in ('appointment','routine')),
  title text not null check (length(btrim(title)) between 3 and 100),
  details text not null check (length(btrim(details)) between 3 and 1200),
  start_at timestamptz not null,
  end_at timestamptz,
  recurrence text not null default 'none' check (recurrence in ('none','daily','weekly','monthly')),
  recurrence_until timestamptz,
  status text not null default 'pending'
    check (status in ('pending','accepted','declined','cancelled','completed')),
  response_note text,
  responded_by uuid references auth.users(id) on delete set null,
  responded_at timestamptz,
  cancelled_by uuid references auth.users(id) on delete set null,
  cancelled_at timestamptz,
  created_at timestamptz not null default now(),
  constraint relationship_schedule_time_order check (end_at is null or end_at>start_at),
  constraint relationship_schedule_recurrence_window check (
    (recurrence='none' and recurrence_until is null)
    or (recurrence<>'none' and recurrence_until is not null and recurrence_until>=start_at)
  ),
  constraint relationship_schedule_routine_repeats check (
    item_kind<>'routine' or recurrence<>'none'
  ),
  constraint relationship_schedule_response_note_length check (response_note is null or length(response_note)<=500)
);

create index if not exists relationship_schedule_items_room_start_idx
  on public.relationship_schedule_items(relationship_id,start_at asc);
create index if not exists relationship_schedule_items_room_created_idx
  on public.relationship_schedule_items(relationship_id,created_at desc);

alter table public.relationship_schedule_items enable row level security;
drop policy if exists relationship_schedule_items_participant_read
  on public.relationship_schedule_items;
create policy relationship_schedule_items_participant_read
  on public.relationship_schedule_items
  for select to authenticated
  using (exists (
    select 1 from public.relationships r
    where r.id=relationship_id
      and (select auth.uid()) in (r.initiator_id,r.invitee_id)
  ));
revoke all on public.relationship_schedule_items from public,anon,authenticated;
grant select on public.relationship_schedule_items to authenticated;

create or replace function public.propose_relationship_schedule_item(
  target_relationship_id uuid,
  chosen_kind text,
  chosen_title text,
  chosen_details text,
  chosen_start_at timestamptz,
  chosen_end_at timestamptz default null,
  chosen_recurrence text default 'none',
  chosen_recurrence_until timestamptz default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
  item_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if chosen_kind is null or chosen_kind not in ('appointment','routine')
     or chosen_recurrence is null or chosen_recurrence not in ('none','daily','weekly','monthly') then
    raise exception 'Invalid schedule item type';
  end if;
  if length(btrim(coalesce(chosen_title,''))) not between 3 and 100
     or length(btrim(coalesce(chosen_details,''))) not between 3 and 1200
     or chosen_start_at is null then
    raise exception 'A title, details and start time are required';
  end if;
  if chosen_end_at is not null and chosen_end_at<=chosen_start_at then
    raise exception 'The end time must be after the start time';
  end if;
  if chosen_kind='routine' and chosen_recurrence='none' then
    raise exception 'A routine must have a repeat frequency';
  end if;
  if chosen_recurrence='none' and chosen_recurrence_until is not null then
    raise exception 'A one-time appointment cannot have a recurrence end date';
  end if;
  if chosen_recurrence<>'none' and (
    chosen_recurrence_until is null
    or chosen_recurrence_until<chosen_start_at
    or chosen_recurrence_until>chosen_start_at+interval '1 year'
  ) then
    raise exception 'A recurring routine needs an end date within one year';
  end if;
  insert into public.relationship_schedule_items(
    relationship_id,created_by,item_kind,title,details,start_at,end_at,recurrence,recurrence_until
  ) values (
    rel.id,auth.uid(),chosen_kind,btrim(chosen_title),btrim(chosen_details),
    chosen_start_at,chosen_end_at,chosen_recurrence,chosen_recurrence_until
  ) returning id into item_id;
  return item_id;
end;
$$;

create or replace function public.respond_relationship_schedule_item(
  target_item_id uuid,
  decision text,
  response_note text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
  next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('accept','decline') then raise exception 'Unsupported schedule response'; end if;
  if length(coalesce(response_note,''))>500 then raise exception 'Response note is too long'; end if;
  select * into item from public.relationship_schedule_items
    where id=target_item_id for update;
  if not found or item.status<>'pending' or item.created_by=auth.uid() then
    raise exception 'Only the other participant can respond to a pending proposal';
  end if;
  select * into rel from public.relationships
    where id=item.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  next_status:=case decision when 'accept' then 'accepted' else 'declined' end;
  update public.relationship_schedule_items
    set status=next_status,response_note=nullif(btrim(coalesce(response_note,'')),''),
        responded_by=auth.uid(),responded_at=now()
    where id=item.id;
  return next_status;
end;
$$;

create or replace function public.cancel_relationship_schedule_item(target_item_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items
    where id=target_item_id for update;
  if not found or item.status not in ('pending','accepted') then
    raise exception 'This schedule item can no longer be cancelled';
  end if;
  select * into rel from public.relationships
    where id=item.relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Only a relationship participant can cancel this item';
  end if;
  update public.relationship_schedule_items
    set status='cancelled',cancelled_by=auth.uid(),cancelled_at=now()
    where id=item.id;
  return 'cancelled';
end;
$$;

create or replace function public.complete_relationship_schedule_item(target_item_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items
    where id=target_item_id for update;
  if not found or item.status<>'accepted' or item.recurrence<>'none'
     or item.start_at>now() then
    raise exception 'Only an accepted one-time item that has started can be completed';
  end if;
  select * into rel from public.relationships
    where id=item.relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Only a relationship participant can complete this item';
  end if;
  update public.relationship_schedule_items set status='completed' where id=item.id;
  return 'completed';
end;
$$;

revoke all on function public.propose_relationship_schedule_item(uuid,text,text,text,timestamptz,timestamptz,text,timestamptz) from public,anon;
revoke all on function public.respond_relationship_schedule_item(uuid,text,text) from public,anon;
revoke all on function public.cancel_relationship_schedule_item(uuid) from public,anon;
revoke all on function public.complete_relationship_schedule_item(uuid) from public,anon;
grant execute on function public.propose_relationship_schedule_item(uuid,text,text,text,timestamptz,timestamptz,text,timestamptz) to authenticated;
grant execute on function public.respond_relationship_schedule_item(uuid,text,text) to authenticated;
grant execute on function public.cancel_relationship_schedule_item(uuid) to authenticated;
grant execute on function public.complete_relationship_schedule_item(uuid) to authenticated;

alter publication supabase_realtime add table public.relationship_schedule_items;

-- ===== supabase/migrations/20261210150000_permission_schedule_notifications.sql =====

-- Notify the other participant about permission and schedule workflow events.
alter table public.notifications
  drop constraint if exists notifications_event_type_check;
alter table public.notifications
  add constraint notifications_event_type_check check (event_type in (
    'connect_interest','connect_request','connect_counterproposal','connect_response',
    'role_change','role_change_response','ruleset_request','ruleset_request_response',
    'ruleset_proposal','ruleset_change_request','ruleset_response',
    'roulette_task','roulette_task_response','safety_signal',
    'permission_request','permission_response','schedule_proposal','schedule_response'
  ));

create or replace function public.enqueue_notification(
  target_recipient_id uuid,
  target_actor_id uuid,
  target_relationship_id uuid,
  target_conversation_id uuid,
  target_event_type text,
  target_title text,
  target_body text,
  target_tab text,
  target_source_table text,
  target_source_id uuid,
  target_event_key text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if target_recipient_id is null or target_recipient_id=target_actor_id
     or target_event_type not in (
       'connect_interest','connect_request','connect_counterproposal','connect_response',
       'role_change','role_change_response','ruleset_request','ruleset_request_response',
       'ruleset_proposal','ruleset_change_request','ruleset_response',
       'roulette_task','roulette_task_response','safety_signal',
       'permission_request','permission_response','schedule_proposal','schedule_response'
     )
     or target_tab not in ('connect','dynamic')
     or target_event_key is null then
    return;
  end if;
  insert into public.notifications(
    recipient_id,actor_id,relationship_id,conversation_id,event_type,
    title,body,target_tab,source_table,source_id,event_key
  ) values (
    target_recipient_id,target_actor_id,target_relationship_id,target_conversation_id,
    target_event_type,target_title,target_body,target_tab,target_source_table,
    target_source_id,target_event_key
  ) on conflict(event_key) do nothing;
end;
$$;
revoke all on function public.enqueue_notification(uuid,uuid,uuid,uuid,text,text,text,text,text,uuid,text)
  from public,anon,authenticated;

create or replace function public.notify_permission_request_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  recipient uuid;
  rel public.relationships;
begin
  select * into rel from public.relationships where id=new.relationship_id;
  if not found then return new; end if;
  if tg_op='INSERT' and new.status='pending' then
    recipient:=case when new.requested_by=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
    perform public.enqueue_notification(
      recipient,new.requested_by,new.relationship_id,null,'permission_request',
      'Ny tilladelsesforespørgsel',
      'En konkret forespørgsel afventer din stillingtagen i kontrolrummet.',
      'dynamic','relationship_permission_requests',new.id,
      'permission-request:'||new.id::text
    );
  elsif tg_op='UPDATE' and old.status is distinct from new.status then
    if old.status='pending' and new.status in ('approved','declined','clarification_requested') then
      perform public.enqueue_notification(
        new.requested_by,auth.uid(),new.relationship_id,null,'permission_response',
        case when new.status='approved' then 'Forespørgslen er godkendt'
          when new.status='declined' then 'Forespørgslen er afslået'
          else 'Der ønskes uddybning' end,
        case when new.status='approved' then 'Din forespørgsel er godkendt.'
          when new.status='declined' then 'Din forespørgsel er afslået.'
          else 'Top har bedt dig uddybe din forespørgsel.' end,
        'dynamic','relationship_permission_requests',new.id,
        'permission-response:'||new.id::text||':'||new.status||':'||coalesce(new.responded_at,now())::text
      );
    elsif old.status='clarification_requested' and new.status='pending' then
      recipient:=case when new.requested_by=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
      perform public.enqueue_notification(
        recipient,new.requested_by,new.relationship_id,null,'permission_request',
        'Forespørgslen er uddybet',
        'Der er sendt en uddybning. Forespørgslen afventer nu din stillingtagen.',
        'dynamic','relationship_permission_requests',new.id,
        'permission-follow-up:'||new.id::text||':'||coalesce(new.followed_up_at,now())::text
      );
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists notify_permission_request_event on public.relationship_permission_requests;
create trigger notify_permission_request_event
after insert or update of status on public.relationship_permission_requests
for each row execute function public.notify_permission_request_event();
revoke all on function public.notify_permission_request_event() from public,anon,authenticated;

create or replace function public.notify_schedule_item_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
  recipient uuid;
begin
  select * into rel from public.relationships where id=new.relationship_id;
  if not found then return new; end if;
  if tg_op='INSERT' and new.status='pending' then
    recipient:=case when new.created_by=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
    perform public.enqueue_notification(
      recipient,new.created_by,new.relationship_id,null,'schedule_proposal',
      'Nyt aftaleforslag',
      'Den anden part har foreslået en aftale eller rutine til kalenderen.',
      'dynamic','relationship_schedule_items',new.id,
      'schedule-proposal:'||new.id::text
    );
  elsif tg_op='UPDATE' and old.status is distinct from new.status then
    if old.status='pending' and new.status in ('accepted','declined') then
      perform public.enqueue_notification(
        new.created_by,auth.uid(),new.relationship_id,null,'schedule_response',
        case when new.status='accepted' then 'Aftaleforslaget er godkendt' else 'Aftaleforslaget er afslået' end,
        case when new.status='accepted' then 'Din foreslåede aftale eller rutine er godkendt.'
          else 'Din foreslåede aftale eller rutine er afslået.' end,
        'dynamic','relationship_schedule_items',new.id,
        'schedule-response:'||new.id::text||':'||new.status
      );
    elsif new.status='cancelled' and old.status in ('pending','accepted') then
      recipient:=case when coalesce(new.cancelled_by,auth.uid())=rel.initiator_id
        then rel.invitee_id else rel.initiator_id end;
      perform public.enqueue_notification(
        recipient,coalesce(new.cancelled_by,auth.uid()),new.relationship_id,null,'schedule_response',
        'Aftalen er annulleret',
        'En aftale eller rutine i jeres kalender er blevet annulleret.',
        'dynamic','relationship_schedule_items',new.id,
        'schedule-cancelled:'||new.id::text||':'||coalesce(new.cancelled_at,now())::text
      );
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists notify_schedule_item_event on public.relationship_schedule_items;
create trigger notify_schedule_item_event
after insert or update of status on public.relationship_schedule_items
for each row execute function public.notify_schedule_item_event();
revoke all on function public.notify_schedule_item_event() from public,anon,authenticated;

-- ===== supabase/migrations/20261210160000_fix_workflow_response_note_ambiguity.sql =====

-- Resolve PL/pgSQL parameter/column ambiguity in workflow response RPCs.
-- Positional argument references keep the public RPC signatures stable.
create or replace function public.respond_relationship_permission(
  target_request_id uuid,
  decision text,
  response_note text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  req public.relationship_permission_requests;
  rel public.relationships;
  my_role text;
  other_role text;
  next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('approve','decline','clarification') then
    raise exception 'Unsupported permission decision';
  end if;
  if length(coalesce($3,''))>500
     or (decision='clarification' and length(btrim(coalesce($3,'')))<3) then
    raise exception 'A short clarification note is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'pending' then
    raise exception 'Permission request is no longer pending';
  end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or req.requested_by not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  if coalesce(my_role,'undefined')<>'dominant'
     or coalesce(other_role,'undefined') not in ('sub','slave')
     or auth.uid()=req.requested_by then
    raise exception 'Only the assigned Top can decide this request';
  end if;
  next_status:=case decision
    when 'approve' then 'approved'
    when 'decline' then 'declined'
    else 'clarification_requested' end;
  update public.relationship_permission_requests
    set status=next_status,response_note=nullif(btrim(coalesce($3,'')),''),
        responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  return next_status;
end;
$$;

create or replace function public.respond_relationship_schedule_item(
  target_item_id uuid,
  decision text,
  response_note text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
  next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('accept','decline') then
    raise exception 'Unsupported schedule response';
  end if;
  if length(coalesce($3,''))>500 then raise exception 'Response note is too long'; end if;
  select * into item from public.relationship_schedule_items
    where id=target_item_id for update;
  if not found or item.status<>'pending' or item.created_by=auth.uid() then
    raise exception 'Only the other participant can respond to a pending proposal';
  end if;
  select * into rel from public.relationships
    where id=item.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  next_status:=case decision when 'accept' then 'accepted' else 'declined' end;
  update public.relationship_schedule_items
    set status=next_status,response_note=nullif(btrim(coalesce($3,'')),''),
        responded_by=auth.uid(),responded_at=now()
    where id=item.id;
  return next_status;
end;
$$;

-- ===== supabase/migrations/20261210170000_guard_schedule_mutations_in_inactive_relationships.sql =====

-- Keep schedule mutations unavailable while a relationship is paused or ended.
-- Historical schedule entries remain readable to both participants.
create or replace function public.cancel_relationship_schedule_item(target_item_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items
    where id=target_item_id for update;
  if not found or item.status not in ('pending','accepted') then
    raise exception 'This schedule item can no longer be cancelled';
  end if;
  select * into rel from public.relationships
    where id=item.relationship_id for update;
  if not found or rel.status<>'active' then
    raise exception 'An active relationship is required';
  end if;
  if auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Only a relationship participant can cancel this item';
  end if;
  update public.relationship_schedule_items
    set status='cancelled',cancelled_by=auth.uid(),cancelled_at=now()
    where id=item.id;
  return 'cancelled';
end;
$$;

create or replace function public.complete_relationship_schedule_item(target_item_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items
    where id=target_item_id for update;
  if not found or item.status<>'accepted' or item.recurrence<>'none'
     or item.start_at>now() then
    raise exception 'Only an accepted one-time item that has started can be completed';
  end if;
  select * into rel from public.relationships
    where id=item.relationship_id for update;
  if not found or rel.status<>'active' then
    raise exception 'An active relationship is required';
  end if;
  if auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Only a relationship participant can complete this item';
  end if;
  update public.relationship_schedule_items set status='completed' where id=item.id;
  return 'completed';
end;
$$;

revoke all on function public.cancel_relationship_schedule_item(uuid) from public,anon;
revoke all on function public.complete_relationship_schedule_item(uuid) from public,anon;
grant execute on function public.cancel_relationship_schedule_item(uuid) to authenticated;
grant execute on function public.complete_relationship_schedule_item(uuid) to authenticated;

-- ===== supabase/migrations/20261210180000_undecided_control_room_permissions.sql =====

-- Undecided participants have the same Top-level decision rights in the control room.
create or replace function public.respond_relationship_permission(
  target_request_id uuid,
  decision text,
  response_note text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  req public.relationship_permission_requests;
  rel public.relationships;
  my_role text;
  other_role text;
  next_status text;
  both_undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('approve','decline','clarification') then
    raise exception 'Unsupported permission decision';
  end if;
  if length(coalesce($3,''))>500
     or (decision='clarification' and length(btrim(coalesce($3,'')))<3) then
    raise exception 'A short clarification note is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'pending' then
    raise exception 'Permission request is no longer pending';
  end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or req.requested_by not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  both_undecided:=coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined';
  if not (
      (coalesce(my_role,'undefined')='dominant' and coalesce(other_role,'undefined') in ('sub','slave'))
      or both_undecided
    ) or auth.uid()=req.requested_by then
    raise exception 'Only the assigned Top or an undecided participant can decide this request';
  end if;
  next_status:=case decision
    when 'approve' then 'approved'
    when 'decline' then 'declined'
    else 'clarification_requested' end;
  update public.relationship_permission_requests
    set status=next_status,response_note=nullif(btrim(coalesce($3,'')),''),
        responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  return next_status;
end;
$$;
revoke all on function public.respond_relationship_permission(uuid,text,text) from public,anon;
grant execute on function public.respond_relationship_permission(uuid,text,text) to authenticated;

-- ===== supabase/migrations/20261210190000_undecided_ruleset_authoring.sql =====

-- Allow either participant to author a ruleset while both roles remain undecided.
create or replace function public.guard_relationship_ruleset()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  creator_role text;
  recipient_role text;
  both_undecided boolean;
begin
  if tg_op = 'INSERT' then
    if new.created_by <> auth.uid() or new.status <> 'draft'
       or new.proposed_at is not null or new.accepted_at is not null or new.responded_at is not null then
      raise exception 'A ruleset draft must be created by its author';
    end if;
    select * into rel from public.relationships r
    where r.id=new.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.assigned_to in (r.initiator_id,r.invitee_id)
      and new.assigned_to<>auth.uid();
    if not found then raise exception 'Rulesets require an active relationship and the other participant'; end if;
    if rel.initiator_id=new.created_by then
      creator_role:=rel.initiator_relation_role; recipient_role:=rel.invitee_relation_role;
    else
      creator_role:=rel.invitee_relation_role; recipient_role:=rel.initiator_relation_role;
    end if;
    both_undecided := coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined';
    if not (
      (creator_role='dominant' and recipient_role in ('sub','slave'))
      or both_undecided
    ) then
      raise exception 'A ruleset can only be proposed by the assigned Top or by a participant in an undecided relationship';
    end if;
    return new;
  end if;
  if new.id is distinct from old.id
     or new.relationship_id is distinct from old.relationship_id
     or new.version is distinct from old.version
     or new.created_by is distinct from old.created_by
     or new.assigned_to is distinct from old.assigned_to
     or new.mode is distinct from old.mode
     or new.created_at is distinct from old.created_at then
    raise exception 'Ruleset identity is immutable';
  end if;
  if (
       new.title is distinct from old.title
       or new.answers is distinct from old.answers
       or new.questionnaire_answers is distinct from old.questionnaire_answers
       or new.structured_rules is distinct from old.structured_rules
       or new.concrete_rules is distinct from old.concrete_rules
       or new.document is distinct from old.document
       or new.hide_after_acceptance is distinct from old.hide_after_acceptance
     )
     and (auth.uid() <> old.created_by or old.status not in ('draft','changes_requested')) then
    raise exception 'Only the author may edit a draft or requested changes';
  end if;
  if new.status=old.status then
    if new.proposed_at is distinct from old.proposed_at or new.accepted_at is distinct from old.accepted_at
       or new.responded_at is distinct from old.responded_at then
      raise exception 'Ruleset timestamps are system-managed';
    end if;
    new.updated_at:=now(); return new;
  end if;
  if old.status='draft' and new.status in ('proposed','withdrawn') then
    if auth.uid()<>old.created_by then raise exception 'Only the author may submit or withdraw a ruleset'; end if;
    if new.status='proposed' then new.proposed_at:=now(); end if;
  elsif old.status='proposed' and new.status in ('accepted','declined','changes_requested') then
    if auth.uid()<>old.assigned_to then raise exception 'Only the recipient may respond to a proposed ruleset'; end if;
    if new.status='accepted' then
      select * into rel from public.relationships r where r.id=old.relationship_id for update;
      if not found or rel.status<>'active'
         or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then
        raise exception 'Rulesets can only be accepted in an active, age-verified relationship';
      end if;
      new.accepted_at:=now();
    else new.responded_at:=now(); end if;
  elsif old.status='proposed' and new.status='withdrawn' then
    if auth.uid()<>old.created_by then raise exception 'Only the author may withdraw a proposed ruleset'; end if;
    new.proposed_at:=null;
  elsif old.status='changes_requested' and new.status in ('proposed','withdrawn') then
    if auth.uid()<>old.created_by then raise exception 'Only the author may revise or withdraw a ruleset'; end if;
    if new.status='proposed' then new.proposed_at:=now(); new.responded_at:=null; end if;
  else raise exception 'Invalid ruleset state transition';
  end if;
  new.updated_at:=now(); return new;
end;
$$;


-- Keep questionnaire-trigger failures consistent with the main ruleset guard.
create or replace function public.guard_relationship_ruleset_questionnaire()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  item jsonb;
  answer_value jsonb;
  item_count integer;
  unique_item_count integer;
begin
  if jsonb_typeof(new.questionnaire_answers) <> 'object'
     or jsonb_array_length(jsonb_path_query_array(new.questionnaire_answers, '$.*')) > 80
     or jsonb_typeof(new.structured_rules) <> 'array'
     or jsonb_array_length(new.structured_rules) > 80 then
    raise exception 'Invalid structured ruleset questionnaire';
  end if;

  for answer_value in select value from jsonb_each(new.questionnaire_answers) loop
    if jsonb_typeof(answer_value) <> 'string'
       or char_length(btrim(answer_value #>> '{}')) > 1000 then
      raise exception 'Questionnaire answers must be strings of at most 1000 characters';
    end if;
  end loop;

  for item in select value from jsonb_array_elements(new.structured_rules) loop
    if jsonb_typeof(item) <> 'object'
       or not (item ?& array['id','category','label','value','scope'])
       or (item - array['id','category','label','value','scope']::text[]) <> '{}'::jsonb
       or jsonb_typeof(item->'id') <> 'string'
       or jsonb_typeof(item->'category') <> 'string'
       or jsonb_typeof(item->'label') <> 'string'
       or jsonb_typeof(item->'value') <> 'string'
       or jsonb_typeof(item->'scope') <> 'string'
       or char_length(btrim(item->>'id')) not between 1 and 80
       or char_length(btrim(item->>'category')) not between 1 and 80
       or char_length(btrim(item->>'label')) not between 1 and 200
       or char_length(btrim(item->>'value')) not between 1 and 1000
       or item->>'scope' <> new.mode then
      raise exception 'Invalid structured rule or mismatched ruleset context';
    end if;
  end loop;

  select count(*), count(distinct value->>'id')
    into item_count, unique_item_count
  from jsonb_array_elements(new.structured_rules);
  if item_count <> unique_item_count then
    raise exception 'Structured rule identifiers must be unique';
  end if;

  if tg_op = 'UPDATE' and (
       new.questionnaire_answers is distinct from old.questionnaire_answers
       or new.structured_rules is distinct from old.structured_rules
     ) and (auth.uid() <> old.created_by or old.status not in ('draft','changes_requested')) then
    raise exception 'Only the author may edit a draft or requested changes';
  end if;

  if tg_op = 'UPDATE' and new.status = 'proposed'
     and old.status in ('draft','changes_requested')
     and jsonb_array_length(new.structured_rules) = 0 then
    raise exception 'A ruleset proposal must contain at least one concrete selected rule';
  end if;
  return new;
end;
$$;

revoke all on function public.guard_relationship_ruleset_questionnaire() from public, anon, authenticated;

-- ===== supabase/migrations/20261210200000_undecided_chat_controls.sql =====

-- Extend chat-control authorization to both participants while the relationship is undecided.

create or replace function public.update_submissive_chat_controls(
  target_relationship_id uuid,
  target_message_limit smallint
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_message_limit is not null and target_message_limit not between 1 and 3 then
    raise exception 'Message limit must be unlimited or between one and three';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (rel.initiator_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
       or (rel.invitee_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may set chat controls';
  end if;

  update public.relationships
  set submissive_message_limit=target_message_limit
  where id=target_relationship_id
  returning * into rel;

  return jsonb_build_object(
    'submissive_message_limit',rel.submissive_message_limit,
    'submissive_silenced_until',rel.submissive_silenced_until
  );
end;
$$;

create or replace function public.set_submissive_chat_silence(
  target_relationship_id uuid,
  target_duration_minutes integer
)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  silence_end timestamptz;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_duration_minutes is null or target_duration_minutes not between 0 and 1440 then
    raise exception 'Silence duration must be between zero and 1440 minutes';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (rel.initiator_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
       or (rel.invitee_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may set chat silence';
  end if;

  silence_end:=case when target_duration_minutes=0 then null
    else clock_timestamp()+make_interval(mins=>target_duration_minutes) end;
  update public.relationships
  set submissive_silenced_until=silence_end
  where id=target_relationship_id;

  return silence_end;
end;
$$;

create or replace function public.guard_chat_message_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  relationship_row public.relationships%rowtype;
  other_user_id uuid;
  my_relationship_role text;
  dominant_user_id uuid;
  message_limit smallint;
  silence_until timestamptz;
  last_dominant_message_at timestamptz;
  submissive_messages_since_reply integer;
begin
  if new.sender_id <> auth.uid() then
    raise exception 'Messages must be sent by the authenticated participant';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.id=new.conversation_id for update;
  if not found or conversation_row.status<>'active'
     or auth.uid() not in (conversation_row.requester_id,conversation_row.recipient_id) then
    raise exception 'An active chat conversation is required';
  end if;

  select * into relationship_row
  from public.relationships r
  where r.id=conversation_row.relationship_id
    and auth.uid() in (r.initiator_id,r.invitee_id)
    and conversation_row.requester_id in (r.initiator_id,r.invitee_id)
    and conversation_row.recipient_id in (r.initiator_id,r.invitee_id)
  for update;

  if not found or relationship_row.status<>'active' then
    raise exception 'The relationship must be active to send messages';
  end if;

  other_user_id:=case when auth.uid()=conversation_row.requester_id
    then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then
    raise exception 'Chat eligibility or consent changed';
  end if;

  my_relationship_role:=case when auth.uid()=relationship_row.initiator_id
    then relationship_row.initiator_relation_role else relationship_row.invitee_relation_role end;

  if my_relationship_role in ('sub','slave') then
    silence_until:=relationship_row.submissive_silenced_until;
    if silence_until is not null and silence_until>clock_timestamp() then
      raise exception 'Chat is paused until %', silence_until;
    end if;

    message_limit:=relationship_row.submissive_message_limit;
    if message_limit is not null then
      dominant_user_id:=case when relationship_row.initiator_relation_role='dominant'
        then relationship_row.initiator_id else relationship_row.invitee_id end;

      select max(m.created_at) into last_dominant_message_at
      from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.sender_id=dominant_user_id;

      select count(*)::integer into submissive_messages_since_reply
      from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.sender_id=auth.uid()
        and (last_dominant_message_at is null or m.created_at>last_dominant_message_at);

      if submissive_messages_since_reply>=message_limit then
        raise exception 'You have reached the consecutive message limit. Wait for the Dominant to reply.';
      end if;
    end if;
  end if;

  new.created_at:=clock_timestamp();
  return new;
end;
$$;

revoke all on function public.update_submissive_chat_controls(uuid,smallint) from public,anon;
grant execute on function public.update_submissive_chat_controls(uuid,smallint) to authenticated;
revoke all on function public.set_submissive_chat_silence(uuid,integer) from public,anon;
grant execute on function public.set_submissive_chat_silence(uuid,integer) to authenticated;

comment on column public.relationships.submissive_message_limit is
  'Optional maximum number of consecutive messages for the Sub/Slave role before a Top reply; null means unlimited. While both participants are undecided this is stored as a future setting and does not limit either participant.';
comment on column public.relationships.submissive_silenced_until is
  'Timestamp for a Sub/Slave chat pause. While both participants are undecided this is a planned setting and does not restrict either participant; either participant may configure it.';

-- ===== supabase/migrations/20261210210000_undecided_display_names.sql =====

-- Allow either participant to edit prospective role names while both remain Ubestemt.

create or replace function public.update_relationship_display_names(
  target_relationship_id uuid,
  target_dominant_name text,
  target_submissive_name text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  dominant_name text;
  submissive_name text;
  conversation_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  dominant_name:=nullif(btrim(target_dominant_name),'');
  submissive_name:=nullif(btrim(target_submissive_name),'');
  if dominant_name is null or submissive_name is null
     or char_length(dominant_name)>32 or char_length(submissive_name)>32 then
    raise exception 'Both display names must contain 1 to 32 characters';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status not in ('active','paused')
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (
         auth.uid() in (rel.initiator_id,rel.invitee_id)
         and coalesce(rel.initiator_relation_role,'undefined')='undefined'
         and coalesce(rel.invitee_relation_role,'undefined')='undefined'
       )
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may change its display names';
  end if;

  update public.relationships
  set dominant_display_name=dominant_name,
      submissive_display_name=submissive_name
  where id=target_relationship_id
  returning * into rel;

  select id into conversation_id from public.chat_conversations
  where relationship_id=target_relationship_id and status='active'
  order by created_at desc limit 1;

  if conversation_id is not null and rel.status='active' then
    insert into public.chat_messages(conversation_id,sender_id,body)
    values(
      conversation_id,
      auth.uid(),
      case
        when coalesce(rel.initiator_relation_role,'undefined')='undefined'
         and coalesce(rel.invitee_relation_role,'undefined')='undefined'
        then 'Visningsnavne til jeres eventuelle Top/Sub-roller er ændret: Top vises som "'||dominant_name||'", og Sub/Slave vises som "'||submissive_name||'".'
        else 'Visningsnavne ændret: Du vises fremover som "'||dominant_name||'", og din Sub/Slave vises som "'||submissive_name||'".'
      end
    );
  end if;

  return jsonb_build_object(
    'dominant_display_name',rel.dominant_display_name,
    'submissive_display_name',rel.submissive_display_name
  );
end;
$$;

revoke all on function public.update_relationship_display_names(uuid,text,text) from public,anon;
grant execute on function public.update_relationship_display_names(uuid,text,text) to authenticated;

-- ===== supabase/migrations/20261210220000_revalidate_ruleset_authority.sql =====

-- Revalidate ruleset authority when roles change after a draft or proposal was created.
-- A participant who authored while both were Ubestemt must not retain Top-only
-- authoring/approval powers after becoming the assigned Sub/Slave.

create or replace function public.guard_relationship_ruleset()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  creator_role text;
  recipient_role text;
  both_undecided boolean;
  content_changed boolean := false;
  must_validate_authority boolean := false;
begin
  if tg_op = 'INSERT' then
    if new.created_by <> auth.uid() or new.status <> 'draft'
       or new.proposed_at is not null or new.accepted_at is not null or new.responded_at is not null then
      raise exception 'A ruleset draft must be created by its author';
    end if;
    select * into rel from public.relationships r
    where r.id=new.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.assigned_to in (r.initiator_id,r.invitee_id)
      and new.assigned_to<>auth.uid()
    for update;
    if not found then raise exception 'Rulesets require an active relationship and the other participant'; end if;
    if rel.initiator_id=new.created_by then
      creator_role:=rel.initiator_relation_role; recipient_role:=rel.invitee_relation_role;
    else
      creator_role:=rel.invitee_relation_role; recipient_role:=rel.initiator_relation_role;
    end if;
    both_undecided := coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined';
    if not (
      (creator_role='dominant' and recipient_role in ('sub','slave'))
      or both_undecided
    ) then
      raise exception 'A ruleset can only be proposed by the assigned Top or by a participant in an undecided relationship';
    end if;
    return new;
  end if;

  if new.id is distinct from old.id
     or new.relationship_id is distinct from old.relationship_id
     or new.version is distinct from old.version
     or new.created_by is distinct from old.created_by
     or new.assigned_to is distinct from old.assigned_to
     or new.mode is distinct from old.mode
     or new.created_at is distinct from old.created_at then
    raise exception 'Ruleset identity is immutable';
  end if;

  content_changed :=
       new.title is distinct from old.title
       or new.answers is distinct from old.answers
       or new.questionnaire_answers is distinct from old.questionnaire_answers
       or new.structured_rules is distinct from old.structured_rules
       or new.concrete_rules is distinct from old.concrete_rules
       or new.document is distinct from old.document
       or new.hide_after_acceptance is distinct from old.hide_after_acceptance;

  if content_changed then
    if auth.uid() <> old.created_by or old.status not in ('draft','changes_requested') then
      raise exception 'Only the author may edit a draft or requested changes';
    end if;
    must_validate_authority := true;
  end if;

  if old.status in ('draft','changes_requested') and new.status='proposed' then
    if auth.uid()<>old.created_by then
      raise exception 'Only the author may submit or withdraw a ruleset';
    end if;
    must_validate_authority := true;
  end if;

  if old.status='proposed' and new.status in ('accepted','changes_requested') then
    if auth.uid()<>old.assigned_to then
      raise exception 'Only the recipient may respond to a proposed ruleset';
    end if;
    must_validate_authority := true;
  end if;

  if must_validate_authority then
    select * into rel from public.relationships r
    where r.id=old.relationship_id
    for update;
    if not found or rel.status<>'active'
       or not public.is_age_verified(rel.initiator_id)
       or not public.is_age_verified(rel.invitee_id) then
      if old.status='proposed' and new.status='accepted' then
        raise exception 'Rulesets can only be accepted in an active, age-verified relationship';
      end if;
      raise exception 'Rulesets require an active, age-verified relationship';
    end if;

    if rel.initiator_id=old.created_by then
      creator_role:=rel.initiator_relation_role;
      recipient_role:=rel.invitee_relation_role;
    else
      creator_role:=rel.invitee_relation_role;
      recipient_role:=rel.initiator_relation_role;
    end if;
    both_undecided := coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined';

    if not (
      both_undecided
      or (creator_role='dominant' and recipient_role in ('sub','slave'))
    ) then
      raise exception 'Ruleset authority changed: only the assigned Top or a participant in an undecided relationship may author or approve it';
    end if;
  end if;

  if new.status=old.status then
    if new.proposed_at is distinct from old.proposed_at
       or new.accepted_at is distinct from old.accepted_at
       or new.responded_at is distinct from old.responded_at then
      raise exception 'Ruleset timestamps are system-managed';
    end if;
    new.updated_at:=now();
    return new;
  end if;

  if old.status='draft' and new.status in ('proposed','withdrawn') then
    if auth.uid()<>old.created_by then
      raise exception 'Only the author may submit or withdraw a ruleset';
    end if;
    if new.status='proposed' then new.proposed_at:=now(); end if;
  elsif old.status='proposed' and new.status in ('accepted','declined','changes_requested') then
    if auth.uid()<>old.assigned_to then
      raise exception 'Only the recipient may respond to a proposed ruleset';
    end if;
    if new.status='accepted' then
      new.accepted_at:=now();
    else
      new.responded_at:=now();
    end if;
  elsif old.status='proposed' and new.status='withdrawn' then
    if auth.uid()<>old.created_by then
      raise exception 'Only the author may withdraw a proposed ruleset';
    end if;
    new.proposed_at:=null;
  elsif old.status='changes_requested' and new.status in ('proposed','withdrawn') then
    if auth.uid()<>old.created_by then
      raise exception 'Only the author may revise or withdraw a ruleset';
    end if;
    if new.status='proposed' then
      new.proposed_at:=now();
      new.responded_at:=null;
    end if;
  else
    raise exception 'Invalid ruleset state transition';
  end if;

  new.updated_at:=now();
  return new;
end;
$$;

-- ===== supabase/migrations/20261210230000_private_relationship_online_presence.sql =====

-- Private, relationship-scoped online presence.
-- Presence is a single expiring heartbeat, not an activity history or last-seen log.

alter table public.profiles
  add column if not exists show_online_status boolean not null default false;

create table if not exists public.user_presence (
  user_id uuid primary key references auth.users(id) on delete cascade,
  last_heartbeat_at timestamptz not null
);

alter table public.user_presence enable row level security;
revoke all on table public.user_presence from public, anon, authenticated;

create or replace function public.set_my_online_presence()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if not exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and p.show_online_status = true
  ) or not public.is_age_verified(auth.uid())
    or not public.has_active_profile_consent(auth.uid()) then
    delete from public.user_presence where user_id = auth.uid();
    return false;
  end if;

  insert into public.user_presence(user_id, last_heartbeat_at)
  values (auth.uid(), clock_timestamp())
  on conflict (user_id) do update
    set last_heartbeat_at = excluded.last_heartbeat_at;

  return true;
end;
$$;

create or replace function public.clear_my_online_presence()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  delete from public.user_presence where user_id = auth.uid();
  return true;
end;
$$;

create or replace function public.get_online_status(p_user_ids uuid[])
returns table(user_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  with requested as (
    select distinct requested_id as id
    from unnest(coalesce(p_user_ids, array[]::uuid[])) as requested_id
    where requested_id is not null
    limit 100
  )
  select target.id
  from requested target
  join public.profiles p on p.id = target.id
  join public.user_presence presence
    on presence.user_id = target.id
   and presence.last_heartbeat_at > now() - interval '90 seconds'
  where auth.uid() is not null
    and public.is_age_verified(auth.uid())
    and target.id <> auth.uid()
    and p.show_online_status = true
    and public.is_age_verified(target.id)
    and public.has_active_profile_consent(target.id)
    and not exists (
      select 1 from public.blocks b
      where (b.blocker_id = auth.uid() and b.blocked_id = target.id)
         or (b.blocker_id = target.id and b.blocked_id = auth.uid())
    )
    and (
      exists (
        select 1
        from public.likes mine
        join public.likes theirs
          on theirs.sender_id = target.id
         and theirs.recipient_id = auth.uid()
        where mine.sender_id = auth.uid()
          and mine.recipient_id = target.id
      )
      or exists (
        select 1
        from public.relationships r
        where r.status = 'active'
          and (
            (r.initiator_id = auth.uid() and r.invitee_id = target.id)
            or (r.initiator_id = target.id and r.invitee_id = auth.uid())
          )
      )
    );
$$;

revoke all on function public.set_my_online_presence() from public, anon;
revoke all on function public.clear_my_online_presence() from public, anon;
revoke all on function public.get_online_status(uuid[]) from public, anon;
grant execute on function public.set_my_online_presence() to authenticated;
grant execute on function public.clear_my_online_presence() to authenticated;
grant execute on function public.get_online_status(uuid[]) to authenticated;

comment on table public.user_presence is
  'One expiring online heartbeat per account. No activity history; rows become invisible after 90 seconds without refresh.';
comment on column public.profiles.show_online_status is
  'Whether this member consents to show a simple online indicator to mutual Connect matches and active relationship partners.';

-- ===== supabase/migrations/20261210231000_role_governed_online_visibility.sql =====

-- The old profile-wide switch is intentionally removed: visibility is relationship- and role-specific.
alter table public.profiles drop column if exists show_online_status;

create table if not exists public.relationship_presence_preferences (
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  visible_user_id uuid not null references auth.users(id) on delete cascade,
  enabled boolean not null default false,
  updated_at timestamptz not null default now(),
  primary key (relationship_id, visible_user_id)
);
alter table public.relationship_presence_preferences enable row level security;
revoke all on table public.relationship_presence_preferences from public, anon, authenticated;

create or replace function public.set_relationship_online_visibility(p_relationship_id uuid,p_enabled boolean)
returns boolean language plpgsql security definer set search_path = '' as $$
declare rel public.relationships%rowtype; my_role text;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 select * into rel from public.relationships r where r.id=p_relationship_id and r.status='active'
 and auth.uid() in (r.initiator_id,r.invitee_id);
 if not found then raise exception 'Active relationship required'; end if;
 my_role:=case when rel.initiator_id=auth.uid() then rel.initiator_relation_role else rel.invitee_relation_role end;
 if my_role not in ('dominant','undefined') then raise exception 'Only a Dominant or Undefined participant may control their own online visibility'; end if;
 if not public.is_age_verified(auth.uid()) or not public.has_active_profile_consent(auth.uid()) then raise exception 'Active profile consent and age verification required'; end if;
 if p_enabled then
  insert into public.relationship_presence_preferences(relationship_id,visible_user_id,enabled,updated_at)
  values(p_relationship_id,auth.uid(),true,now())
  on conflict(relationship_id,visible_user_id) do update set enabled=true,updated_at=now();
 else
  delete from public.relationship_presence_preferences where relationship_id=p_relationship_id and visible_user_id=auth.uid();
 end if;
 return true;
end; $$;

create or replace function public.set_my_online_presence()
returns boolean language plpgsql security definer set search_path = '' as $$
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not public.is_age_verified(auth.uid()) or not public.has_active_profile_consent(auth.uid())
 or not exists(select 1 from public.relationship_presence_preferences pref join public.relationships r on r.id=pref.relationship_id
 where pref.visible_user_id=auth.uid() and pref.enabled=true and r.status='active'
 and ((r.initiator_id=auth.uid() and r.initiator_relation_role in ('dominant','undefined'))
   or (r.invitee_id=auth.uid() and r.invitee_relation_role in ('dominant','undefined')))) then
 delete from public.user_presence where user_id=auth.uid(); return false;
 end if;
 insert into public.user_presence(user_id,last_heartbeat_at) values(auth.uid(),clock_timestamp())
 on conflict(user_id) do update set last_heartbeat_at=excluded.last_heartbeat_at;
 return true;
end; $$;

create or replace function public.get_online_status(p_user_ids uuid[])
returns table(user_id uuid) language sql stable security definer set search_path = '' as $$
 with requested as(select distinct requested_id as id from unnest(coalesce(p_user_ids,array[]::uuid[])) as requested_id where requested_id is not null limit 100)
 select target.id from requested target
 join public.user_presence presence on presence.user_id=target.id and presence.last_heartbeat_at>now()-interval '90 seconds'
 where auth.uid() is not null and public.is_age_verified(auth.uid()) and target.id<>auth.uid()
 and public.is_age_verified(target.id) and public.has_active_profile_consent(target.id)
 and not exists(select 1 from public.blocks b where (b.blocker_id=auth.uid() and b.blocked_id=target.id) or (b.blocker_id=target.id and b.blocked_id=auth.uid()))
 and exists(select 1 from public.relationships r join public.relationship_presence_preferences pref on pref.relationship_id=r.id and pref.visible_user_id=target.id and pref.enabled=true
 where r.status='active' and ((r.initiator_id=auth.uid() and r.invitee_id=target.id) or (r.initiator_id=target.id and r.invitee_id=auth.uid()))
 and ((r.initiator_id=target.id and r.initiator_relation_role in ('dominant','undefined')) or (r.invitee_id=target.id and r.invitee_relation_role in ('dominant','undefined'))));
$$;
create or replace function public.get_my_online_visibility()
returns table(relationship_id uuid, enabled boolean)
language sql stable security definer set search_path = ''
as $$
 select pref.relationship_id,pref.enabled
 from public.relationship_presence_preferences pref
 join public.relationships r on r.id=pref.relationship_id
 where pref.visible_user_id=auth.uid()
   and r.status='active'
   and auth.uid() in (r.initiator_id,r.invitee_id);
$$;

-- A role change away from Top/Undefined revokes that participant's previous
-- online opt-in for this relationship. Returning to Top later requires a fresh choice.
create or replace function public.clear_online_visibility_when_role_changes()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
 if new.initiator_relation_role is distinct from old.initiator_relation_role
    and coalesce(new.initiator_relation_role,'undefined') not in ('dominant','undefined') then
   delete from public.relationship_presence_preferences
   where relationship_id=new.id and visible_user_id=new.initiator_id;
 end if;
 if new.invitee_relation_role is distinct from old.invitee_relation_role
    and coalesce(new.invitee_relation_role,'undefined') not in ('dominant','undefined') then
   delete from public.relationship_presence_preferences
   where relationship_id=new.id and visible_user_id=new.invitee_id;
 end if;
 return new;
end;
$$;

drop trigger if exists clear_online_visibility_when_role_changes on public.relationships;
create trigger clear_online_visibility_when_role_changes
after update of initiator_relation_role,invitee_relation_role on public.relationships
for each row execute function public.clear_online_visibility_when_role_changes();
revoke all on function public.clear_online_visibility_when_role_changes() from public,anon,authenticated;

revoke all on function public.get_my_online_visibility() from public,anon;
grant execute on function public.get_my_online_visibility() to authenticated;

revoke all on function public.set_relationship_online_visibility(uuid,boolean) from public,anon;
grant execute on function public.set_relationship_online_visibility(uuid,boolean) to authenticated;
revoke all on function public.set_my_online_presence() from public,anon;
grant execute on function public.set_my_online_presence() to authenticated;
revoke all on function public.get_online_status(uuid[]) from public,anon;
grant execute on function public.get_online_status(uuid[]) to authenticated;

-- ===== supabase/migrations/20261210232000_top_governed_relationship_pause.sql =====

-- Pause and resume are Top-controlled; either participant can always end a relationship.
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
  elsif old.status = 'active' and new.status = 'paused' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can change its state'; end if;
    if not (
      (auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (
        coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined'
        and auth.uid() in (old.initiator_id,old.invitee_id)
      )
    ) then raise exception 'Only the assigned Top or a participant in an undecided relationship may pause it'; end if;
  elsif old.status = 'active' and new.status = 'ended' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can end it'; end if;
    new.ended_at := now();
  elsif old.status = 'paused' and new.status = 'active' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can resume it'; end if;
    if not (
      (auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (
        coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined'
        and auth.uid() in (old.initiator_id,old.invitee_id)
      )
    ) then raise exception 'Only the assigned Top or a participant in an undecided relationship may resume it'; end if;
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

-- ===== supabase/migrations/20261210233000_undecided_permission_clarification.sql =====

-- Preserve permission-request clarification when a relationship returns to the undecided phase.
-- The requester may revise their own pending clarification as a Sub/Slave in an
-- assigned relationship, or as either participant while both roles are undefined.
create or replace function public.revise_relationship_permission_request(
  target_request_id uuid,
  follow_up text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  req public.relationship_permission_requests;
  rel public.relationships;
  my_role text;
  other_role text;
  both_undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if length(btrim(coalesce(follow_up,''))) not between 3 and 1200 then
    raise exception 'A follow-up explanation is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'clarification_requested' or req.requested_by<>auth.uid() then
    raise exception 'This request is not awaiting your clarification';
  end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  both_undecided:=coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined';
  if not (
    (coalesce(my_role,'undefined') in ('sub','slave') and coalesce(other_role,'undefined')='dominant')
    or both_undecided
  ) then
    raise exception 'Only the assigned Sub/Slave or a participant in an undecided relationship can clarify this request';
  end if;
  update public.relationship_permission_requests
    set requester_follow_up=btrim(follow_up),followed_up_at=now(),status='pending'
    where id=req.id;
  return 'pending';
end;
$$;

revoke all on function public.revise_relationship_permission_request(uuid,text) from public,anon;
grant execute on function public.revise_relationship_permission_request(uuid,text) to authenticated;

-- ===== supabase/migrations/20261210234000_supersede_permission_requests_on_role_change.sql =====

-- Close open permission requests when a mutually approved role change is applied.
-- Requests are role-contextual: carrying them across a role transition could leave
-- a request actionable by the wrong participant or strand it without an authorized decider.
alter table public.relationship_permission_requests
  drop constraint if exists relationship_permission_requests_status_check;
alter table public.relationship_permission_requests
  add constraint relationship_permission_requests_status_check check (
    status in ('pending','approved','declined','clarification_requested','withdrawn','superseded')
  );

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

  update public.relationship_permission_requests
    set status='superseded',
        responded_at=now(),
        response_note='Lukket automatisk, fordi rollefordelingen blev ændret.'
    where relationship_id=rel.id
      and status in ('pending','clarification_requested');

  update public.relationship_role_change_requests
    set applied_at=now()
    where id=req.id;
  return 'approved';
end;
$$;

revoke all on function public.respond_relationship_role_change(uuid,text) from public,anon;
grant execute on function public.respond_relationship_role_change(uuid,text) to authenticated;

-- ===== supabase/migrations/20261210235000_consistent_permission_request_lock_order.sql =====

-- Keep permission-request and role-change transactions on one lock order.
-- Role changes lock the relationship before superseding its open requests. Permission
-- decisions and clarification updates must do the same to avoid a relationship/request
-- row deadlock when both actions happen at nearly the same time.
create or replace function public.respond_relationship_permission(
  target_request_id uuid,
  decision text,
  response_note text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  req public.relationship_permission_requests;
  rel public.relationships;
  my_role text;
  other_role text;
  next_status text;
  both_undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('approve','decline','clarification') then
    raise exception 'Unsupported permission decision';
  end if;
  if length(coalesce($3,''))>500
     or (decision='clarification' and length(btrim(coalesce($3,'')))<3) then
    raise exception 'A short clarification note is required';
  end if;

  select * into req from public.relationship_permission_requests
    where id=target_request_id;
  if not found then raise exception 'Permission request is no longer pending'; end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or req.requested_by not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'pending' or req.relationship_id<>rel.id then
    raise exception 'Permission request is no longer pending';
  end if;

  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  both_undecided:=coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined';
  if not (
      (coalesce(my_role,'undefined')='dominant' and coalesce(other_role,'undefined') in ('sub','slave'))
      or both_undecided
    ) or auth.uid()=req.requested_by then
    raise exception 'Only the assigned Top or an undecided participant can decide this request';
  end if;
  next_status:=case decision
    when 'approve' then 'approved'
    when 'decline' then 'declined'
    else 'clarification_requested' end;
  update public.relationship_permission_requests
    set status=next_status,response_note=nullif(btrim(coalesce($3,'')), ''),
        responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  return next_status;
end;
$$;

create or replace function public.revise_relationship_permission_request(
  target_request_id uuid,
  follow_up text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  req public.relationship_permission_requests;
  rel public.relationships;
  my_role text;
  other_role text;
  both_undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if length(btrim(coalesce($2,''))) not between 3 and 1200 then
    raise exception 'A follow-up explanation is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id;
  if not found then raise exception 'This request is not awaiting your clarification'; end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'clarification_requested'
     or req.requested_by<>auth.uid() or req.relationship_id<>rel.id then
    raise exception 'This request is not awaiting your clarification';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  both_undecided:=coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined';
  if not (
    (coalesce(my_role,'undefined') in ('sub','slave') and coalesce(other_role,'undefined')='dominant')
    or both_undecided
  ) then
    raise exception 'Only the assigned Sub/Slave or a participant in an undecided relationship can clarify this request';
  end if;
  update public.relationship_permission_requests
    set requester_follow_up=btrim($2),followed_up_at=now(),status='pending'
    where id=req.id;
  return 'pending';
end;
$$;

revoke all on function public.respond_relationship_permission(uuid,text,text) from public,anon;
revoke all on function public.revise_relationship_permission_request(uuid,text) from public,anon;
grant execute on function public.respond_relationship_permission(uuid,text,text) to authenticated;
grant execute on function public.revise_relationship_permission_request(uuid,text) to authenticated;

-- ===== supabase/migrations/20261211001000_consistent_role_change_lock_order.sql =====

-- Keep role-change approval on the same relationship-first lock order
-- used by permission requests and role-change proposal creation. This avoids
-- a request-row/relationship-row deadlock during concurrent actions.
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
  target_relationship_id uuid;
  req public.relationship_role_change_requests;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if response not in ('approve','decline','cancel') then
    raise exception 'Unsupported response';
  end if;

  -- Read the parent identifier without taking the request lock. All writers
  -- then lock the relationship first, followed by the request row.
  select relationship_id into target_relationship_id
  from public.relationship_role_change_requests
  where id=target_request_id;
  if not found then raise exception 'Role change request is no longer pending'; end if;

  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;

  select * into req from public.relationship_role_change_requests
    where id=target_request_id
      and relationship_id=rel.id
    for update;
  if not found or req.status <> 'pending' then
    raise exception 'Role change request is no longer pending';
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

  -- Open permission requests belong to the previous role pairing.
  update public.relationship_permission_requests
    set status='superseded',
        responded_at=now(),
        response_note='Lukket automatisk, fordi rollefordelingen blev ændret.'
    where relationship_id=rel.id
      and status in ('pending','clarification_requested');

  update public.relationship_role_change_requests
    set applied_at=now()
    where id=req.id;
  return 'approved';
end;
$$;

revoke all on function public.respond_relationship_role_change(uuid,text) from public,anon;
grant execute on function public.respond_relationship_role_change(uuid,text) to authenticated;

-- ===== supabase/migrations/20261211002000_relationship_state_realtime.sql =====

-- Publish relationship state changes so both participants' DYNAMIC views
-- can refresh role assignments, pause/resume state and relationship status.
do $$
begin
  if exists (select 1 from pg_publication where pubname='supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname='supabase_realtime'
         and schemaname='public'
         and tablename='relationships'
     ) then
    execute 'alter publication supabase_realtime add table public.relationships';
  end if;
end;
$$;

-- ===== supabase/migrations/20261211003000_profile_photo_block_access.sql =====

-- Keep Storage policy checks behind one narrowly scoped SECURITY DEFINER
-- helper. The underlying age/consent helpers are intentionally not executable
-- by authenticated clients directly.
create or replace function public.can_read_profile_photo(owner_path text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    auth.uid() is not null
    and case
      when owner_path ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      then (
        owner_path::uuid = auth.uid()
        or (
          public.is_age_verified(auth.uid())
          and exists (
            select 1
            from public.profiles p
            where p.id = owner_path::uuid
              and p.is_visible = true
              and public.is_age_verified(p.id)
              and public.has_active_profile_consent(p.id)
          )
          and not exists (
            select 1
            from public.blocks b
            where (b.blocker_id = auth.uid() and b.blocked_id = owner_path::uuid)
               or (b.blocker_id = owner_path::uuid and b.blocked_id = auth.uid())
          )
        )
      )
      else false
    end;
$$;

revoke all on function public.can_read_profile_photo(text) from public, anon;
grant execute on function public.can_read_profile_photo(text) to authenticated;

drop policy if exists "DOMINUS profile photos read" on storage.objects;
create policy "DOMINUS profile photos read"
on storage.objects for select to authenticated
using (
  bucket_id = 'profile-photos'
  and public.can_read_profile_photo(split_part(name,'/',1))
);

-- ===== supabase/migrations/20261211004000_private_relationship_galleries.sql =====

-- Private member galleries with relationship-scoped, asymmetric access.
create table if not exists public.private_gallery_items (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  object_path text not null unique,
  caption text not null default '' check (char_length(caption) <= 300),
  content_type text not null check (content_type in ('image/jpeg','image/png','image/webp')),
  byte_size bigint not null check (byte_size > 0 and byte_size <= 10485760),
  created_at timestamptz not null default now(),
  constraint private_gallery_path_owner check (split_part(object_path,'/',1)=owner_id::text),
  constraint private_gallery_path_id check (split_part(split_part(object_path,'/',2),'.',1)=id::text)
);
create index if not exists private_gallery_items_owner_created_idx
  on public.private_gallery_items(owner_id,created_at desc);

create table if not exists public.relationship_gallery_permissions (
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  owner_id uuid not null references auth.users(id) on delete cascade,
  viewer_id uuid not null references auth.users(id) on delete cascade,
  enabled boolean not null default false,
  updated_at timestamptz not null default now(),
  primary key (relationship_id,owner_id,viewer_id),
  constraint gallery_permission_distinct_users check (owner_id <> viewer_id)
);
alter table public.private_gallery_items enable row level security;
alter table public.relationship_gallery_permissions enable row level security;

create or replace function public.can_view_private_gallery(p_owner_id uuid,p_relationship_id uuid)
returns boolean language plpgsql stable security definer set search_path = ''
as $$
declare rel public.relationships; viewer uuid := (select auth.uid()); owner_role text; viewer_role text;
begin
  if viewer is null then return false; end if;
  if viewer=p_owner_id then return true; end if;
  if p_relationship_id is null then return false; end if;
  if not public.is_age_verified(viewer) or not public.is_age_verified(p_owner_id) then return false; end if;
  if exists (select 1 from public.blocks b where
    (b.blocker_id=viewer and b.blocked_id=p_owner_id)
    or (b.blocker_id=p_owner_id and b.blocked_id=viewer)) then return false; end if;
  select * into rel from public.relationships r
   where r.id=p_relationship_id and r.status='active'
     and viewer in (r.initiator_id,r.invitee_id)
     and p_owner_id in (r.initiator_id,r.invitee_id);
  if not found then return false; end if;
  owner_role := case when p_owner_id=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  viewer_role := case when viewer=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  if owner_role in ('sub','slave') and viewer_role in ('dominant','undefined') then
    return coalesce((select gp.enabled from public.relationship_gallery_permissions gp
      where gp.relationship_id=rel.id and gp.owner_id=p_owner_id and gp.viewer_id=viewer),true);
  end if;
  return exists (
    select 1 from public.relationship_gallery_permissions gp
    where gp.relationship_id=rel.id and gp.owner_id=p_owner_id
      and gp.viewer_id=viewer and gp.enabled=true
  );
end;
$$;
revoke all on function public.can_view_private_gallery(uuid,uuid) from public,anon;
grant execute on function public.can_view_private_gallery(uuid,uuid) to authenticated;

create or replace function public.set_relationship_gallery_access(p_relationship_id uuid,p_enabled boolean)
returns boolean language plpgsql security definer set search_path = ''
as $$
declare rel public.relationships; other_user uuid; my_role text;
begin
  if (select auth.uid()) is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships r
   where r.id=p_relationship_id and r.status='active'
     and (select auth.uid()) in (r.initiator_id,r.invitee_id) for update;
  if not found then raise exception 'Active relationship required'; end if;
  other_user := case when (select auth.uid())=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  my_role := case when (select auth.uid())=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  if my_role not in ('dominant','undefined','sub','slave') then
    raise exception 'A valid relationship role is required';
  end if;
  insert into public.relationship_gallery_permissions(relationship_id,owner_id,viewer_id,enabled,updated_at)
  values(p_relationship_id,(select auth.uid()),other_user,p_enabled,now())
  on conflict (relationship_id,owner_id,viewer_id) do update
    set enabled=excluded.enabled,updated_at=now();
  return true;
end;
$$;
revoke all on function public.set_relationship_gallery_access(uuid,boolean) from public,anon;
grant execute on function public.set_relationship_gallery_access(uuid,boolean) to authenticated;

create or replace function public.can_read_private_gallery_object(p_path text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.private_gallery_items i
    where i.object_path=p_path
      and (
        i.owner_id=(select auth.uid())
        or exists (
          select 1 from public.relationships r
          where r.status='active' and (select auth.uid()) in (r.initiator_id,r.invitee_id)
            and i.owner_id in (r.initiator_id,r.invitee_id)
            and public.can_view_private_gallery(i.owner_id,r.id)
        )
      )
  );
$$;
revoke all on function public.can_read_private_gallery_object(text) from public,anon;
grant execute on function public.can_read_private_gallery_object(text) to authenticated;

drop policy if exists "Private gallery items read" on public.private_gallery_items;
create policy "Private gallery items read" on public.private_gallery_items
 for select to authenticated using (
   owner_id=(select auth.uid())
   or exists (select 1 from public.relationships r
     where r.status='active' and (select auth.uid()) in (r.initiator_id,r.invitee_id)
       and owner_id in (r.initiator_id,r.invitee_id)
       and public.can_view_private_gallery(owner_id,r.id))
 );
drop policy if exists "Private gallery items insert own" on public.private_gallery_items;
create policy "Private gallery items insert own" on public.private_gallery_items
 for insert to authenticated with check (
   owner_id=(select auth.uid()) and public.is_age_verified((select auth.uid()))
   and split_part(object_path,'/',1)=(select auth.uid())::text
 );
drop policy if exists "Private gallery items update own" on public.private_gallery_items;
create policy "Private gallery items update own" on public.private_gallery_items
 for update to authenticated using (owner_id=(select auth.uid()))
 with check (owner_id=(select auth.uid()) and split_part(object_path,'/',1)=(select auth.uid())::text);
drop policy if exists "Private gallery items delete own" on public.private_gallery_items;
create policy "Private gallery items delete own" on public.private_gallery_items
 for delete to authenticated using (owner_id=(select auth.uid()));

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('private-galleries','private-galleries',false,10485760,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public=false,file_size_limit=10485760,allowed_mime_types=array['image/jpeg','image/png','image/webp'];

drop policy if exists "Private gallery upload own" on storage.objects;
create policy "Private gallery upload own" on storage.objects
 for insert to authenticated with check (
   bucket_id='private-galleries' and split_part(name,'/',1)=(select auth.uid())::text
   and public.is_age_verified((select auth.uid()))
 );
drop policy if exists "Private gallery read authorized" on storage.objects;
create policy "Private gallery read authorized" on storage.objects
 for select to authenticated using (
   bucket_id='private-galleries' and public.can_read_private_gallery_object(name)
 );
drop policy if exists "Private gallery delete own" on storage.objects;
create policy "Private gallery delete own" on storage.objects
 for delete to authenticated using (
   bucket_id='private-galleries' and split_part(name,'/',1)=(select auth.uid())::text
 );

create policy "Private gallery permission owner reads" on public.relationship_gallery_permissions
 for select to authenticated using (owner_id=(select auth.uid()));

-- Role changes invalidate previous gallery decisions. New role pairings must
-- establish their own access state; default Sub/Slave-to-Dominant access is
-- then recalculated by can_view_private_gallery.
create or replace function public.reset_relationship_gallery_permissions_on_role_change()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if old.initiator_relation_role is distinct from new.initiator_relation_role
     or old.invitee_relation_role is distinct from new.invitee_relation_role then
    delete from public.relationship_gallery_permissions
      where relationship_id=new.id;
  end if;
  return new;
end;
$$;
revoke all on function public.reset_relationship_gallery_permissions_on_role_change() from public,anon;
drop trigger if exists reset_relationship_gallery_permissions_on_role_change on public.relationships;
create trigger reset_relationship_gallery_permissions_on_role_change
after update of initiator_relation_role,invitee_relation_role on public.relationships
for each row execute function public.reset_relationship_gallery_permissions_on_role_change();

-- ===== supabase/migrations/20261211005000_private_gallery_api_grants.sql =====

-- Explicit least-privilege API grants for private relationship galleries.
-- RLS controls rows; these grants control which operations authenticated users may attempt.

revoke all on table public.private_gallery_items,
  public.relationship_gallery_permissions
from public, anon, authenticated;

-- Members manage gallery metadata for their own items; RLS enforces ownership
-- and relationship visibility for each operation.
grant select, insert, update, delete
  on table public.private_gallery_items to authenticated;

-- Permission decisions are readable only by the gallery owner under RLS.
-- Writes remain available solely through set_relationship_gallery_access().
grant select
  on table public.relationship_gallery_permissions to authenticated;

revoke all on function public.can_view_private_gallery(uuid,uuid) from public, anon;
grant execute on function public.can_view_private_gallery(uuid,uuid) to authenticated;

revoke all on function public.set_relationship_gallery_access(uuid,boolean) from public, anon;
grant execute on function public.set_relationship_gallery_access(uuid,boolean) to authenticated;

revoke all on function public.can_read_private_gallery_object(text) from public, anon;
grant execute on function public.can_read_private_gallery_object(text) to authenticated;

-- ===== supabase/migrations/20261211005100_private_gallery_age_check_helper.sql =====

-- Keep age-assurance internals private while allowing gallery upload policies
-- to evaluate the signed-in user's self-declaration safely.
create or replace function public.can_upload_private_gallery()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
    and public.is_age_verified((select auth.uid()));
$$;

revoke all on function public.can_upload_private_gallery() from public, anon;
grant execute on function public.can_upload_private_gallery() to authenticated;

drop policy if exists "Private gallery items insert own" on public.private_gallery_items;
create policy "Private gallery items insert own" on public.private_gallery_items
 for insert to authenticated with check (
   owner_id=(select auth.uid())
   and public.can_upload_private_gallery()
   and split_part(object_path,'/',1)=(select auth.uid())::text
 );

drop policy if exists "Private gallery upload own" on storage.objects;
create policy "Private gallery upload own" on storage.objects
 for insert to authenticated with check (
   bucket_id='private-galleries'
   and split_part(name,'/',1)=(select auth.uid())::text
   and public.can_upload_private_gallery()
 );

-- ===== supabase/migrations/20261211005200_private_gallery_age_check_inline.sql =====

-- Evaluate the private gallery upload age gate without exposing the
-- restricted age-assurance helper to browser roles.
create or replace function public.can_upload_private_gallery()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1
      from public.age_assurance aa
      where aa.user_id = (select auth.uid())
        and aa.status = 'verified'
        and (aa.expires_at is null or aa.expires_at > now())
    );
$$;

revoke all on function public.can_upload_private_gallery() from public, anon;
grant execute on function public.can_upload_private_gallery() to authenticated;

-- ===== supabase/migrations/20261211005300_storage_policy_scoped_age_checks.sql =====

-- Storage policies are evaluated across every object in the shared bucket table.
-- Keep profile-photo checks behind narrowly scoped helpers so private-gallery
-- operations never need direct browser EXECUTE on age/consent internals.
create or replace function public.can_upload_profile_photo()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1 from public.age_assurance aa
      where aa.user_id = (select auth.uid())
        and aa.status = 'verified'
        and (aa.expires_at is null or aa.expires_at > now())
    )
    and exists (
      select 1 from public.profile_consents pc
      where pc.user_id = (select auth.uid())
        and pc.purpose = 'sensitive_profile'
        and pc.withdrawn_at is null
    );
$$;

drop policy if exists "DOMINUS profile photos read" on storage.objects;
drop function if exists public.can_read_profile_photo(text);

create function public.can_read_profile_photo(owner_path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when (select auth.uid()) is null then false
    when owner_path = (select auth.uid())::text then true
    else
      exists (
        select 1 from public.age_assurance viewer_age
        where viewer_age.user_id::text = (select auth.uid())::text
          and viewer_age.status = 'verified'
          and (viewer_age.expires_at is null or viewer_age.expires_at > now())
      )
      and exists (
        select 1 from public.age_assurance owner_age
        where owner_age.user_id::text = owner_path
          and owner_age.status = 'verified'
          and (owner_age.expires_at is null or owner_age.expires_at > now())
      )
      and exists (
        select 1 from public.profiles p
        where p.id::text = owner_path and p.is_visible = true
      )
      and exists (
        select 1 from public.profile_consents pc
        where pc.user_id::text = owner_path
          and pc.purpose = 'sensitive_profile'
          and pc.withdrawn_at is null
      )
      and not exists (
        select 1 from public.blocks b
        where (b.blocker_id::text = (select auth.uid())::text and b.blocked_id::text = owner_path)
           or (b.blocker_id::text = owner_path and b.blocked_id::text = (select auth.uid())::text)
      )
  end;
$$;

revoke all on function public.can_upload_profile_photo() from public, anon;
revoke all on function public.can_read_profile_photo(text) from public, anon;
grant execute on function public.can_upload_profile_photo() to authenticated;
grant execute on function public.can_read_profile_photo(text) to authenticated;

drop policy if exists "DOMINUS profile photos upload" on storage.objects;
create policy "DOMINUS profile photos upload" on storage.objects
 for insert to authenticated with check (
   bucket_id='profile-photos'
   and split_part(name,'/',1)=(select auth.uid())::text
   and public.can_upload_profile_photo()
 );

drop policy if exists "DOMINUS profile photos read" on storage.objects;
create policy "DOMINUS profile photos read" on storage.objects
 for select to authenticated using (
   bucket_id='profile-photos'
   and public.can_read_profile_photo(split_part(name,'/',1))
 );

-- ===== supabase/migrations/20261211010000_points_and_ask_permission_controls.sql =====

-- DOMINUS: consent-led point system and permission-to-ask chat mode.
-- Settings are part of a ruleset proposal and become effective only after
-- the assigned Sub/Slave explicitly accepts that ruleset.

alter table public.relationship_rulesets
  add column if not exists control_settings jsonb not null default '{
    "points":{"enabled":false,"reset_period":"never","timezone":"Europe/Copenhagen","punishment_threshold":-10,"reward_threshold":100,"punishments":["skammekrog","write_list","extra_roulette","lower_message_limit","hide_online","lock_gallery","apology_letter","recovery_task"],"rewards":["extra_messages","gallery_access_offer","special_task"]},
    "ask_permission":{"enabled":false,"request_expiry_hours":24,"cooldown_minutes":60}
  }'::jsonb;

alter table public.relationships
  add column if not exists submissive_silence_remaining_seconds integer;

create or replace function public.guard_relationship_control_settings()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  points jsonb;
  ask_mode jsonb;
begin
  if tg_op='UPDATE' and new.control_settings is not distinct from old.control_settings then
    return new;
  end if;

  if tg_op='INSERT' and new.control_settings='{
    "points":{"enabled":false,"reset_period":"never","timezone":"Europe/Copenhagen","punishment_threshold":-10,"reward_threshold":100,"punishments":["skammekrog","write_list","extra_roulette","lower_message_limit","hide_online","lock_gallery","apology_letter","recovery_task"],"rewards":["extra_messages","gallery_access_offer","special_task"]},
    "ask_permission":{"enabled":false,"request_expiry_hours":24,"cooldown_minutes":60}
  }'::jsonb then
    return new;
  end if;

  if new.control_settings is null or jsonb_typeof(new.control_settings) is distinct from 'object'
     or not (new.control_settings ?& array['points','ask_permission'])
     or (new.control_settings - array['points','ask_permission']::text[])<>'{}'::jsonb then
    raise exception 'Invalid relationship control settings';
  end if;
  points:=new.control_settings->'points';
  ask_mode:=new.control_settings->'ask_permission';
  if jsonb_typeof(points) is distinct from 'object'
     or jsonb_typeof(ask_mode) is distinct from 'object'
     or jsonb_typeof(points->'enabled') is distinct from 'boolean'
     or jsonb_typeof(ask_mode->'enabled') is distinct from 'boolean'
     or points->>'reset_period' is null
     or points->>'reset_period' not in ('never','day','week','month','year')
     or points->>'timezone' is null
     or not exists(select 1 from pg_timezone_names z where z.name=points->>'timezone')
     or jsonb_typeof(points->'punishment_threshold') is distinct from 'number'
     or (points->>'punishment_threshold')::numeric<>trunc((points->>'punishment_threshold')::numeric)
     or (points->>'punishment_threshold')::numeric not between -10000 and -1
     or jsonb_typeof(points->'reward_threshold') is distinct from 'number'
     or (points->>'reward_threshold')::numeric<>trunc((points->>'reward_threshold')::numeric)
     or (points->>'reward_threshold')::numeric not between 1 and 10000
     or jsonb_typeof(points->'punishments') is distinct from 'array'
     or jsonb_typeof(points->'rewards') is distinct from 'array'
     or jsonb_typeof(ask_mode->'request_expiry_hours') is distinct from 'number'
     or (ask_mode->>'request_expiry_hours')::numeric<>trunc((ask_mode->>'request_expiry_hours')::numeric)
     or (ask_mode->>'request_expiry_hours')::numeric not between 1 and 72
     or jsonb_typeof(ask_mode->'cooldown_minutes') is distinct from 'number'
     or (ask_mode->>'cooldown_minutes')::numeric<>trunc((ask_mode->>'cooldown_minutes')::numeric)
     or (ask_mode->>'cooldown_minutes')::numeric not between 15 and 1440 then
    raise exception 'Invalid point thresholds, reset settings, timezone, catalogue or ask-mode limits';
  end if;
  if exists (
    select 1 from jsonb_array_elements_text(points->'punishments') v
    where v not in ('skammekrog','write_list','extra_roulette','lower_message_limit','hide_online','lock_gallery','apology_letter','recovery_task')
  ) or exists (
    select 1 from jsonb_array_elements_text(points->'rewards') v
    where v not in ('extra_messages','gallery_access_offer','special_task')
  ) then
    raise exception 'Unsupported point catalogue item';
  end if;

  select * into rel from public.relationships r where r.id=new.relationship_id;
  if not found or rel.status<>'active'
     or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id)
     or new.created_by is distinct from auth.uid()
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant'
        and rel.invitee_id=new.assigned_to and rel.invitee_relation_role in ('sub','slave'))
       or
       (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant'
        and rel.initiator_id=new.assigned_to and rel.initiator_relation_role in ('sub','slave'))
     ) then
    raise exception 'Only the assigned Top may configure relationship controls for a Sub/Slave';
  end if;
  if tg_op='UPDATE' and old.status not in ('draft','changes_requested') then
    raise exception 'Control settings can only be changed in a draft ruleset';
  end if;
  return new;
end;
$$;
drop trigger if exists relationship_rulesets_control_settings_guard on public.relationship_rulesets;
create trigger relationship_rulesets_control_settings_guard
before insert or update of control_settings on public.relationship_rulesets
for each row execute function public.guard_relationship_control_settings();
revoke all on function public.guard_relationship_control_settings() from public,anon,authenticated;
grant update (control_settings) on public.relationship_rulesets to authenticated;

create or replace function public.current_relationship_control_settings(target_relationship_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not public.is_relationship_participant(target_relationship_id) then
    raise exception 'Relationship participant access required';
  end if;
  return coalesce((
    select rs.control_settings
    from public.relationship_rulesets rs
    where rs.relationship_id=target_relationship_id
      and rs.mode='remote' and rs.status='accepted'
    order by rs.version desc,rs.accepted_at desc
    limit 1
  ),'{
    "points":{"enabled":false,"reset_period":"never","timezone":"Europe/Copenhagen","punishment_threshold":-10,"reward_threshold":100,"punishments":["skammekrog","write_list","extra_roulette","lower_message_limit","hide_online","lock_gallery","apology_letter","recovery_task"],"rewards":["extra_messages","gallery_access_offer","special_task"]},
    "ask_permission":{"enabled":false,"request_expiry_hours":24,"cooldown_minutes":60}
  }'::jsonb);
end;
$$;
revoke all on function public.current_relationship_control_settings(uuid) from public,anon;
grant execute on function public.current_relationship_control_settings(uuid) to authenticated;

create or replace function public.get_relationship_control_settings(target_relationship_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not public.is_relationship_participant(target_relationship_id) then
    raise exception 'Relationship participant access required';
  end if;
  return public.current_relationship_control_settings(target_relationship_id);
end;
$$;
revoke all on function public.get_relationship_control_settings(uuid) from public,anon;
grant execute on function public.get_relationship_control_settings(uuid) to authenticated;

create table if not exists public.relationship_control_pause_periods (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  paused_at timestamptz not null,
  resumed_at timestamptz,
  constraint relationship_control_pause_order check (resumed_at is null or resumed_at>=paused_at)
);
create unique index if not exists relationship_control_one_open_pause
  on public.relationship_control_pause_periods(relationship_id) where resumed_at is null;
alter table public.relationship_control_pause_periods enable row level security;
create policy relationship_control_pause_read on public.relationship_control_pause_periods
  for select to authenticated using (public.is_relationship_participant(relationship_id));
revoke all on public.relationship_control_pause_periods from public,anon,authenticated;
grant select on public.relationship_control_pause_periods to authenticated;

create or replace function public.relationship_points_period_key(target_relationship_id uuid, at_time timestamptz default clock_timestamp())
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  settings jsonb;
  reset_kind text;
  zone text;
  paused_total interval;
  effective_time timestamptz;
  local_time timestamp;
begin
  settings:=public.current_relationship_control_settings(target_relationship_id)->'points';
  reset_kind:=settings->>'reset_period';
  if reset_kind='never' then return 'all-time'; end if;
  zone:=settings->>'timezone';
  select coalesce(sum(least(coalesce(p.resumed_at,at_time),at_time)-p.paused_at),interval '0')
    into paused_total
  from public.relationship_control_pause_periods p
  where p.relationship_id=target_relationship_id and p.paused_at<at_time;
  effective_time:=at_time-coalesce(paused_total,interval '0');
  local_time:=effective_time at time zone zone;
  return case reset_kind
    when 'day' then to_char(local_time,'YYYY-MM-DD')
    when 'week' then to_char(date_trunc('week',local_time),'YYYY-MM-DD')
    when 'month' then to_char(local_time,'YYYY-MM')
    when 'year' then to_char(local_time,'YYYY')
    else 'all-time'
  end;
end;
$$;
revoke all on function public.relationship_points_period_key(uuid,timestamptz) from public,anon,authenticated;

create table if not exists public.relationship_point_entries (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  actor_id uuid not null references auth.users(id) on delete cascade,
  subject_id uuid not null references auth.users(id) on delete cascade,
  delta integer not null check (delta between -100 and 100 and delta<>0),
  reason text not null check (char_length(btrim(reason)) between 3 and 500),
  period_key text not null,
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists relationship_point_entries_period_idx
  on public.relationship_point_entries(relationship_id,period_key,created_at desc);
alter table public.relationship_point_entries enable row level security;
create policy relationship_point_entries_read on public.relationship_point_entries
  for select to authenticated using (public.is_relationship_participant(relationship_id));
revoke all on public.relationship_point_entries from public,anon,authenticated;
grant select on public.relationship_point_entries to authenticated;

create or replace function public.guard_relationship_point_entry_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op='UPDATE' then raise exception 'Point history is append-only; corrections require a new entry'; end if;
  if tg_op='DELETE' and pg_trigger_depth()<=1 then
    raise exception 'Point history is append-only';
  end if;
  return old;
end;
$$;
drop trigger if exists relationship_point_entries_immutable on public.relationship_point_entries;
create trigger relationship_point_entries_immutable
before update or delete on public.relationship_point_entries
for each row execute function public.guard_relationship_point_entry_immutable();
revoke all on function public.guard_relationship_point_entry_immutable() from public,anon,authenticated;

create table if not exists public.relationship_point_threshold_events (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  period_key text not null,
  threshold_kind text not null check (threshold_kind in ('punishment','reward')),
  threshold_value integer not null,
  resulting_balance integer not null,
  created_at timestamptz not null default clock_timestamp(),
  unique(relationship_id,period_key,threshold_kind)
);
alter table public.relationship_point_threshold_events enable row level security;
create policy relationship_point_threshold_events_read on public.relationship_point_threshold_events
  for select to authenticated using (public.is_relationship_participant(relationship_id));
revoke all on public.relationship_point_threshold_events from public,anon,authenticated;
grant select on public.relationship_point_threshold_events to authenticated;

create table if not exists public.relationship_point_actions (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  created_by uuid not null references auth.users(id) on delete cascade,
  subject_id uuid not null references auth.users(id) on delete cascade,
  action_type text not null check (action_type in ('punishment','reward')),
  action_code text not null,
  reason text not null check (char_length(btrim(reason)) between 3 and 500),
  action_config jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz,
  paused_at timestamptz,
  remaining_seconds integer,
  revoked_at timestamptz,
  constraint relationship_point_action_pause_state check (
    (paused_at is null and remaining_seconds is null)
    or (paused_at is not null and remaining_seconds is not null and remaining_seconds>=0)
  )
);
create index if not exists relationship_point_actions_active_idx
  on public.relationship_point_actions(relationship_id,subject_id,action_code,expires_at)
  where revoked_at is null;
alter table public.relationship_point_actions enable row level security;
create policy relationship_point_actions_read on public.relationship_point_actions
  for select to authenticated using (public.is_relationship_participant(relationship_id));
revoke all on public.relationship_point_actions from public,anon,authenticated;
grant select on public.relationship_point_actions to authenticated;

create or replace function public.has_active_relationship_point_action(target_relationship_id uuid,target_subject_id uuid,target_action_code text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists(
    select 1 from public.relationship_point_actions a
    where a.relationship_id=target_relationship_id and a.subject_id=target_subject_id
      and a.action_code=target_action_code and a.revoked_at is null
      and a.paused_at is null and a.expires_at>clock_timestamp()
  );
$$;
revoke all on function public.has_active_relationship_point_action(uuid,uuid,text) from public,anon,authenticated;

create or replace function public.get_relationship_points_state(target_relationship_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  settings jsonb;
  points_settings jsonb;
  period text;
  balance integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships r
   where r.id=target_relationship_id and auth.uid() in (r.initiator_id,r.invitee_id);
  if not found then raise exception 'Relationship participant access required'; end if;
  settings:=public.current_relationship_control_settings(target_relationship_id);
  points_settings:=settings->'points';
  period:=public.relationship_points_period_key(target_relationship_id);
  select coalesce(sum(e.delta),0)::integer into balance
    from public.relationship_point_entries e
    where e.relationship_id=target_relationship_id and e.period_key=period;
  return jsonb_build_object(
    'enabled',coalesce((points_settings->>'enabled')::boolean,false),
    'period_key',period,'balance',balance,
    'punishment_threshold',(points_settings->>'punishment_threshold')::integer,
    'reward_threshold',(points_settings->>'reward_threshold')::integer,
    'reset_period',points_settings->>'reset_period',
    'timezone',points_settings->>'timezone',
    'status_line',jsonb_build_object(
      'punishment_remaining',greatest(0,balance-(points_settings->>'punishment_threshold')::integer),
      'reward_remaining',greatest(0,(points_settings->>'reward_threshold')::integer-balance)
    )
  );
end;
$$;
revoke all on function public.get_relationship_points_state(uuid) from public,anon;
grant execute on function public.get_relationship_points_state(uuid) to authenticated;

create or replace function public.add_relationship_points(target_relationship_id uuid,target_delta integer,target_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  settings jsonb;
  ps jsonb;
  top_id uuid;
  bottom_id uuid;
  period text;
  before_balance integer;
  after_balance integer;
  entry_id uuid;
  threshold_id uuid;
  negative_threshold integer;
  positive_threshold integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_delta is null or target_delta=0 or target_delta not between -100 and 100
     or target_reason is null or char_length(btrim(target_reason)) not between 3 and 500 then
    raise exception 'A non-zero point change and a reason of 3-500 characters are required';
  end if;
  select * into rel from public.relationships r where r.id=target_relationship_id for update;
  if not found or rel.status<>'active' or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then raise exception 'An active, age-verified relationship is required'; end if;
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  else raise exception 'A defined Top/Sub relationship is required'; end if;
  if auth.uid()<>top_id then raise exception 'Only Top may award or deduct points'; end if;
  if (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) not in ('sub','slave') then
    raise exception 'The point recipient must hold the Sub/Slave role';
  end if;
  settings:=public.current_relationship_control_settings(target_relationship_id);
  ps:=settings->'points';
  if coalesce((ps->>'enabled')::boolean,false) is not true then raise exception 'The accepted ruleset has not enabled the point system'; end if;
  period:=public.relationship_points_period_key(target_relationship_id);
  select coalesce(sum(e.delta),0)::integer into before_balance
    from public.relationship_point_entries e where e.relationship_id=target_relationship_id and e.period_key=period;
  insert into public.relationship_point_entries(relationship_id,actor_id,subject_id,delta,reason,period_key)
  values(target_relationship_id,auth.uid(),bottom_id,target_delta,btrim(target_reason),period)
  returning id into entry_id;
  after_balance:=before_balance+target_delta;
  negative_threshold:=(ps->>'punishment_threshold')::integer;
  positive_threshold:=(ps->>'reward_threshold')::integer;

  if before_balance>negative_threshold and after_balance<=negative_threshold then
    insert into public.relationship_point_threshold_events(relationship_id,period_key,threshold_kind,threshold_value,resulting_balance)
    values(target_relationship_id,period,'punishment',negative_threshold,after_balance)
    on conflict(relationship_id,period_key,threshold_kind) do nothing
    returning id into threshold_id;
    if threshold_id is not null then
      perform public.enqueue_notification(top_id,bottom_id,target_relationship_id,null,'points_threshold',
        'Pointgrænse nået','Straffetærsklen er nået. Vælg eventuelt en konsekvens fra det accepterede katalog.','dynamic',
        'relationship_point_threshold_events',threshold_id,'points-threshold:'||threshold_id::text||':top');
      perform public.enqueue_notification(bottom_id,auth.uid(),target_relationship_id,null,'points_threshold',
        'Status på jeres pointsystem','En aftalt pointgrænse er nået. Top tager stilling til næste skridt.','dynamic',
        'relationship_point_threshold_events',threshold_id,'points-threshold:'||threshold_id::text||':bottom');
    end if;
  end if;
  if before_balance<positive_threshold and after_balance>=positive_threshold then
    threshold_id:=null;
    insert into public.relationship_point_threshold_events(relationship_id,period_key,threshold_kind,threshold_value,resulting_balance)
    values(target_relationship_id,period,'reward',positive_threshold,after_balance)
    on conflict(relationship_id,period_key,threshold_kind) do nothing
    returning id into threshold_id;
    if threshold_id is not null then
      perform public.enqueue_notification(top_id,auth.uid(),target_relationship_id,null,'points_threshold',
        'Belønningstærskel nået','Belønningstærsklen er nået. Vælg eventuelt en belønning fra det accepterede katalog.','dynamic',
        'relationship_point_threshold_events',threshold_id,'points-threshold:'||threshold_id::text||':top');
      perform public.enqueue_notification(bottom_id,auth.uid(),target_relationship_id,null,'points_threshold',
        'Status på jeres pointsystem','En aftalt pointgrænse er nået. Top tager stilling til næste skridt.','dynamic',
        'relationship_point_threshold_events',threshold_id,'points-threshold:'||threshold_id::text||':bottom');
    end if;
  end if;
  return jsonb_build_object('entry_id',entry_id,'balance',after_balance,'period_key',period);
end;
$$;
revoke all on function public.add_relationship_points(uuid,integer,text) from public,anon;
grant execute on function public.add_relationship_points(uuid,integer,text) to authenticated;

create or replace function public.apply_relationship_point_action(
  target_relationship_id uuid,target_action_type text,target_action_code text,
  target_reason text,target_duration_minutes integer,target_action_config jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  settings jsonb;
  ps jsonb;
  top_id uuid;
  bottom_id uuid;
  action_id uuid;
  action_end timestamptz;
  config_limit integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_action_type is null or target_action_type not in ('punishment','reward') or target_action_code is null
     or target_reason is null or char_length(btrim(target_reason)) not between 3 and 500
     or target_duration_minutes is null or target_duration_minutes not between 1 and 10080
     or target_action_config is null or jsonb_typeof(target_action_config)<>'object' then
    raise exception 'Invalid point action, reason or expiry';
  end if;
  if target_action_code='skammekrog' and (target_action_type<>'punishment' or target_duration_minutes>1440) then
    raise exception 'Skammekrog must be a punishment and cannot exceed 24 hours';
  end if;
  if target_action_code='lower_message_limit' then
    config_limit:=nullif(target_action_config->>'limit','')::integer;
    if target_action_type<>'punishment' or config_limit is null or config_limit not between 1 and 3 then raise exception 'A lower message limit must be between one and three'; end if;
  elsif target_action_code='extra_messages' then
    config_limit:=nullif(target_action_config->>'count','')::integer;
    if target_action_type<>'reward' or config_limit is null or config_limit not between 1 and 3 then raise exception 'Extra messages must be between one and three'; end if;
  end if;
  select * into rel from public.relationships r where r.id=target_relationship_id for update;
  if not found or rel.status<>'active' or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then raise exception 'An active, age-verified relationship is required'; end if;
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  else raise exception 'A defined Top/Sub relationship is required'; end if;
  if auth.uid()<>top_id then raise exception 'Only Top may apply point actions'; end if;
  if (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) not in ('sub','slave') then
    raise exception 'The action recipient must hold the Sub/Slave role';
  end if;
  settings:=public.current_relationship_control_settings(target_relationship_id);
  ps:=settings->'points';
  if coalesce((ps->>'enabled')::boolean,false) is not true then raise exception 'The accepted ruleset has not enabled the point system'; end if;
  if target_action_type='punishment' and not (ps->'punishments' ? target_action_code) then raise exception 'This punishment is not in the accepted catalogue'; end if;
  if target_action_type='reward' and not (ps->'rewards' ? target_action_code) then raise exception 'This reward is not in the accepted catalogue'; end if;
  action_end:=clock_timestamp()+make_interval(mins=>target_duration_minutes);
  insert into public.relationship_point_actions(relationship_id,created_by,subject_id,action_type,action_code,reason,action_config,expires_at)
  values(target_relationship_id,auth.uid(),bottom_id,target_action_type,target_action_code,btrim(target_reason),target_action_config,action_end)
  returning id into action_id;
  if target_action_code='skammekrog' then
    update public.relationships set submissive_silenced_until=greatest(coalesce(submissive_silenced_until,action_end),action_end)
    where id=target_relationship_id;
  end if;
  return action_id;
end;
$$;
revoke all on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) from public,anon;
grant execute on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) to authenticated;

create or replace function public.revoke_relationship_point_action(target_action_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  action_row public.relationship_point_actions%rowtype;
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into action_row from public.relationship_point_actions a where a.id=target_action_id for update;
  if not found or action_row.action_type<>'punishment' or action_row.revoked_at is not null then
    raise exception 'An active punishment was not found';
  end if;
  select * into rel from public.relationships r where r.id=action_row.relationship_id for update;
  if not found or rel.status<>'active'
     or not ((rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
          or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')) then
    raise exception 'Only Top may revoke a punishment in an active relationship';
  end if;
  update public.relationship_point_actions set revoked_at=clock_timestamp() where id=target_action_id;
  if action_row.action_code='skammekrog' and rel.submissive_silenced_until=action_row.expires_at then
    update public.relationships set submissive_silenced_until=null where id=rel.id;
  end if;
  return true;
end;
$$;
revoke all on function public.revoke_relationship_point_action(uuid) from public,anon;
grant execute on function public.revoke_relationship_point_action(uuid) to authenticated;

create or replace function public.record_relationship_control_pause()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  remaining integer;
begin
  if old.status='active' and new.status='paused' then
    insert into public.relationship_control_pause_periods(relationship_id,paused_at)
    values(new.id,clock_timestamp());
    remaining:=case when old.submissive_silenced_until>clock_timestamp()
      then greatest(0,ceil(extract(epoch from old.submissive_silenced_until-clock_timestamp()))::integer) else null end;
    update public.relationships
      set submissive_silence_remaining_seconds=remaining,
          submissive_silenced_until=null
    where id=new.id;
    update public.relationship_point_actions
      set paused_at=clock_timestamp(),
          remaining_seconds=greatest(0,ceil(extract(epoch from expires_at-clock_timestamp()))::integer),
          expires_at=null
    where relationship_id=new.id and revoked_at is null and paused_at is null
      and expires_at>clock_timestamp();
  elsif old.status='paused' and new.status='active' then
    update public.relationship_control_pause_periods
      set resumed_at=clock_timestamp()
    where relationship_id=new.id and resumed_at is null;
    update public.relationships
      set submissive_silenced_until=case
        when submissive_silence_remaining_seconds is not null
          then clock_timestamp()+make_interval(secs=>submissive_silence_remaining_seconds)
        else null end,
        submissive_silence_remaining_seconds=null
    where id=new.id;
    update public.relationship_point_actions
      set expires_at=clock_timestamp()+make_interval(secs=>remaining_seconds),
          paused_at=null,remaining_seconds=null
    where relationship_id=new.id and revoked_at is null and paused_at is not null;
  elsif new.status='ended' and old.status in ('active','paused') then
    if old.status='paused' then
      update public.relationship_control_pause_periods
        set resumed_at=clock_timestamp()
      where relationship_id=new.id and resumed_at is null;
    end if;
    update public.relationship_point_actions set revoked_at=clock_timestamp()
      where relationship_id=new.id and revoked_at is null;
    update public.relationships
      set submissive_silenced_until=null,submissive_silence_remaining_seconds=null
    where id=new.id;
  end if;
  return new;
end;
$$;
drop trigger if exists record_relationship_control_pause on public.relationships;
create trigger record_relationship_control_pause
after update of status on public.relationships
for each row execute function public.record_relationship_control_pause();
revoke all on function public.record_relationship_control_pause() from public,anon,authenticated;

-- Either participant may always pause. Resume remains governed by the existing
-- Top-controlled rule; either participant may always end the relationship.
create or replace function public.guard_relationship_state()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op='INSERT' then
    if new.initiator_id<>auth.uid() or new.status<>'pending'
       or new.accepted_at is not null or new.ended_at is not null then
      raise exception 'Relationship invitations must be created by the initiator in pending state';
    end if;
    return new;
  end if;
  if new.id is distinct from old.id or new.initiator_id is distinct from old.initiator_id
     or new.invitee_id is distinct from old.invitee_id or new.created_at is distinct from old.created_at then
    raise exception 'Relationship identity is immutable';
  end if;
  if new.initiator_relation_role is distinct from old.initiator_relation_role
     or new.invitee_relation_role is distinct from old.invitee_relation_role then
    if old.status='active' and new.status='active' then
      if not exists(select 1 from public.relationship_role_change_requests q
        where q.relationship_id=old.id and q.status='approved' and q.responded_by=auth.uid()
          and q.requested_by<>auth.uid() and q.applied_at is null
          and q.requested_initiator_role=new.initiator_relation_role
          and q.requested_invitee_role=new.invitee_relation_role) then
        raise exception 'A role change requires explicit approval by the other participant';
      end if;
    elsif old.status<>'pending' or new.status not in ('active','counter_proposed') or auth.uid()<>old.invitee_id then
      raise exception 'Only the invitee may set the final role pairing while accepting';
    end if;
  end if;
  if new.status=old.status then
    if new.accepted_at is distinct from old.accepted_at or new.ended_at is distinct from old.ended_at then
      raise exception 'Relationship timestamps are system-managed';
    end if;
    if (new.initiator_relation_role is distinct from old.initiator_relation_role
        or new.invitee_relation_role is distinct from old.invitee_relation_role) and old.status<>'active' then
      raise exception 'Relationship roles cannot change without an explicit response';
    end if;
    return new;
  end if;
  if old.status='pending' and new.status='active' then
    if auth.uid()<>old.invitee_id then raise exception 'Only the invitee can accept a relationship invitation'; end if;
    new.accepted_at:=now(); new.ended_at:=null;
  elsif old.status='pending' and new.status='counter_proposed' then
    if auth.uid()<>old.invitee_id then raise exception 'Only the invitee can counter a relationship invitation'; end if;
    new.accepted_at:=null; new.ended_at:=null;
  elsif old.status='counter_proposed' and new.status='active' then
    if auth.uid()<>old.initiator_id then raise exception 'Only the original proposer can accept a counterproposal'; end if;
    new.accepted_at:=now(); new.ended_at:=null;
  elsif old.status='pending' and new.status='declined' then
    if auth.uid()<>old.invitee_id then raise exception 'Only the invitee can decline a relationship invitation'; end if;
    new.accepted_at:=null; new.ended_at:=now();
  elsif old.status='counter_proposed' and new.status='declined' then
    if auth.uid() not in (old.initiator_id,old.invitee_id) then raise exception 'Only a relationship participant can decline a counterproposal'; end if;
    new.accepted_at:=null; new.ended_at:=now();
  elsif old.status='pending' and new.status='cancelled' then
    if auth.uid()<>old.initiator_id then raise exception 'Only the initiator can cancel a pending relationship invitation'; end if;
    new.accepted_at:=null; new.ended_at:=now();
  elsif old.status='active' and new.status='paused' then
    if auth.uid() not in (old.initiator_id,old.invitee_id) then raise exception 'Only a relationship participant can pause it'; end if;
  elsif old.status='active' and new.status='ended' then
    if auth.uid() not in (old.initiator_id,old.invitee_id) then raise exception 'Only a relationship participant can end it'; end if;
    new.ended_at:=now();
  elsif old.status='paused' and new.status='active' then
    if auth.uid() not in (old.initiator_id,old.invitee_id) then raise exception 'Only a relationship participant can resume it'; end if;
    if not ((auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined' and auth.uid() in (old.initiator_id,old.invitee_id))) then
      raise exception 'Only the assigned Top or a participant in an undecided relationship may resume it';
    end if;
    new.ended_at:=null;
  elsif old.status='paused' and new.status='ended' then
    if auth.uid() not in (old.initiator_id,old.invitee_id) then raise exception 'Only a relationship participant can end it'; end if;
    new.ended_at:=now();
  else
    raise exception 'Invalid relationship state transition';
  end if;
  return new;
end;
$$;
revoke all on function public.guard_relationship_state() from public,anon,authenticated;

-- Tighten the existing chat controls: only the assigned Top can configure them.
create or replace function public.update_submissive_chat_controls(
  target_relationship_id uuid,
  target_message_limit smallint
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_message_limit is not null and target_message_limit not between 1 and 3 then
    raise exception 'Message limit must be unlimited or between one and three';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (rel.initiator_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
       or (rel.invitee_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may set chat controls';
  end if;

  update public.relationships
  set submissive_message_limit=target_message_limit
  where id=target_relationship_id
  returning * into rel;

  return jsonb_build_object(
    'submissive_message_limit',rel.submissive_message_limit,
    'submissive_silenced_until',rel.submissive_silenced_until
  );
end;
$$;

create or replace function public.set_submissive_chat_silence(
  target_relationship_id uuid,
  target_duration_minutes integer
)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  silence_end timestamptz;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_duration_minutes is null or target_duration_minutes not between 0 and 1440 then
    raise exception 'Silence duration must be between zero and 1440 minutes';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (rel.initiator_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
       or (rel.invitee_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may set chat silence';
  end if;

  silence_end:=case when target_duration_minutes=0 then null
    else clock_timestamp()+make_interval(mins=>target_duration_minutes) end;
  update public.relationships
  set submissive_silenced_until=silence_end
  where id=target_relationship_id;

  return silence_end;
end;
$$;

create table if not exists public.relationship_ask_requests (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  conversation_id uuid not null references public.chat_conversations(id) on delete cascade,
  requester_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','allowed','declined','expired','consumed','cancelled')),
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null,
  responded_by uuid references auth.users(id) on delete set null,
  responded_at timestamptz,
  response_note text check (response_note is null or char_length(btrim(response_note))<=240),
  grant_type text check (grant_type is null or grant_type in ('single_message','time_window')),
  grant_expires_at timestamptz,
  messages_remaining smallint,
  constraint relationship_ask_request_grant_state check (
    (status='allowed' and grant_type is not null and grant_expires_at is not null
      and ((grant_type='single_message' and messages_remaining is not distinct from 1)
        or (grant_type='time_window' and messages_remaining is null)))
    or (status not in ('allowed','consumed') and grant_type is null and grant_expires_at is null and messages_remaining is null)
    or (status='consumed' and grant_type='single_message' and grant_expires_at is not null and messages_remaining is not distinct from 0)
  )
);
create unique index if not exists relationship_ask_one_pending
  on public.relationship_ask_requests(relationship_id) where status='pending';
create index if not exists relationship_ask_requester_history
  on public.relationship_ask_requests(relationship_id,requester_id,created_at desc);
alter table public.relationship_ask_requests enable row level security;
drop policy if exists relationship_ask_requests_read on public.relationship_ask_requests;
create policy relationship_ask_requests_read on public.relationship_ask_requests
  for select to authenticated using (public.is_relationship_participant(relationship_id));
drop policy if exists relationship_ask_requests_update on public.relationship_ask_requests;
create policy relationship_ask_requests_update on public.relationship_ask_requests
  for update to authenticated using (public.is_relationship_participant(relationship_id))
  with check (public.is_relationship_participant(relationship_id));
revoke all on public.relationship_ask_requests from public,anon,authenticated;
grant select,update on public.relationship_ask_requests to authenticated;

create or replace function public.guard_relationship_ask_request()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  top_id uuid;
begin
  if tg_op='INSERT' then
    if new.requester_id is distinct from auth.uid() or new.status<>'pending'
       or new.responded_by is not null or new.responded_at is not null
       or new.grant_type is not null or new.grant_expires_at is not null then
      raise exception 'Ask requests must be created by the requesting participant';
    end if;
    return new;
  end if;
  if new.id is distinct from old.id or new.relationship_id is distinct from old.relationship_id
     or new.conversation_id is distinct from old.conversation_id
     or new.requester_id is distinct from old.requester_id
     or new.created_at is distinct from old.created_at or new.expires_at is distinct from old.expires_at then
    raise exception 'Ask request identity is immutable';
  end if;
  if old.status='pending' and new.status in ('allowed','declined') then
    select * into rel from public.relationships where id=old.relationship_id;
    if not found or rel.status<>'active' then raise exception 'An active relationship is required'; end if;
    top_id:=case when rel.initiator_relation_role='dominant' then rel.initiator_id else rel.invitee_id end;
    if auth.uid() is distinct from top_id or new.responded_by is distinct from top_id or new.responded_at is null then
      raise exception 'Only Top may respond to an ask request';
    end if;
    if new.status='allowed' then
      if new.grant_type is null or new.grant_type not in ('single_message','time_window')
         or new.grant_expires_at is null
         or new.grant_expires_at<=clock_timestamp()
         or new.grant_expires_at>clock_timestamp()+interval '24 hours'
         or (new.grant_type='single_message' and new.messages_remaining is distinct from 1)
         or (new.grant_type='time_window' and new.messages_remaining is not null) then
        raise exception 'Ask permission must be one message or a maximum 24-hour time window';
      end if;
    elsif new.grant_type is not null or new.grant_expires_at is not null or new.messages_remaining is not null then
      raise exception 'A declined request cannot contain a message grant';
    end if;
  elsif old.status='pending' and new.status='expired' then
    if old.expires_at>clock_timestamp() then raise exception 'Ask request has not expired'; end if;
    if new.grant_type is not null or new.grant_expires_at is not null or new.messages_remaining is not null
       or new.responded_by is not null or new.responded_at is not null then
      raise exception 'Expired requests cannot contain a grant';
    end if;
  elsif old.status='pending' and new.status='cancelled' then
    if auth.uid() is distinct from old.requester_id then raise exception 'Only the requester may cancel their request'; end if;
    if new.responded_by is not null or new.responded_at is not null
       or new.grant_type is not null or new.grant_expires_at is not null or new.messages_remaining is not null then
      raise exception 'Cancelled requests cannot contain a response or grant';
    end if;
  elsif old.status='allowed' and new.status='consumed' then
    if auth.uid() is distinct from old.requester_id or old.grant_type<>'single_message'
       or new.messages_remaining<>0 or new.grant_type is distinct from old.grant_type
       or new.grant_expires_at is distinct from old.grant_expires_at
       or new.responded_by is distinct from old.responded_by
       or new.responded_at is distinct from old.responded_at
       or new.response_note is distinct from old.response_note then
      raise exception 'Only the requester may consume a single-message permission';
    end if;
  elsif old.status='allowed' and new.status='expired' then
    if old.grant_expires_at>clock_timestamp() then raise exception 'Ask permission has not expired'; end if;
    if new.grant_type is not null or new.grant_expires_at is not null or new.messages_remaining is not null
       or new.responded_by is distinct from old.responded_by or new.responded_at is distinct from old.responded_at
       or new.response_note is distinct from old.response_note then
      raise exception 'Expired permissions cannot retain a grant';
    end if;
  else
    raise exception 'Invalid ask request state transition';
  end if;
  return new;
end;
$$;
drop trigger if exists relationship_ask_request_guard on public.relationship_ask_requests;
create trigger relationship_ask_request_guard
before insert or update on public.relationship_ask_requests
for each row execute function public.guard_relationship_ask_request();
revoke all on function public.guard_relationship_ask_request() from public,anon,authenticated;

create or replace function public.request_permission_to_ask(target_conversation_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  conv public.chat_conversations%rowtype;
  rel public.relationships%rowtype;
  settings jsonb;
  ask_mode jsonb;
  top_id uuid;
  my_role text;
  latest_request timestamptz;
  recent_count integer;
  request_id uuid;
  display_name text;
  dominant_id uuid;
  last_dominant_message timestamptz;
  sent_since_reply integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into conv from public.chat_conversations c where c.id=target_conversation_id for update;
  if not found or conv.status<>'active' or auth.uid() not in (conv.requester_id,conv.recipient_id) then
    raise exception 'An active relationship chat is required';
  end if;
  select * into rel from public.relationships r where r.id=conv.relationship_id for update;
  if not found or rel.status<>'active' or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then raise exception 'The relationship must be active and age-verified'; end if;
  my_role:=case when auth.uid()=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end;
  if my_role not in ('sub','slave') then raise exception 'Only the Sub/Slave participant can request permission to ask'; end if;
  if rel.submissive_silenced_until is not null and rel.submissive_silenced_until>clock_timestamp() then
    raise exception 'A chat restriction is active';
  end if;
  settings:=public.current_relationship_control_settings(rel.id);
  ask_mode:=settings->'ask_permission';
  if coalesce((ask_mode->>'enabled')::boolean,false) is not true then
    raise exception 'Permission-to-ask mode is not enabled by the accepted ruleset';
  end if;
  dominant_id:=case when rel.initiator_relation_role='dominant' then rel.initiator_id else rel.invitee_id end;
  select max(m.created_at) into last_dominant_message from public.chat_messages m
    where m.conversation_id=conv.id and m.sender_id=dominant_id;
  select count(*)::integer into sent_since_reply from public.chat_messages m
    where m.conversation_id=conv.id and m.sender_id=auth.uid()
      and (last_dominant_message is null or m.created_at>last_dominant_message);
  if rel.submissive_message_limit is not null and sent_since_reply>=rel.submissive_message_limit then
    raise exception 'The consecutive message limit is active';
  end if;
  update public.relationship_ask_requests set status='expired'
    where relationship_id=rel.id and status='pending' and expires_at<=clock_timestamp();
  update public.relationship_ask_requests
    set status='expired',grant_type=null,grant_expires_at=null,messages_remaining=null
    where relationship_id=rel.id and requester_id=auth.uid()
      and status='allowed' and grant_expires_at<=clock_timestamp();
  if exists(select 1 from public.relationship_ask_requests q where q.relationship_id=rel.id and q.status='pending') then
    raise exception 'An ask request is already pending';
  end if;
  if exists(select 1 from public.relationship_ask_requests q where q.relationship_id=rel.id
      and q.requester_id=auth.uid() and q.status='allowed' and q.grant_expires_at>clock_timestamp()) then
    raise exception 'An ask permission is already active';
  end if;
  select max(created_at),count(*) filter(where created_at>clock_timestamp()-interval '24 hours')::integer
    into latest_request,recent_count
    from public.relationship_ask_requests
    where relationship_id=rel.id and requester_id=auth.uid();
  if recent_count>=3 then raise exception 'The daily ask-request limit has been reached'; end if;
  if latest_request is not null and latest_request>clock_timestamp()-make_interval(mins=>(ask_mode->>'cooldown_minutes')::integer) then
    raise exception 'Please wait before sending another ask request';
  end if;
  insert into public.relationship_ask_requests(relationship_id,conversation_id,requester_id,expires_at)
  values(rel.id,conv.id,auth.uid(),clock_timestamp()+make_interval(hours=>(ask_mode->>'request_expiry_hours')::integer))
  returning id into request_id;
  select p.display_name into display_name from public.profiles p where p.id=auth.uid();
  top_id:=dominant_id;
  perform public.enqueue_notification(top_id,auth.uid(),rel.id,conv.id,'ask_permission_request',
    'Anmodning om at spørge',
    coalesce(nullif(display_name,''),'Din relation')||' ønsker tilladelse til at spørge om noget.',
    'connect','relationship_ask_requests',request_id,'ask-permission-request:'||request_id::text);
  return request_id;
end;
$$;
revoke all on function public.request_permission_to_ask(uuid) from public,anon;
grant execute on function public.request_permission_to_ask(uuid) to authenticated;

create or replace function public.respond_permission_to_ask(
  target_request_id uuid,target_decision text,target_grant_type text default null,
  target_grant_minutes integer default null,target_response_note text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  q public.relationship_ask_requests%rowtype;
  rel public.relationships%rowtype;
  ask_mode jsonb;
  top_id uuid;
  bottom_name text;
  next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision is null or target_decision not in ('allow','decline')
     or (target_response_note is not null and char_length(btrim(target_response_note))>240) then
    raise exception 'Invalid ask response';
  end if;
  select * into q from public.relationship_ask_requests where id=target_request_id for update;
  if not found or q.status<>'pending' then raise exception 'Pending ask request not found'; end if;
  select * into rel from public.relationships where id=q.relationship_id for update;
  if not found or rel.status<>'active' then raise exception 'An active relationship is required'; end if;
  top_id:=case when rel.initiator_relation_role='dominant' then rel.initiator_id else rel.invitee_id end;
  if auth.uid()<>top_id then raise exception 'Only Top may respond to an ask request'; end if;
  if q.expires_at<=clock_timestamp() then
    update public.relationship_ask_requests set status='expired' where id=q.id;
    return 'expired';
  end if;
  ask_mode:=public.current_relationship_control_settings(rel.id)->'ask_permission';
  if coalesce((ask_mode->>'enabled')::boolean,false) is not true then
    raise exception 'Permission-to-ask mode is no longer enabled';
  end if;
  if target_decision='allow' then
    if target_grant_type is null or target_grant_type not in ('single_message','time_window')
       or target_grant_minutes is null or target_grant_minutes not between 1 and 1440 then
      raise exception 'Choose one message or a time window of 1-1440 minutes';
    end if;
    next_status:='allowed';
    update public.relationship_ask_requests
      set status=next_status,responded_by=auth.uid(),responded_at=clock_timestamp(),
          response_note=nullif(btrim(target_response_note),''),
          grant_type=target_grant_type,
          grant_expires_at=clock_timestamp()+make_interval(mins=>case when target_grant_type='single_message' then 1440 else target_grant_minutes end),
          messages_remaining=case when target_grant_type='single_message' then 1 else null end
      where id=q.id;
  else
    next_status:='declined';
    update public.relationship_ask_requests
      set status=next_status,responded_by=auth.uid(),responded_at=clock_timestamp(),
          response_note=nullif(btrim(target_response_note),'')
      where id=q.id;
  end if;
  select p.display_name into bottom_name from public.profiles p where p.id=q.requester_id;
  perform public.enqueue_notification(q.requester_id,auth.uid(),rel.id,q.conversation_id,'ask_permission_response',
    case when next_status='allowed' then 'Tilladelse til at spørge' else 'Anmodning afslået' end,
    case when next_status='allowed'
      then case when target_grant_type='single_message' then 'Top har givet tilladelse til én besked.'
                else 'Top har åbnet et tidsvindue, hvor du kan sende beskeder.' end
      else coalesce(nullif(btrim(target_response_note),''),'Top har valgt: Ikke nu.') end,
    'connect','relationship_ask_requests',q.id,'ask-permission-response:'||q.id::text);
  return next_status;
end;
$$;
revoke all on function public.respond_permission_to_ask(uuid,text,text,integer,text) from public,anon;
grant execute on function public.respond_permission_to_ask(uuid,text,text,integer,text) to authenticated;

create or replace function public.guard_chat_message_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  relationship_row public.relationships%rowtype;
  other_user_id uuid;
  my_relationship_role text;
  dominant_user_id uuid;
  message_limit integer;
  base_message_limit integer;
  extra_messages integer:=0;
  lowered_limit integer;
  silence_until timestamptz;
  last_dominant_message_at timestamptz;
  submissive_messages_since_reply integer;
  settings jsonb;
  ask_grant public.relationship_ask_requests%rowtype;
begin
  if new.sender_id is distinct from auth.uid() then raise exception 'Messages must be sent by the authenticated participant'; end if;
  select * into conversation_row from public.chat_conversations c where c.id=new.conversation_id for update;
  if not found or conversation_row.status<>'active'
     or auth.uid() not in (conversation_row.requester_id,conversation_row.recipient_id) then
    raise exception 'An active chat conversation is required';
  end if;
  select * into relationship_row from public.relationships r
    where r.id=conversation_row.relationship_id and auth.uid() in (r.initiator_id,r.invitee_id)
      and conversation_row.requester_id in (r.initiator_id,r.invitee_id)
      and conversation_row.recipient_id in (r.initiator_id,r.invitee_id)
    for update;
  if not found or relationship_row.status<>'active' then
    raise exception 'The relationship must be active to send messages';
  end if;
  other_user_id:=case when auth.uid()=conversation_row.requester_id then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then raise exception 'Chat eligibility or consent changed'; end if;
  my_relationship_role:=case when auth.uid()=relationship_row.initiator_id then relationship_row.initiator_relation_role else relationship_row.invitee_relation_role end;

  if my_relationship_role in ('sub','slave') then
    silence_until:=relationship_row.submissive_silenced_until;
    if silence_until is not null and silence_until>clock_timestamp() then
      raise exception 'Chat is paused until %',silence_until;
    end if;

    settings:=public.current_relationship_control_settings(relationship_row.id);
    if coalesce((settings#>>'{ask_permission,enabled}')::boolean,false) then
      select * into ask_grant from public.relationship_ask_requests q
        where q.relationship_id=relationship_row.id and q.requester_id=auth.uid()
          and q.status='allowed' and q.grant_expires_at>clock_timestamp()
          and (q.grant_type='time_window' or q.messages_remaining>0)
        order by q.responded_at desc limit 1 for update;
      if not found then
        raise exception 'Anmod om tilladelse til at spørge, før du sender fri tekst';
      end if;
      if ask_grant.grant_type='single_message' then
        update public.relationship_ask_requests set status='consumed',messages_remaining=0 where id=ask_grant.id;
      end if;
    end if;

    base_message_limit:=relationship_row.submissive_message_limit;
    select coalesce(sum((a.action_config->>'count')::integer),0)::integer into extra_messages
      from public.relationship_point_actions a
      where a.relationship_id=relationship_row.id and a.subject_id=auth.uid()
        and a.action_code='extra_messages' and a.revoked_at is null
        and a.paused_at is null and a.expires_at>clock_timestamp();
    select min((a.action_config->>'limit')::integer) into lowered_limit
      from public.relationship_point_actions a
      where a.relationship_id=relationship_row.id and a.subject_id=auth.uid()
        and a.action_code='lower_message_limit' and a.revoked_at is null
        and a.paused_at is null and a.expires_at>clock_timestamp();
    message_limit:=case when base_message_limit is null then null else base_message_limit+extra_messages end;
    if lowered_limit is not null then message_limit:=least(coalesce(message_limit,lowered_limit),lowered_limit); end if;
    if message_limit is not null then
      dominant_user_id:=case when relationship_row.initiator_relation_role='dominant' then relationship_row.initiator_id else relationship_row.invitee_id end;
      select max(m.created_at) into last_dominant_message_at from public.chat_messages m
        where m.conversation_id=conversation_row.id and m.sender_id=dominant_user_id;
      select count(*)::integer into submissive_messages_since_reply from public.chat_messages m
        where m.conversation_id=conversation_row.id and m.sender_id=auth.uid()
          and (last_dominant_message_at is null or m.created_at>last_dominant_message_at);
      if submissive_messages_since_reply>=message_limit then
        raise exception 'You have reached the consecutive message limit. Wait for the Dominant to reply.';
      end if;
    end if;
  end if;
  new.created_at:=clock_timestamp();
  return new;
end;
$$;
revoke all on function public.guard_chat_message_insert() from public,anon,authenticated;

-- Existing owner-controlled gallery access remains revocable by its owner.
-- A Top-applied lock is an additional relationship-scoped read restriction.
create or replace function public.can_view_private_gallery(p_owner_id uuid,p_relationship_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  viewer uuid:=(select auth.uid());
  owner_role text;
  viewer_role text;
begin
  if viewer is null then return false; end if;
  if viewer=p_owner_id then return true; end if;
  if p_relationship_id is null or not public.is_age_verified(viewer) or not public.is_age_verified(p_owner_id) then return false; end if;
  if exists(select 1 from public.blocks b where (b.blocker_id=viewer and b.blocked_id=p_owner_id) or (b.blocker_id=p_owner_id and b.blocked_id=viewer)) then return false; end if;
  select * into rel from public.relationships r where r.id=p_relationship_id and r.status='active'
    and viewer in (r.initiator_id,r.invitee_id) and p_owner_id in (r.initiator_id,r.invitee_id);
  if not found then return false; end if;
  if public.has_active_relationship_point_action(rel.id,p_owner_id,'lock_gallery') then return false; end if;
  owner_role:=case when p_owner_id=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  viewer_role:=case when viewer=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  if owner_role in ('sub','slave') and viewer_role in ('dominant','undefined') then
    return coalesce((select gp.enabled from public.relationship_gallery_permissions gp where gp.relationship_id=rel.id and gp.owner_id=p_owner_id and gp.viewer_id=viewer),true);
  end if;
  return exists(select 1 from public.relationship_gallery_permissions gp where gp.relationship_id=rel.id and gp.owner_id=p_owner_id and gp.viewer_id=viewer and gp.enabled=true);
end;
$$;
revoke all on function public.can_view_private_gallery(uuid,uuid) from public,anon;
grant execute on function public.can_view_private_gallery(uuid,uuid) to authenticated;

create or replace function public.get_online_status(p_user_ids uuid[])
returns table(user_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  with requested as(
    select distinct requested_id as id from unnest(coalesce(p_user_ids,array[]::uuid[])) as requested_id
    where requested_id is not null limit 100
  )
  select target.id
  from requested target
  join public.user_presence presence on presence.user_id=target.id and presence.last_heartbeat_at>now()-interval '90 seconds'
  where auth.uid() is not null and public.is_age_verified(auth.uid()) and target.id<>auth.uid()
    and public.is_age_verified(target.id) and public.has_active_profile_consent(target.id)
    and not exists(select 1 from public.blocks b where (b.blocker_id=auth.uid() and b.blocked_id=target.id) or (b.blocker_id=target.id and b.blocked_id=auth.uid()))
    and exists(
      select 1 from public.relationships r
      join public.relationship_presence_preferences pref on pref.relationship_id=r.id and pref.visible_user_id=target.id and pref.enabled=true
      where r.status='active'
        and ((r.initiator_id=auth.uid() and r.invitee_id=target.id) or (r.initiator_id=target.id and r.invitee_id=auth.uid()))
        and ((r.initiator_id=target.id and r.initiator_relation_role in ('dominant','undefined')) or (r.invitee_id=target.id and r.invitee_relation_role in ('dominant','undefined')))
        and not (
          public.has_active_relationship_point_action(r.id,auth.uid(),'hide_online')
          and (
            (r.initiator_id=auth.uid() and r.initiator_relation_role in ('sub','slave')
              and r.invitee_id=target.id and r.invitee_relation_role='dominant')
            or
            (r.invitee_id=auth.uid() and r.invitee_relation_role in ('sub','slave')
              and r.initiator_id=target.id and r.initiator_relation_role='dominant')
          )
        )
    );
$$;
revoke all on function public.get_online_status(uuid[]) from public,anon;
grant execute on function public.get_online_status(uuid[]) to authenticated;

-- Extend the notification allow-list for point thresholds and ask requests.
alter table public.notifications drop constraint if exists notifications_event_type_check;
alter table public.notifications add constraint notifications_event_type_check check (event_type in (
  'connect_interest','connect_request','connect_counterproposal','connect_response',
  'role_change','role_change_response','ruleset_request','ruleset_request_response','ruleset_proposal','ruleset_change_request','ruleset_response',
  'roulette_task','roulette_task_response','safety_signal',
  'permission_request','permission_response','schedule_proposal','schedule_response',
  'points_threshold','ask_permission_request','ask_permission_response'
));
create or replace function public.enqueue_notification(
  target_recipient_id uuid,target_actor_id uuid,target_relationship_id uuid,target_conversation_id uuid,
  target_event_type text,target_title text,target_body text,target_tab text,
  target_source_table text,target_source_id uuid,target_event_key text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if target_recipient_id is null or target_recipient_id=target_actor_id
     or target_event_type not in (
       'connect_interest','connect_request','connect_counterproposal','connect_response',
       'role_change','role_change_response','ruleset_request','ruleset_request_response','ruleset_proposal','ruleset_change_request','ruleset_response',
       'roulette_task','roulette_task_response','safety_signal',
       'permission_request','permission_response','schedule_proposal','schedule_response',
       'points_threshold','ask_permission_request','ask_permission_response'
     )
     or target_tab not in ('connect','dynamic') or target_event_key is null then return; end if;
  insert into public.notifications(recipient_id,actor_id,relationship_id,conversation_id,event_type,title,body,target_tab,source_table,source_id,event_key)
  values(target_recipient_id,target_actor_id,target_relationship_id,target_conversation_id,target_event_type,target_title,target_body,target_tab,target_source_table,target_source_id,target_event_key)
  on conflict(event_key) do nothing;
end;
$$;
revoke all on function public.enqueue_notification(uuid,uuid,uuid,uuid,text,text,text,text,text,uuid,text) from public,anon,authenticated;

-- Keep both participants' control panels live without granting write access.
alter publication supabase_realtime add table
  public.relationship_point_entries,
  public.relationship_point_threshold_events,
  public.relationship_point_actions,
  public.relationship_ask_requests;

comment on column public.relationship_rulesets.control_settings is
  'Point system and permission-to-ask settings. Only the assigned Top can edit a draft; settings apply only after the assigned Sub/Slave accepts the ruleset.';

 
-- A fixed help request is a separate safety action, not a chat message. It is
-- therefore available even when ordinary text is locked by Skammekrog or ask mode.
create or replace function public.request_chat_help(target_conversation_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  conv public.chat_conversations%rowtype;
  rel public.relationships%rowtype;
  recipient uuid;
  recent_help timestamptz;
  event_key_value text;
  notification_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into conv from public.chat_conversations c
    where c.id=target_conversation_id and c.status='active'
      and auth.uid() in (c.requester_id,c.recipient_id)
    for update;
  if not found then raise exception 'An active relationship chat is required'; end if;
  select * into rel from public.relationships r
    where r.id=conv.relationship_id and r.status in ('active','paused')
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and conv.requester_id in (r.initiator_id,r.invitee_id)
      and conv.recipient_id in (r.initiator_id,r.invitee_id)
    for update;
  if not found then raise exception 'The relationship is not available for a help request'; end if;
  recipient:=case when auth.uid()=conv.requester_id then conv.recipient_id else conv.requester_id end;
  if exists(select 1 from public.blocks b where
    (b.blocker_id=auth.uid() and b.blocked_id=recipient)
    or (b.blocker_id=recipient and b.blocked_id=auth.uid())) then
    raise exception 'The relationship is blocked';
  end if;
  select max(n.created_at) into recent_help
    from public.notifications n
    where n.relationship_id=rel.id and n.actor_id=auth.uid()
      and n.recipient_id=recipient and n.event_type='safety_signal'
      and n.created_at>clock_timestamp()-interval '5 minutes';
  if recent_help is not null then raise exception 'Please wait before sending another help request'; end if;
  event_key_value:='chat-help:'||gen_random_uuid()::text;
  perform public.enqueue_notification(
    recipient,auth.uid(),rel.id,conv.id,'safety_signal',
    'Jeg har brug for hjælp',
    'Din relation beder om hjælp. Kontakt personen og afklar, hvad der er brug for.',
    'connect','chat_conversations',conv.id,event_key_value
  );
  select n.id into notification_id from public.notifications n where n.event_key=event_key_value;
  return notification_id;
end;
$$;
revoke all on function public.request_chat_help(uuid) from public,anon;
grant execute on function public.request_chat_help(uuid) to authenticated;
comment on function public.request_chat_help(uuid) is
  'Creates a rate-limited safety notification without inserting a chat message or bypassing chat restrictions.';

-- ===== supabase/migrations/20261211020000_undecided_control_configuration.sql =====

-- Undecided participants have the same ruleset-configuration rights as Top.
-- Controls remain proposals until the other participant accepts the ruleset.
do $migration$
declare
  definition text;
  old_guard text := $old$
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant'
        and rel.invitee_id=new.assigned_to and rel.invitee_relation_role in ('sub','slave'))
       or
       (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant'
        and rel.initiator_id=new.assigned_to and rel.initiator_relation_role in ('sub','slave'))
     ) then
    raise exception 'Only the assigned Top may configure relationship controls for a Sub/Slave';
$old$;
  new_guard text := $new$
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant'
        and rel.invitee_id=new.assigned_to and rel.invitee_relation_role in ('sub','slave'))
       or
       (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant'
        and rel.initiator_id=new.assigned_to and rel.initiator_relation_role in ('sub','slave'))
       or
       (
         coalesce(rel.initiator_relation_role,'undefined')='undefined'
         and coalesce(rel.invitee_relation_role,'undefined')='undefined'
         and (
           (rel.initiator_id=auth.uid() and rel.invitee_id=new.assigned_to)
           or
           (rel.invitee_id=auth.uid() and rel.initiator_id=new.assigned_to)
         )
       )
     ) then
    raise exception 'Only Top or a participant in an undecided relationship may configure relationship controls';
$new$;
begin
  select pg_get_functiondef('public.guard_relationship_control_settings()'::regprocedure)
    into definition;
  if position(old_guard in definition)=0 then
    raise exception 'Expected relationship control guard was not found; refusing unsafe migration';
  end if;
  definition:=replace(definition,old_guard,new_guard);
  execute definition;
end;
$migration$;

comment on column public.relationship_rulesets.control_settings is
  'Point and ask settings may be proposed by the assigned Top, or by either participant while both are Ubestemt. Settings apply only after the other participant accepts the ruleset.';

-- ===== supabase/migrations/20261211030000_stackable_skammekrog_revoke.sql =====

-- Recalculate the active Skammekrog deadline when one stacked punishment is revoked.
-- Revoking a newer action must not accidentally release an older still-active action.
create or replace function public.revoke_relationship_point_action(target_action_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  action_row public.relationship_point_actions%rowtype;
  rel public.relationships%rowtype;
  remaining_silence_until timestamptz;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into action_row from public.relationship_point_actions a where a.id=target_action_id for update;
  if not found or action_row.action_type<>'punishment' or action_row.revoked_at is not null then
    raise exception 'An active punishment was not found';
  end if;
  select * into rel from public.relationships r where r.id=action_row.relationship_id for update;
  if not found or rel.status<>'active'
     or not ((rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
          or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')) then
    raise exception 'Only Top may revoke a punishment in an active relationship';
  end if;
  update public.relationship_point_actions set revoked_at=clock_timestamp() where id=target_action_id;
  if action_row.action_code='skammekrog' then
    select max(a.expires_at) into remaining_silence_until
    from public.relationship_point_actions a
    where a.relationship_id=action_row.relationship_id
      and a.subject_id=action_row.subject_id
      and a.action_code='skammekrog'
      and a.action_type='punishment'
      and a.revoked_at is null
      and a.paused_at is null
      and a.expires_at>clock_timestamp();
    update public.relationships
      set submissive_silenced_until=remaining_silence_until
      where id=action_row.relationship_id;
  end if;
  return true;
end;
$$;
revoke all on function public.revoke_relationship_point_action(uuid) from public,anon;
grant execute on function public.revoke_relationship_point_action(uuid) to authenticated;

-- ===== supabase/migrations/20261211030100_undecided_point_controls.sql =====

-- Give both Ubestemt participants the same exploratory point-control rights as Top.
-- The other participant is the recipient; this does not impose a Sub/Slave chat restriction.
do $migration$
declare
  definition text;
  old_roles text := $old$
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  else raise exception 'A defined Top/Sub relationship is required'; end if;
$old$;
  new_roles text := $new$
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  elsif coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined' then
    top_id:=auth.uid();
    bottom_id:=case when auth.uid()=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  else raise exception 'A defined Top/Sub relationship or two Ubestemt participants is required'; end if;
$new$;
  old_point_recipient text := $old$
  if (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) not in ('sub','slave') then
    raise exception 'The point recipient must hold the Sub/Slave role';
  end if;
$old$;
  new_point_recipient text := $new$
  if not (
    (coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined')
    or (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) in ('sub','slave')
  ) then
    raise exception 'The point recipient must be Sub/Slave unless both participants are Ubestemt';
  end if;
$new$;
  old_action_recipient text := $old$
  if (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) not in ('sub','slave') then
    raise exception 'The action recipient must hold the Sub/Slave role';
  end if;
$old$;
  new_action_recipient text := $new$
  if not (
    (coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined')
    or (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) in ('sub','slave')
  ) then
    raise exception 'The action recipient must be Sub/Slave unless both participants are Ubestemt';
  end if;
$new$;
begin
  definition:=pg_get_functiondef('public.add_relationship_points(uuid,integer,text)'::regprocedure);
  if position(old_roles in definition)=0 or position(old_point_recipient in definition)=0 then
    raise exception 'Expected add-points role checks were not found; refusing partial migration';
  end if;
  definition:=replace(definition,old_roles,new_roles);
  definition:=replace(definition,old_point_recipient,new_point_recipient);
  execute definition;

  definition:=pg_get_functiondef('public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb)'::regprocedure);
  if position(old_roles in definition)=0 or position(old_action_recipient in definition)=0 then
    raise exception 'Expected point-action role checks were not found; refusing partial migration';
  end if;
  definition:=replace(definition,old_roles,new_roles);
  definition:=replace(definition,old_action_recipient,new_action_recipient);
  execute definition;

  definition:=pg_get_functiondef('public.revoke_relationship_point_action(uuid)'::regprocedure);
  if position('or (rel.invitee_id=auth.uid() and rel.invitee_relation_role=''dominant'')) then' in definition)=0 then
    raise exception 'Expected revoke authorization was not found; refusing partial migration';
  end if;
  definition:=replace(definition,
    'or (rel.invitee_id=auth.uid() and rel.invitee_relation_role=''dominant'')) then',
    'or (rel.invitee_id=auth.uid() and rel.invitee_relation_role=''dominant'')' ||
    ' or (coalesce(rel.initiator_relation_role,''undefined'')=''undefined''' ||
    ' and coalesce(rel.invitee_relation_role,''undefined'')=''undefined''' ||
    ' and action_row.created_by=auth.uid())) then');
  execute definition;
end;
$migration$;

comment on function public.add_relationship_points(uuid,integer,text) is
  'Top may award points; while both participants are Ubestemt, either may award points to the other for consensual role exploration.';
comment on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) is
  'Top may apply accepted point catalogue actions; while both participants are Ubestemt, either may apply an action to the other.';

-- ===== supabase/migrations/20261211040000_limit_point_actions_to_enforced_effects.sql =====

-- Only expose and execute point actions that have real server-side effects.
-- The remaining catalogue concepts stay on the roadmap until their delivery flows exist.
create or replace function public.apply_relationship_point_action(
  target_relationship_id uuid,target_action_type text,target_action_code text,
  target_reason text,target_duration_minutes integer,target_action_config jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  settings jsonb;
  ps jsonb;
  top_id uuid;
  bottom_id uuid;
  action_id uuid;
  action_end timestamptz;
  config_limit integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_action_type is null or target_action_type not in ('punishment','reward') or target_action_code is null
     or target_reason is null or char_length(btrim(target_reason)) not between 3 and 500
     or target_duration_minutes is null or target_duration_minutes not between 1 and 10080
     or target_action_config is null or jsonb_typeof(target_action_config)<>'object' then
    raise exception 'Invalid point action, reason or expiry';
  end if;
  if not (
    (target_action_type='punishment' and target_action_code in ('skammekrog','lower_message_limit','hide_online','lock_gallery'))
    or (target_action_type='reward' and target_action_code='extra_messages')
  ) then
    raise exception 'This point action is not implemented yet';
  end if;
  if target_action_code='skammekrog' and (target_action_type<>'punishment' or target_duration_minutes>1440) then
    raise exception 'Skammekrog must be a punishment and cannot exceed 24 hours';
  end if;
  if target_action_code='lower_message_limit' then
    config_limit:=nullif(target_action_config->>'limit','')::integer;
    if target_action_type<>'punishment' or config_limit is null or config_limit not between 1 and 3 then raise exception 'A lower message limit must be between one and three'; end if;
  elsif target_action_code='extra_messages' then
    config_limit:=nullif(target_action_config->>'count','')::integer;
    if target_action_type<>'reward' or config_limit is null or config_limit not between 1 and 3 then raise exception 'Extra messages must be between one and three'; end if;
  end if;
  select * into rel from public.relationships r where r.id=target_relationship_id for update;
  if not found or rel.status<>'active' or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then raise exception 'An active, age-verified relationship is required'; end if;
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  else raise exception 'A defined Top/Sub relationship is required'; end if;
  if auth.uid()<>top_id then raise exception 'Only Top may apply point actions'; end if;
  if (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) not in ('sub','slave') then
    raise exception 'The action recipient must hold the Sub/Slave role';
  end if;
  settings:=public.current_relationship_control_settings(target_relationship_id);
  ps:=settings->'points';
  if coalesce((ps->>'enabled')::boolean,false) is not true then raise exception 'The accepted ruleset has not enabled the point system'; end if;
  if target_action_type='punishment' and not (ps->'punishments' ? target_action_code) then raise exception 'This punishment is not in the accepted catalogue'; end if;
  if target_action_type='reward' and not (ps->'rewards' ? target_action_code) then raise exception 'This reward is not in the accepted catalogue'; end if;
  action_end:=clock_timestamp()+make_interval(mins=>target_duration_minutes);
  insert into public.relationship_point_actions(relationship_id,created_by,subject_id,action_type,action_code,reason,action_config,expires_at)
  values(target_relationship_id,auth.uid(),bottom_id,target_action_type,target_action_code,btrim(target_reason),target_action_config,action_end)
  returning id into action_id;
  if target_action_code='skammekrog' then
    update public.relationships set submissive_silenced_until=greatest(coalesce(submissive_silenced_until,action_end),action_end)
    where id=target_relationship_id;
  end if;
  return action_id;
end;
$$;
revoke all on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) from public,anon;
grant execute on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) to authenticated;

-- ===== supabase/migrations/20261211050000_fix_hide_online_subject_visibility.sql =====

-- hide_online is a restriction on the Sub/Slave recipient: while it is active,
-- that participant cannot see the assigned Top's online presence.
create or replace function public.get_online_status(p_user_ids uuid[])
returns table(user_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  with requested as(
    select distinct requested_id as id
    from unnest(coalesce(p_user_ids,array[]::uuid[])) as requested_id
    where requested_id is not null
    limit 100
  )
  select target.id
  from requested target
  join public.user_presence presence
    on presence.user_id=target.id
   and presence.last_heartbeat_at>now()-interval '90 seconds'
  where auth.uid() is not null
    and public.is_age_verified(auth.uid())
    and target.id<>auth.uid()
    and public.is_age_verified(target.id)
    and public.has_active_profile_consent(target.id)
    and not exists(
      select 1 from public.blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=target.id)
         or (b.blocker_id=target.id and b.blocked_id=auth.uid())
    )
    and exists(
      select 1
      from public.relationships r
      join public.relationship_presence_preferences pref
        on pref.relationship_id=r.id
       and pref.visible_user_id=target.id
       and pref.enabled=true
      where r.status='active'
        and ((r.initiator_id=auth.uid() and r.invitee_id=target.id)
          or (r.initiator_id=target.id and r.invitee_id=auth.uid()))
        and (
          (r.initiator_id=target.id and r.initiator_relation_role in ('dominant','undefined'))
          or (r.invitee_id=target.id and r.invitee_relation_role in ('dominant','undefined'))
        )
        and not (
          public.has_active_relationship_point_action(r.id,auth.uid(),'hide_online')
          and (
            (r.initiator_id=auth.uid() and r.initiator_relation_role in ('sub','slave')
              and r.invitee_id=target.id and r.invitee_relation_role='dominant')
            or
            (r.invitee_id=auth.uid() and r.invitee_relation_role in ('sub','slave')
              and r.initiator_id=target.id and r.initiator_relation_role='dominant')
          )
        )
    );
$$;
revoke all on function public.get_online_status(uuid[]) from public,anon;
grant execute on function public.get_online_status(uuid[]) to authenticated;

-- ===== supabase/migrations/20261211051000_undecided_point_action_permissions.sql =====

-- Reapply Ubestemt point-action permissions after the enforced-effects and
-- online-visibility migrations. Both participants retain symmetric exploratory
-- authority; in an established relationship only Top may revoke.
create or replace function public.revoke_relationship_point_action(target_action_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  action_row public.relationship_point_actions%rowtype;
  rel public.relationships%rowtype;
  remaining_silence_until timestamptz;
  both_undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into action_row from public.relationship_point_actions a
    where a.id=target_action_id for update;
  if not found or action_row.action_type<>'punishment' or action_row.revoked_at is not null then
    raise exception 'An active punishment was not found';
  end if;
  select * into rel from public.relationships r
    where r.id=action_row.relationship_id for update;
  both_undecided:=coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined';
  if not found or rel.status<>'active'
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (both_undecided and action_row.created_by=auth.uid())
     ) then
    raise exception 'Only Top, or the creator in an Ubestemt relationship, may revoke a punishment';
  end if;
  update public.relationship_point_actions set revoked_at=clock_timestamp()
    where id=target_action_id;
  if action_row.action_code='skammekrog' then
    select max(a.expires_at) into remaining_silence_until
    from public.relationship_point_actions a
    where a.relationship_id=action_row.relationship_id
      and a.subject_id=action_row.subject_id
      and a.action_code='skammekrog'
      and a.action_type='punishment'
      and a.revoked_at is null
      and a.paused_at is null
      and a.expires_at>clock_timestamp();
    update public.relationships
      set submissive_silenced_until=remaining_silence_until
      where id=action_row.relationship_id;
  end if;
  return true;
end;
$$;
revoke all on function public.revoke_relationship_point_action(uuid) from public,anon;
grant execute on function public.revoke_relationship_point_action(uuid) to authenticated;

-- ===== supabase/migrations/20261211052000_remove_chat_help_bypass.sql =====

-- Remove the standalone chat help notification shortcut.
-- The product intentionally has no in-chat safety bypass during an agreed silence.
-- Participants retain independent relationship exit, blocking, reporting and consent withdrawal.
drop function if exists public.request_chat_help(uuid);

-- ===== supabase/migrations/20261211053000_restore_undecided_point_actions.sql =====

-- Restore symmetric Ubestemt point actions while retaining the restricted,
-- server-enforced action catalogue from 20261211040000.
do $migration$
declare
  definition text;
  old_roles text := $old$
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  else raise exception 'A defined Top/Sub relationship is required'; end if;
$old$;
  new_roles text := $new$
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  elsif coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined' then
    top_id:=auth.uid();
    bottom_id:=case when auth.uid()=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  else raise exception 'A defined Top/Sub relationship or two Ubestemt participants is required'; end if;
$new$;
  old_recipient text := $old$
  if (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) not in ('sub','slave') then
    raise exception 'The action recipient must hold the Sub/Slave role';
  end if;
$old$;
  new_recipient text := $new$
  if not (
    (coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined')
    or (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) in ('sub','slave')
  ) then
    raise exception 'The action recipient must be Sub/Slave unless both participants are Ubestemt';
  end if;
$new$;
begin
  definition:=pg_get_functiondef('public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb)'::regprocedure);
  if position(old_roles in definition)=0 or position(old_recipient in definition)=0 then
    raise exception 'Expected enforced point-action role checks were not found; refusing partial migration';
  end if;
  definition:=replace(definition,old_roles,new_roles);
  definition:=replace(definition,old_recipient,new_recipient);
  execute definition;
end;
$migration$;

comment on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) is
  'Applies only server-enforced point actions. Top controls fixed-role relationships; while both participants are Ubestemt, either may apply an accepted action to the other.';

-- ===== supabase/migrations/20261211054000_undecided_relationship_tasks.sql =====

-- Undecided participants have equal exploratory task rights.
-- A task can be proposed in either direction only while both relationship roles
-- remain undefined. Fixed relationships retain the Dominant -> Sub/Slave model.
create or replace function public.guard_relationship_task_state()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  creator_role text;
  assignee_role text;
begin
  if tg_op='INSERT' then
    if new.created_by<>auth.uid() or new.status<>'proposed'
       or new.accepted_at is not null or new.completed_at is not null
       or new.cancelled_at is not null or new.response_note is not null then
      raise exception 'Tasks must be created by the sender in proposed state';
    end if;
    select * into rel from public.relationships r
    where r.id=new.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.assigned_to in (r.initiator_id,r.invitee_id)
      and new.assigned_to<>auth.uid();
    if not found then raise exception 'Tasks require an active relationship and the other participant as assignee'; end if;
    if rel.initiator_id=new.created_by then
      creator_role:=rel.initiator_relation_role; assignee_role:=rel.invitee_relation_role;
    else creator_role:=rel.invitee_relation_role; assignee_role:=rel.initiator_relation_role; end if;
    if not (
      (creator_role='dominant' and assignee_role in ('sub','slave'))
      or (creator_role='undefined' and assignee_role='undefined')
    ) then
      raise exception 'Only the relationship Dominant can assign a task to its Sub or Slave';
    end if;
    return new;
  end if;
  if new.id<>old.id or new.relationship_id<>old.relationship_id or new.created_by<>old.created_by
     or new.assigned_to<>old.assigned_to or new.title<>old.title
     or new.description is distinct from old.description or new.due_at is distinct from old.due_at
     or new.mode<>old.mode or new.intensity<>old.intensity or new.created_at<>old.created_at then
    raise exception 'Task content is immutable after creation';
  end if;
  if new.response_note is distinct from old.response_note and auth.uid()<>old.assigned_to then
    raise exception 'Only the assignee may add a response note';
  end if;
  if new.status in ('accepted','completed') then
    select * into rel from public.relationships r where r.id=old.relationship_id;
    if not found or rel.status<>'active' then
      raise exception 'Tasks can only be accepted or completed in an active relationship';
    end if;
    if rel.initiator_id=old.created_by then
      creator_role:=rel.initiator_relation_role; assignee_role:=rel.invitee_relation_role;
    else creator_role:=rel.invitee_relation_role; assignee_role:=rel.initiator_relation_role; end if;
    if not (
      (creator_role='dominant' and assignee_role in ('sub','slave'))
      or (creator_role='undefined' and assignee_role='undefined')
    ) then
      raise exception 'The current relationship roles no longer permit this task';
    end if;
  end if;
  if new.status=old.status then
    if new.accepted_at is distinct from old.accepted_at or new.completed_at is distinct from old.completed_at
       or new.cancelled_at is distinct from old.cancelled_at then
      raise exception 'Task timestamps are system-managed';
    end if;
    return new;
  end if;
  if old.status='proposed' and new.status in ('accepted','declined') then
    if auth.uid()<>old.assigned_to then raise exception 'Only the assignee can accept or decline a task'; end if;
    if new.status='accepted' then new.accepted_at:=now(); end if;
  elsif old.status='proposed' and new.status='cancelled' then
    if auth.uid()<>old.created_by then raise exception 'Only the sender can cancel a proposed task'; end if;
    new.cancelled_at:=now();
  elsif old.status='accepted' and new.status='completed' then
    if auth.uid()<>old.assigned_to then raise exception 'Only the assignee can mark a task completed'; end if;
    new.completed_at:=now();
  elsif old.status='accepted' and new.status='cancelled' then
    if auth.uid() not in (old.created_by,old.assigned_to) then raise exception 'Only a task participant can cancel an accepted task'; end if;
    new.cancelled_at:=now();
  else raise exception 'Invalid task state transition';
  end if;
  return new;
end;
$$;

-- ===== supabase/migrations/20261211055000_preserve_task_authorization_error.sql =====

-- Preserve the established task authorization error message for fixed-role
-- mismatches while retaining equal Ubestemt task permissions.
do $migration$
declare
  definition text;
  old_message text := 'Tasks require a Dominant-to-Sub/Slave pairing or a mutually undecided relationship';
  new_message text := 'Only the relationship Dominant can assign a task to its Sub or Slave';
begin
  definition := pg_get_functiondef('public.guard_relationship_task_state()'::regprocedure);
  if position(old_message in definition) = 0 then
    if position(new_message in definition) > 0 then return; end if;
    raise exception 'Expected task authorization error text was not found; refusing partial migration';
  end if;
  execute replace(definition,old_message,new_message);
end;
$migration$;

-- ===== supabase/migrations/20261211056000_enable_relationship_tasks_realtime.sql =====

-- Relationship task changes are visible only to participants through the
-- existing RLS SELECT policy. Add the table to Postgres Changes publication.
do $migration$
begin
  if not exists (
    select 1
    from pg_publication_tables
    where pubname='supabase_realtime'
      and schemaname='public'
      and tablename='relationship_tasks'
  ) then
    alter publication supabase_realtime add table public.relationship_tasks;
  end if;
end;
$migration$;

-- ===== supabase/migrations/20261211057000_enforce_relationship_block_access.sql =====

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
begin
  -- One block can relate to several historical relationship records between
  -- the same two accounts. Revoke each record, not only the newest one.
  insert into public.relationship_access_revocations(relationship_id, revoked_by)
  select r.id, new.blocker_id
  from public.relationships r
  where (r.initiator_id = new.blocker_id and r.invitee_id = new.blocked_id)
     or (r.initiator_id = new.blocked_id and r.invitee_id = new.blocker_id)
  on conflict (relationship_id) do nothing;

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

-- ===== supabase/migrations/20261211058000_guard_relationship_blocked_rpcs.sql =====

-- Close SECURITY DEFINER and direct-write gaps left by RLS.
-- The helper is deliberately checked inside RPCs, not only in client policies.

create or replace function public.guard_relationship_blocked_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_relationship_id uuid;
begin
  if tg_table_name in ('relationship_tasks','relationship_schedule_items','roulette_sessions') then
    target_relationship_id := case when tg_op='DELETE' then old.relationship_id else new.relationship_id end;
  elsif tg_table_name in ('roulette_ready','roulette_responses') then
    select s.relationship_id into target_relationship_id
    from public.roulette_sessions s
    where s.id = case when tg_op='DELETE' then old.session_id else new.session_id end;
  end if;

  if target_relationship_id is null
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'Relationship access is unavailable';
  end if;

  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;
revoke all on function public.guard_relationship_blocked_write() from public, anon, authenticated;

drop trigger if exists relationship_tasks_block_access_guard on public.relationship_tasks;
create trigger relationship_tasks_block_access_guard
before insert or update on public.relationship_tasks
for each row execute function public.guard_relationship_blocked_write();

drop trigger if exists relationship_schedule_block_access_guard on public.relationship_schedule_items;
create trigger relationship_schedule_block_access_guard
before insert or update on public.relationship_schedule_items
for each row execute function public.guard_relationship_blocked_write();

drop trigger if exists roulette_sessions_block_access_guard on public.roulette_sessions;
create trigger roulette_sessions_block_access_guard
before insert or update on public.roulette_sessions
for each row execute function public.guard_relationship_blocked_write();

drop trigger if exists roulette_ready_block_access_guard on public.roulette_ready;
create trigger roulette_ready_block_access_guard
before insert or update on public.roulette_ready
for each row execute function public.guard_relationship_blocked_write();

drop trigger if exists roulette_responses_block_access_guard on public.roulette_responses;
create trigger roulette_responses_block_access_guard
before insert or update on public.roulette_responses
for each row execute function public.guard_relationship_blocked_write();

-- Schedule SECURITY DEFINER RPCs: retain their existing validation and add a
-- durable access check after resolving the relationship/item.
create or replace function public.propose_relationship_schedule_item(
  target_relationship_id uuid, chosen_kind text, chosen_title text,
  chosen_details text, chosen_start_at timestamptz,
  chosen_end_at timestamptz default null, chosen_recurrence text default 'none',
  chosen_recurrence_until timestamptz default null
) returns uuid language plpgsql security definer set search_path = '' as $$
declare rel public.relationships; item_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships where id=target_relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'An active relationship is required';
  end if;
  if chosen_kind is null or chosen_kind not in ('appointment','routine')
     or chosen_recurrence is null or chosen_recurrence not in ('none','daily','weekly','monthly') then
    raise exception 'Invalid schedule item type';
  end if;
  if length(btrim(coalesce(chosen_title,''))) not between 3 and 100
     or length(btrim(coalesce(chosen_details,''))) not between 3 and 1200
     or chosen_start_at is null then raise exception 'A title, details and start time are required'; end if;
  if chosen_end_at is not null and chosen_end_at<=chosen_start_at then raise exception 'The end time must be after the start time'; end if;
  if chosen_kind='routine' and chosen_recurrence='none' then raise exception 'A routine must have a repeat frequency'; end if;
  if chosen_recurrence='none' and chosen_recurrence_until is not null then raise exception 'A one-time appointment cannot have a recurrence end date'; end if;
  if chosen_recurrence<>'none' and (chosen_recurrence_until is null or chosen_recurrence_until<chosen_start_at
     or chosen_recurrence_until>chosen_start_at+interval '1 year') then
    raise exception 'A recurring routine needs an end date within one year';
  end if;
  insert into public.relationship_schedule_items(relationship_id,created_by,item_kind,title,details,start_at,end_at,recurrence,recurrence_until)
  values(rel.id,auth.uid(),chosen_kind,btrim(chosen_title),btrim(chosen_details),chosen_start_at,chosen_end_at,chosen_recurrence,chosen_recurrence_until)
  returning id into item_id;
  return item_id;
end; $$;

create or replace function public.respond_relationship_schedule_item(target_item_id uuid, decision text, response_note text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare item public.relationship_schedule_items; rel public.relationships; next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('accept','decline') then raise exception 'Unsupported schedule response'; end if;
  if length(coalesce($3,''))>500 then raise exception 'Response note is too long'; end if;
  select * into item from public.relationship_schedule_items where id=target_item_id for update;
  if not found or item.status<>'pending' or item.created_by=auth.uid() then raise exception 'Only the other participant can respond to a pending proposal'; end if;
  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(item.relationship_id) then
    raise exception 'An active relationship is required';
  end if;
  next_status:=case decision when 'accept' then 'accepted' else 'declined' end;
  update public.relationship_schedule_items set status=next_status,response_note=nullif(btrim(coalesce($3,'')),''),
    responded_by=auth.uid(),responded_at=now() where id=item.id;
  return next_status;
end; $$;

create or replace function public.cancel_relationship_schedule_item(target_item_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare item public.relationship_schedule_items; rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items where id=target_item_id for update;
  if not found or item.status not in ('pending','accepted') then raise exception 'This schedule item can no longer be cancelled'; end if;
  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(item.relationship_id) then raise exception 'An active relationship is required'; end if;
  update public.relationship_schedule_items set status='cancelled',cancelled_by=auth.uid(),cancelled_at=now() where id=item.id;
  return 'cancelled';
end; $$;

create or replace function public.complete_relationship_schedule_item(target_item_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare item public.relationship_schedule_items; rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items where id=target_item_id for update;
  if not found or item.status<>'accepted' or item.recurrence<>'none' or item.start_at>now()
    then raise exception 'Only an accepted one-time item that has started can be completed'; end if;
  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(item.relationship_id) then raise exception 'An active relationship is required'; end if;
  update public.relationship_schedule_items set status='completed' where id=item.id;
  return 'completed';
end; $$;

-- Roulette private-state getter must not disclose readiness or decisions after block.
create or replace function public.get_my_roulette_state(target_session_id uuid)
returns table(is_ready boolean, my_decision text)
language plpgsql security definer set search_path = '' as $$
declare target_relationship_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select s.relationship_id into target_relationship_id from public.roulette_sessions s
    where s.id=target_session_id;
  if target_relationship_id is null or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  return query select
    exists(select 1 from public.roulette_ready rr where rr.session_id=target_session_id and rr.user_id=auth.uid()),
    (select rp.decision from public.roulette_responses rp where rp.session_id=target_session_id and rp.user_id=auth.uid());
end; $$;

revoke all on function public.propose_relationship_schedule_item(uuid,text,text,text,timestamptz,timestamptz,text,timestamptz) from public,anon;
revoke all on function public.respond_relationship_schedule_item(uuid,text,text) from public,anon;
revoke all on function public.cancel_relationship_schedule_item(uuid) from public,anon;
revoke all on function public.complete_relationship_schedule_item(uuid) from public,anon;
revoke all on function public.get_my_roulette_state(uuid) from public,anon;
grant execute on function public.propose_relationship_schedule_item(uuid,text,text,text,timestamptz,timestamptz,text,timestamptz) to authenticated;
grant execute on function public.respond_relationship_schedule_item(uuid,text,text) to authenticated;
grant execute on function public.cancel_relationship_schedule_item(uuid) to authenticated;
grant execute on function public.complete_relationship_schedule_item(uuid) to authenticated;
grant execute on function public.get_my_roulette_state(uuid) to authenticated;


-- Explicitly guard all callable Roulette read/action RPCs against durable block revocation.
create or replace function public.mark_roulette_ready(target_session_id uuid)
returns table(session_status text, activity_title text, activity_description text, activity_duration integer, activity_intensity text, activity_mode text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  ready_count integer;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id = target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_access_relationship_content(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  select * into relationship_row from public.relationships r
  where r.id = session_row.relationship_id for update;
  if not found or relationship_row.status <> 'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  if session_row.status <> 'waiting' then
    return query select session_row.status,
      case when session_row.status in ('revealed','accepted','declined') then session_row.title else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.description else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.duration_minutes else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.intensity else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.mode else null end;
    return;
  end if;
  insert into public.roulette_ready(session_id,user_id)
  values(target_session_id,auth.uid()) on conflict do nothing;
  select count(*) into ready_count from public.roulette_ready rr where rr.session_id = target_session_id;
  if ready_count = 2 then
    select * into chosen from public.roulette_activity_pool p
    where p.category = session_row.category and p.active = true
    order by random() limit 1;
    if not found then raise exception 'No active roulette activities in this category'; end if;
    update public.roulette_sessions s set
      status='revealed',activity_id=chosen.id,title=chosen.title,description=chosen.description,
      duration_minutes=chosen.duration_minutes,intensity=chosen.intensity,mode=chosen.mode,
      revealed_at=now()
    where s.id=target_session_id returning * into session_row;
  end if;
  return query select session_row.status,
    case when session_row.status='revealed' then session_row.title else null end,
    case when session_row.status='revealed' then session_row.description else null end,
    case when session_row.status='revealed' then session_row.duration_minutes else null end,
    case when session_row.status='revealed' then session_row.intensity else null end,
    case when session_row.status='revealed' then session_row.mode else null end;
end;
$$;

create or replace function public.respond_roulette(target_session_id uuid, target_decision text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  accepted_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid response'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_access_relationship_content(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if session_row.status <> 'revealed' then raise exception 'Roulette result is not awaiting a response'; end if;
  if target_decision = 'accepted' then
    select * into relationship_row from public.relationships r
    where r.id = session_row.relationship_id for update;
    if not found or relationship_row.status <> 'active'
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id) then
      raise exception 'Both verified adults must remain in an active relationship';
    end if;
  end if;
  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision);
  if target_decision='declined' then
    update public.roulette_sessions set status='declined',resolved_at=now() where id=target_session_id;
    return 'declined';
  end if;
  select count(*) into accepted_count from public.roulette_responses rr
  where rr.session_id=target_session_id and rr.decision='accepted';
  if accepted_count=2 then
    update public.roulette_sessions set status='accepted',resolved_at=now() where id=target_session_id;
    return 'accepted';
  end if;
  return 'awaiting_other';
end;
$$;

create or replace function public.cancel_roulette_session(target_session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_access_relationship_content(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if session_row.status not in ('waiting','revealed') then return false; end if;
  update public.roulette_sessions set status='cancelled',resolved_at=now() where id=target_session_id;
  return true;
end;
$$;

create or replace function public.create_dominant_roulette_session(
  target_relationship_id uuid,
  target_category text,
  target_mode text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  caller_relation_role text;
  other_relation_role text;
  undecided boolean;
  chosen public.roulette_activity_pool%rowtype;
  new_session_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise')
     or target_mode not in ('remote','in_person') then
    raise exception 'Invalid Roulette category or context';
  end if;

  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;

  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  if not exists (
    select 1 from public.chat_conversations c
    where c.relationship_id=target_relationship_id
      and c.status='active'
      and auth.uid() in (c.requester_id,c.recipient_id)
  ) then
    raise exception 'Open the active relationship chat before using Roulette';
  end if;

  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  other_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.invitee_relation_role,'undefined')
    else coalesce(rel.initiator_relation_role,'undefined') end;
  undecided := coalesce(rel.initiator_relation_role,'undefined') = 'undefined'
    and coalesce(rel.invitee_relation_role,'undefined') = 'undefined';

  if not (undecided or (caller_relation_role = 'dominant'
      and other_relation_role in ('sub','slave'))) then
    raise exception 'Roulette is available to both participants while undecided, or to the assigned Top';
  end if;

  select * into chosen from public.roulette_activity_pool p
  where p.category = target_category and p.active = true
    and p.mode in (target_mode,'hybrid')
  order by random() limit 1;
  if not found then
    raise exception 'No Roulette activities available for this category and context';
  end if;

  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,
    duration_minutes,intensity,mode,completion_criteria,revealed_at,resolved_at,
    interaction_mode,display_mode,delivery_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,
    chosen.title,chosen.description,chosen.duration_minutes,chosen.intensity,
    chosen.mode,chosen.completion_criteria,now(),null,target_mode,'shared','local'
  ) returning id into new_session_id;

  return new_session_id;
end;
$$;


-- Gallery sharing is relationship content: block revocation must survive unblock.
create or replace function public.can_view_private_gallery(p_owner_id uuid,p_relationship_id uuid)
returns boolean language plpgsql stable security definer set search_path = ''
as $$
declare rel public.relationships; viewer uuid := (select auth.uid()); owner_role text; viewer_role text;
begin
  if viewer is null then return false; end if;
  if viewer=p_owner_id then return true; end if;
  if not public.can_access_relationship_content(p_relationship_id) then return false; end if;
  if p_relationship_id is null then return false; end if;
  if not public.is_age_verified(viewer) or not public.is_age_verified(p_owner_id) then return false; end if;
  if exists (select 1 from public.blocks b where
    (b.blocker_id=viewer and b.blocked_id=p_owner_id)
    or (b.blocker_id=p_owner_id and b.blocked_id=viewer)) then return false; end if;
  select * into rel from public.relationships r
   where r.id=p_relationship_id and r.status='active'
     and viewer in (r.initiator_id,r.invitee_id)
     and p_owner_id in (r.initiator_id,r.invitee_id);
  if not found then return false; end if;
  owner_role := case when p_owner_id=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  viewer_role := case when viewer=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  if owner_role in ('sub','slave') and viewer_role in ('dominant','undefined') then
    return coalesce((select gp.enabled from public.relationship_gallery_permissions gp
      where gp.relationship_id=rel.id and gp.owner_id=p_owner_id and gp.viewer_id=viewer),true);
  end if;
  return exists (
    select 1 from public.relationship_gallery_permissions gp
    where gp.relationship_id=rel.id and gp.owner_id=p_owner_id
      and gp.viewer_id=viewer and gp.enabled=true
  );
end;
$$;

create or replace function public.set_relationship_gallery_access(p_relationship_id uuid,p_enabled boolean)
returns boolean language plpgsql security definer set search_path = ''
as $$
declare rel public.relationships; other_user uuid; my_role text;
begin
  if (select auth.uid()) is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships r
   where r.id=p_relationship_id and r.status='active'
     and (select auth.uid()) in (r.initiator_id,r.invitee_id)
     and public.can_access_relationship_content(p_relationship_id) for update;
  if not found then raise exception 'Active relationship required'; end if;
  other_user := case when (select auth.uid())=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  my_role := case when (select auth.uid())=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  if my_role not in ('dominant','undefined','sub','slave') then
    raise exception 'A valid relationship role is required';
  end if;
  insert into public.relationship_gallery_permissions(relationship_id,owner_id,viewer_id,enabled,updated_at)
  values(p_relationship_id,(select auth.uid()),other_user,p_enabled,now())
  on conflict (relationship_id,owner_id,viewer_id) do update
    set enabled=excluded.enabled,updated_at=now();
  return true;
end;
$$;


-- Final Roulette definitions retain all existing role/delivery/privacy constraints;
-- can_manage_roulette_relationship additionally denies durable block revocations.
create or replace function public.can_manage_roulette_relationship(target_relationship_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.relationships r
    where r.id=target_relationship_id
      and public.can_access_relationship_content(target_relationship_id)
      and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and (
        (coalesce(r.initiator_relation_role,'undefined')='undefined'
          and coalesce(r.invitee_relation_role,'undefined')='undefined')
        or (r.initiator_id=auth.uid()
          and coalesce(r.initiator_relation_role,'undefined')='dominant'
          and coalesce(r.invitee_relation_role,'undefined') in ('sub','slave'))
        or (r.invitee_id=auth.uid()
          and coalesce(r.invitee_relation_role,'undefined')='dominant'
          and coalesce(r.initiator_relation_role,'undefined') in ('sub','slave'))
      )
  );
$$;

create or replace function public.get_my_roulette_state(target_session_id uuid)
returns table(is_ready boolean,my_decision text)
language plpgsql
security definer
set search_path = ''
as $$
declare s public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id for share;
  if not found or not public.is_relationship_participant(s.relationship_id)
     or (s.delivery_mode='local' and s.created_by<>auth.uid())
     or (s.display_mode='top_only' and s.created_by<>auth.uid())
     or not public.can_manage_roulette_relationship(s.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  return query select
    exists(select 1 from public.roulette_ready rr where rr.session_id=target_session_id and rr.user_id=auth.uid()),
    (select rp.decision from public.roulette_responses rp where rp.session_id=target_session_id and rp.user_id=auth.uid());
end;
$$;

create or replace function public.cancel_roulette_session(target_session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare s public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or not public.is_relationship_participant(s.relationship_id)
     or (s.delivery_mode='local' and s.created_by<>auth.uid())
     or (s.display_mode='top_only' and s.created_by<>auth.uid())
     or not public.can_manage_roulette_relationship(s.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if s.status not in ('waiting','revealed') then return false; end if;
  update public.roulette_sessions set status='cancelled',resolved_at=now() where id=target_session_id;
  return true;
end;
$$;

create or replace function public.mark_roulette_ready(target_session_id uuid)
returns table(session_status text,activity_title text,activity_description text,activity_duration integer,activity_intensity text,activity_mode text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  ready_count integer;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or session_row.display_mode<>'shared' or session_row.delivery_mode<>'chat'
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
  end if;
  select * into relationship_row from public.relationships r
  where r.id=session_row.relationship_id for update;
  if not found or relationship_row.status<>'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  if session_row.status<>'waiting' then
    return query select session_row.status,
      case when session_row.status in ('revealed','accepted','declined') then session_row.title else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.description else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.duration_minutes else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.intensity else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.mode else null end;
    return;
  end if;
  insert into public.roulette_ready(session_id,user_id)
  values(target_session_id,auth.uid()) on conflict do nothing;
  select count(*) into ready_count from public.roulette_ready rr where rr.session_id=target_session_id;
  if ready_count=2 then
    select * into chosen from public.roulette_activity_pool p
    where p.category=session_row.category and p.active=true
      and p.mode in (session_row.interaction_mode,'hybrid')
    order by random() limit 1;
    if not found then raise exception 'No active Roulette activities for this category and context'; end if;
    update public.roulette_sessions s set
      status='revealed',activity_id=chosen.id,title=chosen.title,description=chosen.description,
      duration_minutes=chosen.duration_minutes,intensity=chosen.intensity,mode=chosen.mode,
      completion_criteria=chosen.completion_criteria,revealed_at=now()
    where s.id=target_session_id returning * into session_row;
  end if;
  return query select session_row.status,
    case when session_row.status='revealed' then session_row.title else null end,
    case when session_row.status='revealed' then session_row.description else null end,
    case when session_row.status='revealed' then session_row.duration_minutes else null end,
    case when session_row.status='revealed' then session_row.intensity else null end,
    case when session_row.status='revealed' then session_row.mode else null end;
end;
$$;

create or replace function public.respond_roulette(target_session_id uuid,target_decision text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  accepted_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid response'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or session_row.display_mode<>'shared'
     or session_row.delivery_mode<>'chat'
     or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
  end if;
  if session_row.status<>'revealed' then raise exception 'Roulette result is not awaiting a response'; end if;
  select * into relationship_row from public.relationships r
  where r.id=session_row.relationship_id for update;
  if not found or relationship_row.status<>'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision);
  if target_decision='declined' then
    update public.roulette_sessions set status='declined',resolved_at=now() where id=target_session_id;
    return 'declined';
  end if;
  select count(*) into accepted_count from public.roulette_responses rr
  where rr.session_id=target_session_id and rr.decision='accepted';
  if accepted_count=2 then
    update public.roulette_sessions set status='accepted',resolved_at=now() where id=target_session_id;
    return 'accepted';
  end if;
  return 'awaiting_other';
end;
$$;

create or replace function public.create_dominant_roulette_session(
  target_relationship_id uuid,
  target_category text,
  target_mode text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  caller_relation_role text;
  other_relation_role text;
  undecided boolean;
  chosen public.roulette_activity_pool%rowtype;
  new_session_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise')
     or target_mode not in ('remote','in_person') then
    raise exception 'Invalid Roulette category or context';
  end if;

  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;

  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  if not exists (
    select 1 from public.chat_conversations c
    where c.relationship_id=target_relationship_id
      and c.status='active'
      and auth.uid() in (c.requester_id,c.recipient_id)
  ) then
    raise exception 'Open the active relationship chat before using Roulette';
  end if;

  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  other_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.invitee_relation_role,'undefined')
    else coalesce(rel.initiator_relation_role,'undefined') end;
  undecided := coalesce(rel.initiator_relation_role,'undefined') = 'undefined'
    and coalesce(rel.invitee_relation_role,'undefined') = 'undefined';

  if not (undecided or (caller_relation_role = 'dominant'
      and other_relation_role in ('sub','slave'))) then
    raise exception 'Roulette is available to both participants while undecided, or to the assigned Top';
  end if;

  select * into chosen from public.roulette_activity_pool p
  where p.category = target_category and p.active = true
    and p.mode in (target_mode,'hybrid')
  order by random() limit 1;
  if not found then
    raise exception 'No Roulette activities available for this category and context';
  end if;

  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,
    duration_minutes,intensity,mode,completion_criteria,revealed_at,resolved_at,
    interaction_mode,display_mode,delivery_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,
    chosen.title,chosen.description,chosen.duration_minutes,chosen.intensity,
    chosen.mode,chosen.completion_criteria,now(),null,target_mode,'shared','local'
  ) returning id into new_session_id;

  return new_session_id;
end;
$$;


-- Keep point-action gallery locks intact while applying durable block revocation.
create or replace function public.can_view_private_gallery(p_owner_id uuid,p_relationship_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  viewer uuid:=(select auth.uid());
  owner_role text;
  viewer_role text;
begin
  if viewer is null then return false; end if;
  if viewer=p_owner_id then return true; end if;
  if not public.can_access_relationship_content(p_relationship_id) then return false; end if;
  if p_relationship_id is null or not public.is_age_verified(viewer) or not public.is_age_verified(p_owner_id) then return false; end if;
  if exists(select 1 from public.blocks b where (b.blocker_id=viewer and b.blocked_id=p_owner_id) or (b.blocker_id=p_owner_id and b.blocked_id=viewer)) then return false; end if;
  select * into rel from public.relationships r where r.id=p_relationship_id and r.status='active'
    and viewer in (r.initiator_id,r.invitee_id) and p_owner_id in (r.initiator_id,r.invitee_id);
  if not found then return false; end if;
  if public.has_active_relationship_point_action(rel.id,p_owner_id,'lock_gallery') then return false; end if;
  owner_role:=case when p_owner_id=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  viewer_role:=case when viewer=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  if owner_role in ('sub','slave') and viewer_role in ('dominant','undefined') then
    return coalesce((select gp.enabled from public.relationship_gallery_permissions gp where gp.relationship_id=rel.id and gp.owner_id=p_owner_id and gp.viewer_id=viewer),true);
  end if;
  return exists(select 1 from public.relationship_gallery_permissions gp where gp.relationship_id=rel.id and gp.owner_id=p_owner_id and gp.viewer_id=viewer and gp.enabled=true);
end;
$$;


-- Additional SECURITY DEFINER Roulette RPCs must share the same block gate.
create or replace function public.approve_roulette_local_task(target_session_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  caller_role text;
  other_role text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.created_by <> auth.uid() or s.status <> 'revealed'
     or s.delivery_mode <> 'local' or s.task_sent_at is not null
     or s.interaction_mode <> 'in_person' or s.display_mode<>'shared' then
    raise exception 'Only the creator can approve an unsent local physical task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status <> 'active'
     or not public.can_access_relationship_content(s.relationship_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  caller_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  other_role := case when auth.uid()=r.initiator_id
    then coalesce(r.invitee_relation_role,'undefined')
    else coalesce(r.initiator_relation_role,'undefined') end;

  if not (
    (coalesce(r.initiator_relation_role,'undefined')='undefined'
      and coalesce(r.invitee_relation_role,'undefined')='undefined')
    or (caller_role='dominant' and other_role in ('sub','slave'))
  ) then
    raise exception 'Only an equal undecided participant or the assigned Top may approve this task';
  end if;

  update public.roulette_sessions
  set local_approved_at=coalesce(local_approved_at,now())
  where id=target_session_id
  returning local_approved_at into s.local_approved_at;
  return s.local_approved_at;
end;
$$;

create or replace function public.approve_roulette_and_send_task(target_session_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  c public.chat_conversations%rowtype;
  caller_role text;
  other_role text;
  message_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.status <> 'revealed' or s.created_by <> auth.uid()
     or s.task_sent_at is not null or s.delivery_mode not in ('local','chat') or s.display_mode<>'shared' then
    raise exception 'Only the creator can explicitly send an unsent revealed task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status <> 'active'
     or auth.uid() not in (r.initiator_id,r.invitee_id)
     or not public.can_access_relationship_content(s.relationship_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  caller_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  other_role := case when auth.uid()=r.initiator_id
    then coalesce(r.invitee_relation_role,'undefined')
    else coalesce(r.initiator_relation_role,'undefined') end;

  if not (
    (coalesce(r.initiator_relation_role,'undefined')='undefined'
      and coalesce(r.invitee_relation_role,'undefined')='undefined')
    or (caller_role='dominant' and other_role in ('sub','slave'))
  ) then
    raise exception 'Only an equal undecided participant or the assigned Top may send this task';
  end if;

  select * into c from public.chat_conversations
  where relationship_id=s.relationship_id and status='active'
    and (requester_id=auth.uid() or recipient_id=auth.uid())
  order by created_at desc limit 1 for update;
  if not found then raise exception 'An active chat must be opened before sending a Roulette task'; end if;

  insert into public.chat_messages(conversation_id,sender_id,body,roulette_session_id)
  values (
    c.id,auth.uid(),
    'Roulette-opgave: ' || coalesce(s.title,'Aktivitet') || E'\n\n' ||
    coalesce(s.description,'') || E'\n\n' ||
    'Afslutningskriterium: ' || coalesce(s.completion_criteria,'Følg den aftalte opgave.') ||
    E'\n\n' || 'Varighed: ' || coalesce(s.duration_minutes::text,'Ikke angivet') || ' minutter.' ||
    case when nullif(s.task_options->>'clothing','') is not null
      then E'\nPåklædning: ' || (s.task_options->>'clothing') else '' end ||
    case when nullif(s.task_options->>'equipment','') is not null
      then E'\nRemedier: ' || (s.task_options->>'equipment') else '' end ||
    case when nullif(s.task_options->>'timeframe','') is not null
      then E'\nTidshorisont: ' || (s.task_options->>'timeframe') else '' end,
    s.id
  ) returning id into message_id;

  update public.roulette_sessions
  set delivery_mode='chat',dominant_approved_at=now(),task_sent_at=now()
  where id=target_session_id;

  return message_id;
end;
$$;

create or replace function public.update_dominant_roulette_options(
  target_session_id uuid,
  target_options jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  caller_role text;
  other_role text;
  normalized jsonb;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if coalesce(jsonb_typeof(target_options),'') <> 'object'
     or (target_options - array['clothing','equipment','timeframe']) <> '{}'::jsonb
     or coalesce(length(target_options->>'clothing'),0)>200
     or coalesce(length(target_options->>'equipment'),0)>200
     or coalesce(length(target_options->>'timeframe'),0)>40 then
    raise exception 'Invalid Roulette options';
  end if;

  normalized := jsonb_strip_nulls(jsonb_build_object(
    'clothing',nullif(btrim(target_options->>'clothing'),''),
    'equipment',nullif(btrim(target_options->>'equipment'),''),
    'timeframe',nullif(btrim(target_options->>'timeframe'),'')
  ));

  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.created_by<>auth.uid() or s.status<>'revealed'
     or s.task_sent_at is not null or s.delivery_mode not in ('local','chat') or s.display_mode<>'shared' then
    raise exception 'Only the creator may adjust an unsent Roulette task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status<>'active'
     or not public.can_access_relationship_content(s.relationship_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  caller_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  other_role := case when auth.uid()=r.initiator_id
    then coalesce(r.invitee_relation_role,'undefined')
    else coalesce(r.initiator_relation_role,'undefined') end;

  if not (
    (coalesce(r.initiator_relation_role,'undefined')='undefined'
      and coalesce(r.invitee_relation_role,'undefined')='undefined')
    or (caller_role='dominant' and other_role in ('sub','slave'))
  ) then
    raise exception 'Only an equal undecided participant or the assigned Top may adjust this task';
  end if;

  update public.roulette_sessions set task_options=normalized where id=target_session_id;
  return normalized;
end;
$$;

create or replace function public.get_my_pending_roulette_tasks(target_relationship_id uuid)
returns table(
  id uuid,title text,description text,completion_criteria text,
  duration_minutes integer,interaction_mode text,task_options jsonb,created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not public.is_relationship_participant(target_relationship_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'Relationship participant required';
  end if;
  return;
end;
$$;

create or replace function public.respond_to_dominant_roulette_task(
  target_session_id uuid,
  target_decision text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  recipient_role text;
  creator_role text;
  undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid task response'; end if;

  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.status<>'revealed' or s.delivery_mode<>'chat'
     or s.task_sent_at is null or s.created_by=auth.uid() then
    raise exception 'No delivered task is awaiting your response';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status<>'active'
     or auth.uid() not in (r.initiator_id,r.invitee_id)
     or not public.can_access_relationship_content(s.relationship_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'The relationship is no longer active';
  end if;

  undecided := coalesce(r.initiator_relation_role,'undefined')='undefined'
    and coalesce(r.invitee_relation_role,'undefined')='undefined';
  recipient_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  creator_role := case when s.created_by=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;

  if not (
    (undecided)
    or (creator_role='dominant' and recipient_role in ('sub','slave'))
  ) then
    raise exception 'Only the task recipient may respond';
  end if;

  update public.roulette_sessions set status=target_decision,resolved_at=now()
  where id=target_session_id;

  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision)
  on conflict (session_id,user_id) do update
    set decision=excluded.decision,responded_at=now();

  return target_decision;
end;
$$;

-- ===== supabase/migrations/20261211059000_revoke_online_visibility_after_block.sql =====

-- Durable relationship block revocation also applies to online presence.
-- Unblocking must not restore relationship-scoped visibility or opt-ins.

create or replace function public.set_relationship_online_visibility(p_relationship_id uuid,p_enabled boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare rel public.relationships%rowtype; my_role text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and auth.uid() in (r.initiator_id,r.invitee_id);
  if not found then raise exception 'Relationship participant required'; end if;

  -- Consent withdrawal must remain available even after a block, role change,
  -- pause, end, or loss of profile consent. Enabling visibility is the privileged action.
  if not p_enabled then
    delete from public.relationship_presence_preferences
    where relationship_id=p_relationship_id and visible_user_id=auth.uid();
    return true;
  end if;

  if rel.status <> 'active'
     or not public.can_access_relationship_content(rel.id) then
    raise exception 'Active relationship required';
  end if;
  my_role:=case when rel.initiator_id=auth.uid()
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  if my_role not in ('dominant','undefined') then
    raise exception 'Only a Dominant or Undefined participant may control their own online visibility';
  end if;
  if not public.is_age_verified(auth.uid())
     or not public.has_active_profile_consent(auth.uid()) then
    raise exception 'Active profile consent and age verification required';
  end if;

  insert into public.relationship_presence_preferences(
    relationship_id,visible_user_id,enabled,updated_at
  ) values(p_relationship_id,auth.uid(),true,now())
  on conflict(relationship_id,visible_user_id)
  do update set enabled=true,updated_at=now();
  return true;
end;
$$;
create or replace function public.set_my_online_presence()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  if not public.is_age_verified(auth.uid())
     or not public.has_active_profile_consent(auth.uid())
     or not exists (
       select 1
       from public.relationship_presence_preferences pref
       join public.relationships r on r.id=pref.relationship_id
       where pref.visible_user_id=auth.uid()
         and pref.enabled=true
         and r.status='active'
         and public.can_access_relationship_content(r.id)
         and (
           (r.initiator_id=auth.uid() and r.initiator_relation_role in ('dominant','undefined'))
           or (r.invitee_id=auth.uid() and r.invitee_relation_role in ('dominant','undefined'))
         )
     ) then
    delete from public.user_presence where user_id=auth.uid();
    return false;
  end if;

  insert into public.user_presence(user_id,last_heartbeat_at)
  values(auth.uid(),clock_timestamp())
  on conflict(user_id) do update
    set last_heartbeat_at=excluded.last_heartbeat_at;
  return true;
end;
$$;

create or replace function public.get_online_status(p_user_ids uuid[])
returns table(user_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  with requested as (
    select distinct requested_id as id
    from unnest(coalesce(p_user_ids,array[]::uuid[])) as requested_id
    where requested_id is not null
    limit 100
  )
  select target.id
  from requested target
  join public.user_presence presence
    on presence.user_id=target.id
   and presence.last_heartbeat_at>now()-interval '90 seconds'
  where auth.uid() is not null
    and public.is_age_verified(auth.uid())
    and target.id<>auth.uid()
    and public.is_age_verified(target.id)
    and public.has_active_profile_consent(target.id)
    and not exists (
      select 1 from public.blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=target.id)
         or (b.blocker_id=target.id and b.blocked_id=auth.uid())
    )
    and exists (
      select 1
      from public.relationships r
      join public.relationship_presence_preferences pref
        on pref.relationship_id=r.id
       and pref.visible_user_id=target.id
       and pref.enabled=true
      where r.status='active'
        and ((r.initiator_id=auth.uid() and r.invitee_id=target.id)
          or (r.initiator_id=target.id and r.invitee_id=auth.uid()))
        and public.can_access_relationship_content(r.id)
        and ((r.initiator_id=target.id and r.initiator_relation_role in ('dominant','undefined'))
          or (r.invitee_id=target.id and r.invitee_relation_role in ('dominant','undefined')))
        and not (
          public.has_active_relationship_point_action(r.id,auth.uid(),'hide_online')
          and (
            (r.initiator_id=auth.uid() and r.initiator_relation_role in ('sub','slave')
              and r.invitee_id=target.id and r.invitee_relation_role='dominant')
            or
            (r.invitee_id=auth.uid() and r.invitee_relation_role in ('sub','slave')
              and r.initiator_id=target.id and r.initiator_relation_role='dominant')
          )
        )
    );
$$;

create or replace function public.get_my_online_visibility()
returns table(relationship_id uuid,enabled boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select pref.relationship_id,pref.enabled
  from public.relationship_presence_preferences pref
  join public.relationships r on r.id=pref.relationship_id
  where pref.visible_user_id=auth.uid()
    and r.status='active'
    and auth.uid() in (r.initiator_id,r.invitee_id)
    and public.can_access_relationship_content(r.id);
$$;

revoke all on function public.set_relationship_online_visibility(uuid,boolean) from public,anon;
revoke all on function public.set_my_online_presence() from public,anon;
revoke all on function public.get_online_status(uuid[]) from public,anon;
revoke all on function public.get_my_online_visibility() from public,anon;
grant execute on function public.set_relationship_online_visibility(uuid,boolean) to authenticated;
grant execute on function public.set_my_online_presence() to authenticated;
grant execute on function public.get_online_status(uuid[]) to authenticated;
grant execute on function public.get_my_online_visibility() to authenticated;

-- ===== supabase/migrations/20261211060000_participant_boundary_profiles.sql =====

-- Participant-owned, versioned boundaries. This migration deliberately does not
-- classify existing Roulette activities or infer boundaries from free-text rulesets.
-- The catalog is server-maintained; no catalog entries are seeded until reviewed.

create table if not exists public.boundary_attribute_catalog (
  catalog_version integer not null check (catalog_version > 0),
  attribute_key text not null check (attribute_key ~ '^[a-z][a-z0-9_]{1,63}$'),
  allowed_values text[] not null check (
    cardinality(allowed_values) > 0
    and array_position(allowed_values, null) is null
  ),
  is_active boolean not null default true,
  reviewed_at timestamptz not null default now(),
  primary key (catalog_version, attribute_key)
);

create table if not exists public.participant_boundary_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  version integer not null default 0 check (version >= 0),
  catalog_version integer,
  status text not null default 'draft'
    check (status in ('draft','active','withdrawn')),
  updated_at timestamptz not null default now(),
  withdrawn_at timestamptz,
  check (
    (status = 'withdrawn' and withdrawn_at is not null)
    or (status <> 'withdrawn' and withdrawn_at is null)
  )
);

create table if not exists public.participant_boundary_items (
  profile_user_id uuid not null,
  catalog_version integer not null,
  attribute_key text not null,
  attribute_value text not null,
  severity text not null check (severity in ('hard','soft')),
  created_at timestamptz not null default now(),
  primary key (profile_user_id, attribute_key),
  foreign key (profile_user_id)
    references public.participant_boundary_profiles(user_id) on delete cascade,
  foreign key (catalog_version, attribute_key)
    references public.boundary_attribute_catalog(catalog_version, attribute_key)
);

alter table public.boundary_attribute_catalog enable row level security;
alter table public.participant_boundary_profiles enable row level security;
alter table public.participant_boundary_items enable row level security;

drop policy if exists boundary_catalog_read_active on public.boundary_attribute_catalog;
create policy boundary_catalog_read_active
on public.boundary_attribute_catalog for select to authenticated
using (is_active);

drop policy if exists participant_boundary_profiles_read_own on public.participant_boundary_profiles;
create policy participant_boundary_profiles_read_own
on public.participant_boundary_profiles for select to authenticated
using (user_id = (select auth.uid()));

drop policy if exists participant_boundary_items_read_own on public.participant_boundary_items;
create policy participant_boundary_items_read_own
on public.participant_boundary_items for select to authenticated
using (profile_user_id = (select auth.uid()));

revoke all on public.boundary_attribute_catalog from public, anon, authenticated;
revoke all on public.participant_boundary_profiles from public, anon, authenticated;
revoke all on public.participant_boundary_items from public, anon, authenticated;
grant select on public.boundary_attribute_catalog to authenticated;
grant select on public.participant_boundary_profiles to authenticated;
grant select on public.participant_boundary_items to authenticated;

create or replace function public.save_my_boundary_profile(
  p_items jsonb,
  p_activate boolean default false
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_catalog_version integer;
  next_version integer;
  profile_status text;
  item jsonb;
  item_count integer;
  distinct_count integer;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if p_activate is null or jsonb_typeof(p_items) is distinct from 'array' then
    raise exception 'Boundary items must be a JSON array';
  end if;

  select max(c.catalog_version) into current_catalog_version
  from public.boundary_attribute_catalog c
  where c.is_active = true;

  if current_catalog_version is null then
    raise exception 'Boundary catalog unavailable';
  end if;

  select count(*) into item_count
  from jsonb_array_elements(p_items) as x(value);

  if exists (
    select 1
    from jsonb_array_elements(p_items) as x(value)
    where jsonb_typeof(x.value) <> 'object'
       or (x.value - array['attribute_key','value','severity']) <> '{}'::jsonb
       or case when jsonb_typeof(x.value) = 'object'
          then (select count(*) from jsonb_object_keys(x.value)) <> 3
          else true
       end
       or jsonb_typeof(x.value->'attribute_key') <> 'string'
       or jsonb_typeof(x.value->'value') <> 'string'
       or jsonb_typeof(x.value->'severity') <> 'string'
       or coalesce(x.value->>'attribute_key','') = ''
       or coalesce(x.value->>'value','') = ''
       or x.value->>'severity' not in ('hard','soft')
  ) then
    raise exception 'Invalid boundary item';
  end if;

  select count(distinct x.value->>'attribute_key') into distinct_count
  from jsonb_array_elements(p_items) as x(value);

  if item_count <> distinct_count then
    raise exception 'Duplicate boundary attribute';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(p_items) as x(value)
    left join public.boundary_attribute_catalog c
      on c.catalog_version = current_catalog_version
     and c.attribute_key = x.value->>'attribute_key'
     and c.is_active = true
    where c.attribute_key is null
       or not ((x.value->>'value') = any(c.allowed_values))
  ) then
    raise exception 'Unknown or unsupported boundary attribute value';
  end if;

  profile_status := case when p_activate then 'active' else 'draft' end;

  insert into public.participant_boundary_profiles(
    user_id, version, catalog_version, status, updated_at, withdrawn_at
  ) values (
    auth.uid(), 1, current_catalog_version, profile_status, clock_timestamp(), null
  )
  on conflict (user_id) do update
    set version = public.participant_boundary_profiles.version + 1,
        catalog_version = excluded.catalog_version,
        status = excluded.status,
        updated_at = clock_timestamp(),
        withdrawn_at = null
  returning version into next_version;

  delete from public.participant_boundary_items
  where profile_user_id = auth.uid();

  for item in
    select value from jsonb_array_elements(p_items)
  loop
    insert into public.participant_boundary_items(
      profile_user_id, catalog_version, attribute_key, attribute_value, severity
    ) values (
      auth.uid(), current_catalog_version, item->>'attribute_key',
      item->>'value', item->>'severity'
    );
  end loop;

  return next_version;
end;
$$;

create or replace function public.withdraw_my_boundary_profile()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  insert into public.participant_boundary_profiles(
    user_id, version, catalog_version, status, updated_at, withdrawn_at
  ) values (
    auth.uid(), 1, null, 'withdrawn', clock_timestamp(), clock_timestamp()
  )
  on conflict (user_id) do update
    set version = public.participant_boundary_profiles.version + 1,
        status = 'withdrawn',
        updated_at = clock_timestamp(),
        withdrawn_at = clock_timestamp();

  delete from public.participant_boundary_items
  where profile_user_id = auth.uid();

  return true;
end;
$$;

revoke all on function public.save_my_boundary_profile(jsonb,boolean) from public, anon;
revoke all on function public.withdraw_my_boundary_profile() from public, anon;
grant execute on function public.save_my_boundary_profile(jsonb,boolean) to authenticated;
grant execute on function public.withdraw_my_boundary_profile() to authenticated;

comment on table public.boundary_attribute_catalog is
  'Server-maintained, reviewed catalog. Browser clients cannot write catalog definitions.';
comment on table public.participant_boundary_profiles is
  'Private participant-owned boundary profile with monotonic version; separate from relationship ruleset history.';
comment on table public.participant_boundary_items is
  'Private participant-owned hard/soft boundary selections validated against the server catalog.';
comment on function public.save_my_boundary_profile(jsonb,boolean) is
  'Atomically replaces the caller own boundary profile and increments its version. Only catalog-defined attributes and values are accepted.';
comment on function public.withdraw_my_boundary_profile() is
  'Withdraws the caller own boundary profile and removes its items, regardless of relationship state.';

-- ===== supabase/migrations/20261211070000_roulette_boundary_enforcement.sql =====

-- Reviewed, versioned Roulette boundary catalog and fail-closed activity filter.
-- This migration only changes the development branch. It does not deploy to Supabase.

insert into public.boundary_attribute_catalog
  (catalog_version, attribute_key, allowed_values, is_active)
values
  (1, 'physical_contact', array['none','non_intimate','intimate'], true),
  (1, 'public_setting', array['private','public'], true),
  (1, 'body_exposure', array['none','partial','full'], true),
  (1, 'pain', array['none','mild','high'], true),
  (1, 'restraint', array['none','light','restrictive'], true),
  (1, 'humiliation', array['none','mild','high'], true),
  (1, 'financial_commitment', array['none','low','high'], true)
on conflict (catalog_version, attribute_key) do nothing;

alter table public.roulette_activity_pool
  add column if not exists boundary_reviewed_at timestamptz;

create table if not exists public.roulette_activity_boundary_requirements (
  activity_id uuid not null references public.roulette_activity_pool(id) on delete cascade,
  catalog_version integer not null,
  attribute_key text not null,
  required_value text not null,
  created_at timestamptz not null default now(),
  primary key (activity_id, catalog_version, attribute_key),
  foreign key (catalog_version, attribute_key)
    references public.boundary_attribute_catalog(catalog_version, attribute_key)
);

alter table public.roulette_activity_boundary_requirements enable row level security;
revoke all on public.roulette_activity_boundary_requirements from public, anon, authenticated;

-- Existing curated activities have been reviewed against the current catalog.
-- Their requirements are deliberately conservative: no contact, exposure, pain,
-- restraint, humiliation, public setting, or financial commitment.
insert into public.roulette_activity_boundary_requirements
  (activity_id, catalog_version, attribute_key, required_value)
select p.id, 1, c.attribute_key,
       case c.attribute_key
         when 'public_setting' then 'private'
         else 'none'
       end
from public.roulette_activity_pool p
cross join public.boundary_attribute_catalog c
where p.active = true
  and c.catalog_version = 1
  and c.is_active = true
on conflict (activity_id, catalog_version, attribute_key) do nothing;

update public.roulette_activity_pool p
set boundary_reviewed_at = clock_timestamp()
where p.active = true
  and not exists (
    select 1
    from public.boundary_attribute_catalog c
    where c.catalog_version = 1
      and c.is_active = true
      and not exists (
        select 1
        from public.roulette_activity_boundary_requirements r
        where r.activity_id = p.id
          and r.catalog_version = c.catalog_version
          and r.attribute_key = c.attribute_key
      )
  );

-- An activity is eligible only when BOTH participants have active profiles
-- for the current catalog, the activity has a complete reviewed classification,
-- and neither participant has a hard boundary exceeded by the activity.
create or replace function public.is_roulette_activity_allowed(
  target_activity_id uuid,
  participant_a uuid,
  participant_b uuid
)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  current_catalog_version integer;
  active_attribute_count integer;
  requirement_count integer;
begin
  if target_activity_id is null
     or participant_a is null
     or participant_b is null
     or participant_a = participant_b then
    return false;
  end if;

  select max(c.catalog_version) into current_catalog_version
  from public.boundary_attribute_catalog c
  where c.is_active = true;

  if current_catalog_version is null then
    return false;
  end if;

  if not exists (
    select 1 from public.participant_boundary_profiles p
    where p.user_id = participant_a
      and p.status = 'active'
      and p.catalog_version = current_catalog_version
  ) or not exists (
    select 1 from public.participant_boundary_profiles p
    where p.user_id = participant_b
      and p.status = 'active'
      and p.catalog_version = current_catalog_version
  ) then
    return false;
  end if;

  select count(*) into active_attribute_count
  from public.boundary_attribute_catalog c
  where c.catalog_version = current_catalog_version
    and c.is_active = true;

  select count(*) into requirement_count
  from public.roulette_activity_boundary_requirements r
  where r.activity_id = target_activity_id
    and r.catalog_version = current_catalog_version;

  if requirement_count <> active_attribute_count
     or exists (
       select 1
       from public.boundary_attribute_catalog c
       where c.catalog_version = current_catalog_version
         and c.is_active = true
         and not exists (
           select 1
           from public.roulette_activity_boundary_requirements r
           where r.activity_id = target_activity_id
             and r.catalog_version = c.catalog_version
             and r.attribute_key = c.attribute_key
         )
     )
     or exists (
       select 1
       from public.roulette_activity_boundary_requirements r
       left join public.boundary_attribute_catalog c
         on c.catalog_version = r.catalog_version
        and c.attribute_key = r.attribute_key
        and c.is_active = true
       where r.activity_id = target_activity_id
         and r.catalog_version = current_catalog_version
         and c.attribute_key is null
     ) then
    return false;
  end if;

  if exists (
    select 1
    from public.participant_boundary_items b
    join public.boundary_attribute_catalog c
      on c.catalog_version = b.catalog_version
     and c.attribute_key = b.attribute_key
     and c.is_active = true
    where b.profile_user_id in (participant_a, participant_b)
      and b.catalog_version = current_catalog_version
      and array_position(c.allowed_values, b.attribute_value) is null
  ) then
    return false;
  end if;

  if not exists (
    select 1
    from public.roulette_activity_pool a
    where a.id = target_activity_id
      and a.active = true
      and a.boundary_reviewed_at is not null
  ) then
    return false;
  end if;

  -- Missing catalog values or incomplete classifications fail closed.
  if exists (
    select 1
    from public.roulette_activity_boundary_requirements r
    join public.boundary_attribute_catalog c
      on c.catalog_version = r.catalog_version
     and c.attribute_key = r.attribute_key
     and c.is_active = true
    where r.activity_id = target_activity_id
      and r.catalog_version = current_catalog_version
      and array_position(c.allowed_values, r.required_value) is null
  ) then
    return false;
  end if;

  -- A boundary value is the highest level the participant permits.
  -- Until the UI can present and collect an explicit soft-boundary review,
  -- both hard and soft exceedances are blocked conservatively.
  if exists (
    select 1
    from public.participant_boundary_items b
    join public.boundary_attribute_catalog c
      on c.catalog_version = b.catalog_version
     and c.attribute_key = b.attribute_key
     and c.is_active = true
    join public.roulette_activity_boundary_requirements r
      on r.activity_id = target_activity_id
     and r.catalog_version = b.catalog_version
     and r.attribute_key = b.attribute_key
    where b.profile_user_id in (participant_a, participant_b)
      and b.severity in ('hard','soft')
      and array_position(c.allowed_values, r.required_value)
          > array_position(c.allowed_values, b.attribute_value)
  ) then
    return false;
  end if;

  return true;
end;
$$;

revoke all on function public.is_roulette_activity_allowed(uuid,uuid,uuid)
  from public, anon, authenticated;

-- A profile change invalidates any open Roulette result for that participant.
-- This prevents an already-revealed activity from remaining actionable after
-- either participant changes or withdraws their boundary profile.
create or replace function public.cancel_open_roulette_after_boundary_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  changed_user_id uuid;
begin
  changed_user_id := coalesce(new.user_id, old.user_id);

  update public.roulette_sessions s
  set status = 'cancelled',
      resolved_at = clock_timestamp()
  from public.relationships r
  where r.id = s.relationship_id
    and changed_user_id in (r.initiator_id, r.invitee_id)
    and s.status in ('waiting','revealed');

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

drop trigger if exists cancel_roulette_after_boundary_profile_change
  on public.participant_boundary_profiles;
create trigger cancel_roulette_after_boundary_profile_change
after insert or update or delete
on public.participant_boundary_profiles
for each row execute function public.cancel_open_roulette_after_boundary_change();

comment on table public.boundary_attribute_catalog is
  'Reviewed ordered safety dimensions. Boundary values represent the maximum level a participant permits.';
comment on table public.roulette_activity_boundary_requirements is
  'Server-maintained complete classification for each Roulette activity. Unreviewed or incomplete activities are ineligible.';
comment on function public.is_roulette_activity_allowed(uuid,uuid,uuid) is
  'Fail-closed shared filter: requires current active profiles for both participants and blocks any activity exceeding either hard boundary.';

-- ===== supabase/migrations/20261211080000_roulette_boundary_integration.sql =====

-- Enforce the shared boundary filter at the Roulette reveal and acceptance points.
-- No client-side filtering is trusted for safety.

create or replace function public.mark_roulette_ready(target_session_id uuid)
returns table(session_status text, activity_title text, activity_description text, activity_duration integer, activity_intensity text, activity_mode text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  ready_count integer;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into session_row from public.roulette_sessions s
  where s.id = target_session_id for update;
  if not found or session_row.display_mode <> 'shared'
     or session_row.delivery_mode <> 'chat'
     or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
  end if;

  select * into relationship_row from public.relationships r
  where r.id = session_row.relationship_id for update;
  if not found or relationship_row.status <> 'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;

  if session_row.status <> 'waiting' then
    return query select session_row.status,
      case when session_row.status in ('revealed','accepted','declined') then session_row.title else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.description else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.duration_minutes else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.intensity else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.mode else null end;
    return;
  end if;

  insert into public.roulette_ready(session_id,user_id)
  values(target_session_id,auth.uid()) on conflict do nothing;

  select count(*) into ready_count
  from public.roulette_ready rr
  where rr.session_id = target_session_id;

  if ready_count = 2 then
    select * into chosen
    from public.roulette_activity_pool p
    where p.category = session_row.category
      and p.active = true
      and p.mode in (session_row.interaction_mode,'hybrid')
      and public.is_roulette_activity_allowed(
        p.id, relationship_row.initiator_id, relationship_row.invitee_id
      )
    order by random()
    limit 1;

    if not found then
      raise exception 'No reviewed Roulette activity fits both active boundary profiles';
    end if;

    update public.roulette_sessions s set
      status='revealed',
      activity_id=chosen.id,
      title=chosen.title,
      description=chosen.description,
      duration_minutes=chosen.duration_minutes,
      intensity=chosen.intensity,
      mode=chosen.mode,
      completion_criteria=chosen.completion_criteria,
      revealed_at=clock_timestamp()
    where s.id=target_session_id returning * into session_row;
  end if;

  return query select session_row.status,
    case when session_row.status='revealed' then session_row.title else null end,
    case when session_row.status='revealed' then session_row.description else null end,
    case when session_row.status='revealed' then session_row.duration_minutes else null end,
    case when session_row.status='revealed' then session_row.intensity else null end,
    case when session_row.status='revealed' then session_row.mode else null end;
end;
$$;

create or replace function public.respond_roulette(target_session_id uuid, target_decision text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  accepted_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid response'; end if;

  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or session_row.display_mode <> 'shared'
     or session_row.delivery_mode <> 'chat'
     or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
  end if;
  if session_row.status <> 'revealed' then
    raise exception 'Roulette result is not awaiting a response';
  end if;

  if target_decision = 'accepted' then
    select * into relationship_row from public.relationships r
    where r.id = session_row.relationship_id for update;
    if not found or relationship_row.status <> 'active'
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id) then
      raise exception 'Both verified adults must remain in an active relationship';
    end if;

    if not public.is_roulette_activity_allowed(
      session_row.activity_id,
      relationship_row.initiator_id,
      relationship_row.invitee_id
    ) then
      update public.roulette_sessions
      set status='cancelled',resolved_at=clock_timestamp()
      where id=target_session_id;
      return 'cancelled';
    end if;
  end if;

  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision);

  if target_decision='declined' then
    update public.roulette_sessions
    set status='declined',resolved_at=clock_timestamp()
    where id=target_session_id;
    return 'declined';
  end if;

  select count(*) into accepted_count
  from public.roulette_responses rr
  where rr.session_id=target_session_id and rr.decision='accepted';

  if accepted_count=2 then
    update public.roulette_sessions
    set status='accepted',resolved_at=clock_timestamp()
    where id=target_session_id;
    return 'accepted';
  end if;

  return 'awaiting_other';
end;
$$;

comment on function public.mark_roulette_ready(uuid) is
  'Reveals only activities that pass the server-side boundary filter for both relationship participants.';
comment on function public.respond_roulette(uuid,text) is
  'Requires a fresh boundary check before acceptance; either participant can still decline.';

-- ===== supabase/migrations/20261211090000_participant_boundary_consent.sql =====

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

-- ===== supabase/migrations/20261211100000_roulette_boundary_transition_guard.sql =====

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

-- ===== supabase/migrations/20261211110000_roulette_soft_boundary_consent.sql =====

-- Explicit, participant-owned, short-lived consent for soft-boundary conflicts.
-- Scope: delivered Dominant-led chat tasks only. Shared Roulette and local approvals
-- remain strict until their own review UX is implemented.

create or replace function public.is_roulette_activity_hard_allowed(
  target_activity_id uuid,
  participant_a uuid,
  participant_b uuid
)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  current_catalog_version integer;
  active_attribute_count integer;
  requirement_count integer;
begin
  if target_activity_id is null
     or participant_a is null
     or participant_b is null
     or participant_a = participant_b then
    return false;
  end if;

  select max(c.catalog_version) into current_catalog_version
  from public.boundary_attribute_catalog c
  where c.is_active = true;

  if current_catalog_version is null then
    return false;
  end if;

  if not exists (
    select 1 from public.participant_boundary_profiles p
    where p.user_id = participant_a
      and p.status = 'active'
      and p.catalog_version = current_catalog_version
  ) or not exists (
    select 1 from public.participant_boundary_profiles p
    where p.user_id = participant_b
      and p.status = 'active'
      and p.catalog_version = current_catalog_version
  ) then
    return false;
  end if;

  select count(*) into active_attribute_count
  from public.boundary_attribute_catalog c
  where c.catalog_version = current_catalog_version
    and c.is_active = true;

  select count(*) into requirement_count
  from public.roulette_activity_boundary_requirements r
  where r.activity_id = target_activity_id
    and r.catalog_version = current_catalog_version;

  if requirement_count <> active_attribute_count
     or exists (
       select 1
       from public.boundary_attribute_catalog c
       where c.catalog_version = current_catalog_version
         and c.is_active = true
         and not exists (
           select 1
           from public.roulette_activity_boundary_requirements r
           where r.activity_id = target_activity_id
             and r.catalog_version = c.catalog_version
             and r.attribute_key = c.attribute_key
         )
     )
     or exists (
       select 1
       from public.roulette_activity_boundary_requirements r
       left join public.boundary_attribute_catalog c
         on c.catalog_version = r.catalog_version
        and c.attribute_key = r.attribute_key
        and c.is_active = true
       where r.activity_id = target_activity_id
         and r.catalog_version = current_catalog_version
         and c.attribute_key is null
     ) then
    return false;
  end if;

  if exists (
    select 1
    from public.participant_boundary_items b
    join public.boundary_attribute_catalog c
      on c.catalog_version = b.catalog_version
     and c.attribute_key = b.attribute_key
     and c.is_active = true
    where b.profile_user_id in (participant_a, participant_b)
      and b.catalog_version = current_catalog_version
      and array_position(c.allowed_values, b.attribute_value) is null
  ) then
    return false;
  end if;

  if not exists (
    select 1
    from public.roulette_activity_pool a
    where a.id = target_activity_id
      and a.active = true
      and a.boundary_reviewed_at is not null
  ) then
    return false;
  end if;

  -- Missing catalog values or incomplete classifications fail closed.
  if exists (
    select 1
    from public.roulette_activity_boundary_requirements r
    join public.boundary_attribute_catalog c
      on c.catalog_version = r.catalog_version
     and c.attribute_key = r.attribute_key
     and c.is_active = true
    where r.activity_id = target_activity_id
      and r.catalog_version = current_catalog_version
      and array_position(c.allowed_values, r.required_value) is null
  ) then
    return false;
  end if;

  -- A boundary value is the highest level the participant permits.
  -- Soft exceedances are intentionally allowed by this helper only;
  -- the recipient must approve their own exact conflict before acceptance.
  if exists (
    select 1
    from public.participant_boundary_items b
    join public.boundary_attribute_catalog c
      on c.catalog_version = b.catalog_version
     and c.attribute_key = b.attribute_key
     and c.is_active = true
    join public.roulette_activity_boundary_requirements r
      on r.activity_id = target_activity_id
     and r.catalog_version = b.catalog_version
     and r.attribute_key = b.attribute_key
    where b.profile_user_id in (participant_a, participant_b)
      and b.severity = 'hard'
      and array_position(c.allowed_values, r.required_value)
          > array_position(c.allowed_values, b.attribute_value)
  ) then
    return false;
  end if;

  return true;
end;
$$;

create table if not exists public.participant_roulette_soft_boundary_approvals (
  session_id uuid not null references public.roulette_sessions(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  activity_id uuid not null references public.roulette_activity_pool(id),
  catalog_version integer not null,
  profile_version integer not null,
  conflict_snapshot jsonb not null check (jsonb_typeof(conflict_snapshot) = 'array'),
  consent_text_version text not null check (consent_text_version = 'dominus-soft-boundary-2026-12-v1'),
  approved_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null,
  primary key (session_id,user_id),
  check (expires_at > approved_at and expires_at <= approved_at + interval '15 minutes')
);

alter table public.participant_roulette_soft_boundary_approvals enable row level security;
revoke all on public.participant_roulette_soft_boundary_approvals from public, anon, authenticated;

-- Private append-only event history for explicit approvals and withdrawals.
create table if not exists public.participant_roulette_soft_boundary_approval_events (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.roulette_sessions(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  event_type text not null check (event_type in ('approved','withdrawn')),
  activity_id uuid not null references public.roulette_activity_pool(id),
  catalog_version integer not null,
  profile_version integer not null,
  conflict_snapshot jsonb not null check (jsonb_typeof(conflict_snapshot)='array'),
  consent_text_version text not null check (consent_text_version='dominus-soft-boundary-2026-12-v1'),
  occurred_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz
);
alter table public.participant_roulette_soft_boundary_approval_events enable row level security;
revoke all on public.participant_roulette_soft_boundary_approval_events from public,anon,authenticated;

create or replace function public.roulette_soft_boundary_conflicts(
  target_activity_id uuid,
  target_user_id uuid
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(
    jsonb_build_object(
      'attribute_key', b.attribute_key,
      'boundary_value', b.attribute_value,
      'required_value', req.required_value,
      'catalog_version', b.catalog_version
    ) order by b.attribute_key
  ), '[]'::jsonb)
  from public.participant_boundary_items b
  join public.participant_boundary_profiles p
    on p.user_id = b.profile_user_id
   and p.status = 'active'
   and p.catalog_version = b.catalog_version
  join public.boundary_attribute_catalog c
    on c.catalog_version = b.catalog_version
   and c.attribute_key = b.attribute_key
   and c.is_active = true
  join public.roulette_activity_boundary_requirements req
    on req.activity_id = target_activity_id
   and req.catalog_version = b.catalog_version
   and req.attribute_key = b.attribute_key
  where b.profile_user_id = target_user_id
    and b.severity = 'soft'
    and array_position(c.allowed_values, req.required_value)
        > array_position(c.allowed_values, b.attribute_value);
$$;
revoke all on function public.roulette_soft_boundary_conflicts(uuid,uuid)
  from public, anon, authenticated;

create or replace function public.get_my_roulette_soft_boundary_review(target_session_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  current_profile_version integer;
  current_catalog_version integer;
  conflicts jsonb;
  approval public.participant_roulette_soft_boundary_approvals%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id;
  if not found or s.status <> 'revealed'
     or not (
       (s.created_by=auth.uid() and s.display_mode='shared')
       or (s.created_by<>auth.uid() and s.delivery_mode='chat' and s.task_sent_at is not null)
     ) then
    raise exception 'No task owned by this participant is awaiting soft-boundary review';
  end if;
  select * into r from public.relationships
  where id=s.relationship_id and status='active'
    and auth.uid() in (initiator_id,invitee_id);
  if not found
     or not public.can_access_relationship_content(s.relationship_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id)
     or not public.is_roulette_activity_hard_allowed(s.activity_id,r.initiator_id,r.invitee_id) then
    raise exception 'The task is not eligible for soft-boundary review';
  end if;

  select p.version,p.catalog_version into current_profile_version,current_catalog_version
  from public.participant_boundary_profiles p
  where p.user_id=auth.uid() and p.status='active';
  if current_profile_version is null then
    raise exception 'An active boundary profile is required';
  end if;

  conflicts := public.roulette_soft_boundary_conflicts(s.activity_id,auth.uid());
  select * into approval
  from public.participant_roulette_soft_boundary_approvals a
  where a.session_id=s.id and a.user_id=auth.uid();

  return jsonb_build_object(
    'session_id',s.id,
    'activity_id',s.activity_id,
    'required',jsonb_array_length(conflicts)>0,
    'conflicts',conflicts,
    'approved',approval.session_id is not null
      and approval.activity_id=s.activity_id
      and approval.catalog_version=current_catalog_version
      and approval.profile_version=current_profile_version
      and approval.conflict_snapshot=conflicts
      and approval.consent_text_version='dominus-soft-boundary-2026-12-v1'
      and approval.expires_at>statement_timestamp(),
    'approved_at',case when approval.session_id is not null then approval.approved_at else null end,
    'expires_at',case when approval.session_id is not null then approval.expires_at else null end
  );
end;
$$;

create or replace function public.approve_my_roulette_soft_boundary(target_session_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  profile_version_now integer;
  catalog_version_now integer;
  conflicts jsonb;
  approved_until timestamptz;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.status <> 'revealed'
     or not (
       (s.created_by=auth.uid() and s.display_mode='shared')
       or (s.created_by<>auth.uid() and s.delivery_mode='chat' and s.task_sent_at is not null)
     ) then
    raise exception 'Only a participant may approve their own conflict on the shared task';
  end if;
  select * into r from public.relationships
  where id=s.relationship_id and status='active'
    and auth.uid() in (initiator_id,invitee_id) for update;
  if not found or not public.can_access_relationship_content(s.relationship_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id)
     or not public.is_roulette_activity_hard_allowed(s.activity_id,r.initiator_id,r.invitee_id) then
    raise exception 'The task is not eligible for soft-boundary approval';
  end if;

  select p.version,p.catalog_version into profile_version_now,catalog_version_now
  from public.participant_boundary_profiles p
  where p.user_id=auth.uid() and p.status='active';
  if profile_version_now is null then
    raise exception 'An active boundary profile is required';
  end if;

  conflicts := public.roulette_soft_boundary_conflicts(s.activity_id,auth.uid());
  if jsonb_array_length(conflicts)=0 then
    raise exception 'No soft-boundary conflict requires approval';
  end if;

  approved_until := clock_timestamp() + interval '15 minutes';
  insert into public.participant_roulette_soft_boundary_approvals(
    session_id,user_id,activity_id,catalog_version,profile_version,
    conflict_snapshot,consent_text_version,approved_at,expires_at
  ) values (
    s.id,auth.uid(),s.activity_id,catalog_version_now,profile_version_now,
    conflicts,'dominus-soft-boundary-2026-12-v1',clock_timestamp(),approved_until
  )
  on conflict (session_id,user_id) do update set
    activity_id=excluded.activity_id,
    catalog_version=excluded.catalog_version,
    profile_version=excluded.profile_version,
    conflict_snapshot=excluded.conflict_snapshot,
    consent_text_version=excluded.consent_text_version,
    approved_at=excluded.approved_at,
    expires_at=excluded.expires_at;

  insert into public.participant_roulette_soft_boundary_approval_events(
    session_id,user_id,event_type,activity_id,catalog_version,profile_version,
    conflict_snapshot,consent_text_version,occurred_at,expires_at
  ) values (
    s.id,auth.uid(),'approved',s.activity_id,catalog_version_now,profile_version_now,
    conflicts,'dominus-soft-boundary-2026-12-v1',clock_timestamp(),approved_until
  );
  return approved_until;
end;
$$;

create or replace function public.withdraw_my_roulette_soft_boundary_approval(target_session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions
  where id=target_session_id for update;
  if not found or s.status <> 'revealed'
     or auth.uid() not in (
       select r.initiator_id from public.relationships r where r.id=s.relationship_id
       union
       select r.invitee_id from public.relationships r where r.id=s.relationship_id
     ) then
    raise exception 'Only a participant may withdraw approval before acceptance';
  end if;
  insert into public.participant_roulette_soft_boundary_approval_events(
    session_id,user_id,event_type,activity_id,catalog_version,profile_version,
    conflict_snapshot,consent_text_version,occurred_at,expires_at
  )
  select a.session_id,a.user_id,'withdrawn',a.activity_id,a.catalog_version,a.profile_version,
         a.conflict_snapshot,a.consent_text_version,clock_timestamp(),a.expires_at
  from public.participant_roulette_soft_boundary_approvals a
  where a.session_id=s.id and a.user_id=auth.uid();

  delete from public.participant_roulette_soft_boundary_approvals a
  where a.session_id=s.id and a.user_id=auth.uid();
  return found;
end;
$$;

revoke all on function public.get_my_roulette_soft_boundary_review(uuid)
  from public, anon;
revoke all on function public.approve_my_roulette_soft_boundary(uuid)
  from public, anon;
revoke all on function public.withdraw_my_roulette_soft_boundary_approval(uuid)
  from public, anon;
grant execute on function public.get_my_roulette_soft_boundary_review(uuid)
  to authenticated;
grant execute on function public.approve_my_roulette_soft_boundary(uuid)
  to authenticated;
grant execute on function public.withdraw_my_roulette_soft_boundary_approval(uuid)
  to authenticated;

-- Delivery is only a proposal: hard conflicts still block, soft conflicts are
-- disclosed to the recipient and require that recipient's own fresh approval.
-- Local approval remains strict. Final acceptance requires all current soft
-- approvals, with unchanged activity/profile/catalog snapshots and <=15m age.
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
  participant_id uuid;
  current_profile_version integer;
  current_catalog_version integer;
  current_conflicts jsonb;
  approval public.participant_roulette_soft_boundary_approvals%rowtype;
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
  if not must_check then return new; end if;

  select r.initiator_id,r.invitee_id into participant_a,participant_b
  from public.relationships r
  where r.id=new.relationship_id and r.status='active';

  if participant_a is null or participant_b is null
     or not public.is_age_verified(participant_a)
     or not public.is_age_verified(participant_b) then
    raise exception 'Roulette task requires an active relationship, verified adults, and compatible boundary profiles';
  end if;

  if new.local_approved_at is not null and
     (tg_op='INSERT' or old.local_approved_at is null) then
    if not public.is_roulette_activity_allowed(new.activity_id,participant_a,participant_b) then
      raise exception 'Roulette task requires an active relationship, verified adults, and compatible boundary profiles';
    end if;
  elsif new.task_sent_at is not null and
        (tg_op='INSERT' or old.task_sent_at is null) then
    if new.delivery_mode <> 'chat'
       or new.display_mode <> 'shared'
       or not public.is_roulette_activity_hard_allowed(new.activity_id,participant_a,participant_b) then
      raise exception 'Roulette task requires an active relationship, verified adults, and compatible boundary profiles';
    end if;

    -- The creator must personally clear their own soft conflict before delivery.
    current_conflicts := public.roulette_soft_boundary_conflicts(new.activity_id,new.created_by);
    if jsonb_array_length(current_conflicts)>0 then
      select p.version,p.catalog_version into current_profile_version,current_catalog_version
      from public.participant_boundary_profiles p
      where p.user_id=new.created_by and p.status='active';
      select * into approval
      from public.participant_roulette_soft_boundary_approvals a
      where a.session_id=new.id and a.user_id=new.created_by;
      if approval.session_id is null
         or approval.activity_id is distinct from new.activity_id
         or approval.profile_version is distinct from current_profile_version
         or approval.catalog_version is distinct from current_catalog_version
         or approval.conflict_snapshot is distinct from current_conflicts
         or approval.consent_text_version <> 'dominus-soft-boundary-2026-12-v1'
         or approval.expires_at <= clock_timestamp() then
        raise exception 'The task creator must personally approve their own soft-boundary conflicts before delivery';
      end if;
    end if;
  end if;

  if new.status='accepted' and
     (tg_op='INSERT' or old.status is distinct from 'accepted') then
    if not public.is_roulette_activity_hard_allowed(new.activity_id,participant_a,participant_b) then
      raise exception 'Roulette task requires an active relationship, verified adults, and compatible boundary profiles';
    end if;
    foreach participant_id in array array[participant_a,participant_b] loop
      current_conflicts := public.roulette_soft_boundary_conflicts(new.activity_id,participant_id);
      if jsonb_array_length(current_conflicts)>0 then
        select p.version,p.catalog_version into current_profile_version,current_catalog_version
        from public.participant_boundary_profiles p
        where p.user_id=participant_id and p.status='active';
        select * into approval
        from public.participant_roulette_soft_boundary_approvals a
        where a.session_id=new.id and a.user_id=participant_id;
        if approval.session_id is null
           or approval.activity_id is distinct from new.activity_id
           or approval.profile_version is distinct from current_profile_version
           or approval.catalog_version is distinct from current_catalog_version
           or approval.conflict_snapshot is distinct from current_conflicts
           or approval.consent_text_version <> 'dominus-soft-boundary-2026-12-v1'
           or approval.expires_at <= clock_timestamp() then
          raise exception 'Each participant must personally approve their current soft-boundary conflicts before accepting';
        end if;
      end if;
    end loop;
  end if;
  return new;
end;
$$;

revoke all on function public.enforce_roulette_boundaries_on_commit()
  from public,anon,authenticated;

comment on table public.participant_roulette_soft_boundary_approvals is
  'Private immutable-by-client approval snapshots. Each participant may approve only their own soft conflicts for one shared Roulette task; approvals expire after 15 minutes.';
comment on function public.approve_my_roulette_soft_boundary(uuid) is
  'Records only the authenticated participant own explicit soft-boundary approval, bound to activity and profile/catalog versions for 15 minutes.';

comment on function public.is_roulette_activity_hard_allowed(uuid,uuid,uuid) is
  'Fail-closed hard-boundary filter for delivered proposals; soft conflicts require participant-owned, current approval before delivery or acceptance.';

comment on table public.participant_roulette_soft_boundary_approval_events is
  'Private append-only server-written audit trail of participant-owned soft-boundary approvals and withdrawals.';

-- ===== supabase/migrations/20261212120000_informational_relationship_boundary_lists.sql =====

-- Convert personal boundaries from Roulette eligibility rules into a
-- relationship-scoped information list. Preserve platform/relationship checks.
-- Forward migration only; historical migrations remain immutable.

alter table public.participant_boundary_profiles
  add column if not exists shared_with_partner boolean not null default false;

create or replace function public.save_my_boundary_profile(
  p_items jsonb,
  p_activate boolean default false
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_catalog_version integer;
  next_version integer;
  profile_status text;
  item jsonb;
  item_count integer;
  distinct_count integer;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if p_activate is null or jsonb_typeof(p_items) is distinct from 'array' then
    raise exception 'Boundary items must be a JSON array';
  end if;

  -- Enforce adult assurance and the participant's separate, current consent
  -- inside the privileged database function, never only in the browser UI.
  if not public.is_age_verified(auth.uid())
     or not exists (
       select 1
       from public.participant_boundary_consents c
       where c.user_id = auth.uid()
         and c.withdrawn_at is null
     ) then
    raise exception 'Active verified-adult boundary consent required';
  end if;

  select max(c.catalog_version) into current_catalog_version
  from public.boundary_attribute_catalog c
  where c.is_active = true;

  if current_catalog_version is null then
    raise exception 'Boundary catalog unavailable';
  end if;

  select count(*) into item_count
  from jsonb_array_elements(p_items) as x(value);

  if exists (
    select 1
    from jsonb_array_elements(p_items) as x(value)
    where jsonb_typeof(x.value) <> 'object'
       or (x.value - array['attribute_key','value']) <> '{}'::jsonb
       or case when jsonb_typeof(x.value) = 'object'
          then (select count(*) from jsonb_object_keys(x.value)) <> 2
          else true
       end
       or jsonb_typeof(x.value->'attribute_key') <> 'string'
       or jsonb_typeof(x.value->'value') <> 'string'
       or coalesce(x.value->>'attribute_key','') = ''
       or coalesce(x.value->>'value','') = ''
  ) then
    raise exception 'Invalid boundary item';
  end if;

  select count(distinct x.value->>'attribute_key') into distinct_count
  from jsonb_array_elements(p_items) as x(value);

  if item_count <> distinct_count then
    raise exception 'Duplicate boundary attribute';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(p_items) as x(value)
    left join public.boundary_attribute_catalog c
      on c.catalog_version = current_catalog_version
     and c.attribute_key = x.value->>'attribute_key'
     and c.is_active = true
    where c.attribute_key is null
       or not ((x.value->>'value') = any(c.allowed_values))
  ) then
    raise exception 'Unknown or unsupported boundary attribute value';
  end if;

  profile_status := case when p_activate then 'active' else 'draft' end;

  insert into public.participant_boundary_profiles(
    user_id, version, catalog_version, status, updated_at, withdrawn_at,
    shared_with_partner
  ) values (
    auth.uid(), 1, current_catalog_version, profile_status, clock_timestamp(), null,
    p_activate
  )
  on conflict (user_id) do update
    set version = public.participant_boundary_profiles.version + 1,
        catalog_version = excluded.catalog_version,
        status = excluded.status,
        updated_at = clock_timestamp(),
        withdrawn_at = null,
        shared_with_partner = excluded.shared_with_partner
  returning version into next_version;

  delete from public.participant_boundary_items
  where profile_user_id = auth.uid();

  for item in
    select value from jsonb_array_elements(p_items)
  loop
    insert into public.participant_boundary_items(
      profile_user_id, catalog_version, attribute_key, attribute_value
    ) values (
      auth.uid(), current_catalog_version, item->>'attribute_key', item->>'value'
    );
  end loop;

  return next_version;
end;
$$;

create or replace function public.withdraw_my_boundary_profile()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  insert into public.participant_boundary_profiles(
    user_id, version, catalog_version, status, updated_at, withdrawn_at,
    shared_with_partner
  ) values (
    auth.uid(), 1, null, 'withdrawn', clock_timestamp(), clock_timestamp(), false
  )
  on conflict (user_id) do update
    set version = public.participant_boundary_profiles.version + 1,
        status = 'withdrawn',
        updated_at = clock_timestamp(),
        withdrawn_at = clock_timestamp(),
        shared_with_partner = false;

  delete from public.participant_boundary_items
  where profile_user_id = auth.uid();

  return true;
end;
$$;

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
        shared_with_partner = false,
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

revoke all on function public.save_my_boundary_profile(jsonb,boolean)
  from public, anon;
grant execute on function public.save_my_boundary_profile(jsonb,boolean)
  to authenticated;

-- Validate that an activity is active and completely classified. This remains
-- a platform content-quality check, not a comparison with a participant's list.
create or replace function public.is_roulette_activity_classified(
  target_activity_id uuid
)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  current_catalog_version integer;
  active_attribute_count integer;
  requirement_count integer;
begin
  if target_activity_id is null then return false; end if;

  select max(c.catalog_version) into current_catalog_version
  from public.boundary_attribute_catalog c
  where c.is_active = true;
  if current_catalog_version is null then return false; end if;

  if not exists (
    select 1 from public.roulette_activity_pool p
    where p.id = target_activity_id
      and p.active = true
      and p.boundary_reviewed_at is not null
  ) then
    return false;
  end if;

  select count(*) into active_attribute_count
  from public.boundary_attribute_catalog c
  where c.catalog_version = current_catalog_version
    and c.is_active = true;

  select count(*) into requirement_count
  from public.roulette_activity_boundary_requirements r
  where r.activity_id = target_activity_id
    and r.catalog_version = current_catalog_version;

  if requirement_count <> active_attribute_count then return false; end if;

  if exists (
    select 1
    from public.boundary_attribute_catalog c
    where c.catalog_version = current_catalog_version
      and c.is_active = true
      and not exists (
        select 1 from public.roulette_activity_boundary_requirements r
        where r.activity_id = target_activity_id
          and r.catalog_version = c.catalog_version
          and r.attribute_key = c.attribute_key
      )
  ) then
    return false;
  end if;

  if exists (
    select 1
    from public.roulette_activity_boundary_requirements r
    left join public.boundary_attribute_catalog c
      on c.catalog_version = r.catalog_version
     and c.attribute_key = r.attribute_key
     and c.is_active = true
    where r.activity_id = target_activity_id
      and r.catalog_version = current_catalog_version
      and (
        c.attribute_key is null
        or array_position(c.allowed_values, r.required_value) is null
      )
  ) then
    return false;
  end if;

  return true;
end;
$$;

create or replace function public.is_roulette_activity_allowed(
  target_activity_id uuid,
  participant_a uuid,
  participant_b uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select target_activity_id is not null
     and participant_a is not null
     and participant_b is not null
     and participant_a <> participant_b
     and public.is_roulette_activity_classified(target_activity_id);
$$;

create or replace function public.is_roulette_activity_hard_allowed(
  target_activity_id uuid,
  participant_a uuid,
  participant_b uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_roulette_activity_allowed(
    target_activity_id, participant_a, participant_b
  );
$$;

revoke all on function public.is_roulette_activity_classified(uuid)
  from public, anon, authenticated;
revoke all on function public.is_roulette_activity_allowed(uuid,uuid,uuid)
  from public, anon, authenticated;
revoke all on function public.is_roulette_activity_hard_allowed(uuid,uuid,uuid)
  from public, anon, authenticated;

-- Updating or withdrawing a personal list must not cancel an unrelated task.
drop trigger if exists cancel_roulette_after_boundary_profile_change
  on public.participant_boundary_profiles;
drop function if exists public.cancel_open_roulette_after_boundary_change();

-- Remove the redundant per-task soft-boundary approval ceremony and its private
-- approval/audit snapshots. Normal task acceptance remains the task-level choice.
drop function if exists public.get_my_roulette_soft_boundary_review(uuid);
drop function if exists public.approve_my_roulette_soft_boundary(uuid);
drop function if exists public.withdraw_my_roulette_soft_boundary_approval(uuid);
drop function if exists public.roulette_soft_boundary_conflicts(uuid,uuid);
drop table if exists public.participant_roulette_soft_boundary_approvals;
drop table if exists public.participant_roulette_soft_boundary_approval_events;

-- Keep the central transition guard for active relationship and age checks,
-- but no longer require personal boundary profiles or compare their values.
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

  if not must_check then return new; end if;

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
    raise exception 'Roulette task requires an active relationship, verified adults, and a reviewed activity';
  end if;

  return new;
end;
$$;

revoke all on function public.enforce_roulette_boundaries_on_commit()
  from public, anon, authenticated;

-- Remove the legacy hard/soft implementation only after all dependent
-- server functions have been replaced or retired. Existing preference values
-- are preserved; only the obsolete severity classifier is removed.
alter table public.participant_boundary_items
  drop column if exists severity;

-- Return only the active partner's activated list to a member of that active,
-- age-verified relationship. Drafts and withdrawn lists remain invisible.
create or replace function public.get_my_relationship_boundary_list(
  target_relationship_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  partner_id uuid;
  profile_version integer;
  profile_updated_at timestamptz;
  items jsonb;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select * into rel
  from public.relationships r
  where r.id = target_relationship_id
    and r.status = 'active'
    and auth.uid() in (r.initiator_id, r.invitee_id);

  if not found
     or not public.can_access_relationship_content(target_relationship_id)
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Active relationship participant access required';
  end if;

  partner_id := case
    when auth.uid() = rel.initiator_id then rel.invitee_id
    else rel.initiator_id
  end;

  select p.version, p.updated_at
    into profile_version, profile_updated_at
  from public.participant_boundary_profiles p
  where p.user_id = partner_id
    and p.status = 'active'
    and p.shared_with_partner = true
    and exists (
      select 1 from public.participant_boundary_consents c
      where c.user_id = p.user_id and c.withdrawn_at is null
    );

  if profile_version is null then
    return jsonb_build_object('active', false, 'items', '[]'::jsonb);
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'attribute_key', b.attribute_key,
      'value', b.attribute_value
    ) order by b.attribute_key
  ), '[]'::jsonb)
  into items
  from public.participant_boundary_items b
  where b.profile_user_id = partner_id;

  return jsonb_build_object(
    'active', true,
    'version', profile_version,
    'updated_at', profile_updated_at,
    'items', coalesce(items, '[]'::jsonb)
  );
end;
$$;

revoke all on function public.get_my_relationship_boundary_list(uuid)
  from public, anon;
grant execute on function public.get_my_relationship_boundary_list(uuid)
  to authenticated;

comment on table public.participant_boundary_profiles is
  'Participant-owned versioned boundary list. Drafts and active-but-unshared lists are owner-only; the participant explicitly activates sharing with the partner in an active relationship.';
comment on table public.participant_boundary_items is
  'Participant-owned preference entries. Entries are informational and do not gate Roulette eligibility.';
comment on function public.is_roulette_activity_allowed(uuid,uuid,uuid) is
  'Checks reviewed activity classification only. Personal boundary lists are informational and are not Roulette blockers.';
comment on function public.get_my_relationship_boundary_list(uuid) is
  'Returns only the partner own explicitly shared active boundary list to a verified participant in the active relationship. Drafts, unshared and withdrawn lists are never returned.';

-- ===== supabase/migrations/20261212130000_relationship_private_profile_photo.sql =====

-- Relationship-scoped profile photo selected by the governing participant
-- from the other participant's private gallery. Never changes public profile data.

create table if not exists public.relationship_private_profile_photos (
  relationship_id uuid primary key references public.relationships(id) on delete cascade,
  subject_user_id uuid not null references auth.users(id) on delete cascade,
  selected_by uuid not null references auth.users(id) on delete cascade,
  gallery_item_id uuid not null references public.private_gallery_items(id) on delete cascade,
  updated_at timestamptz not null default now(),
  constraint relationship_private_photo_distinct check (subject_user_id <> selected_by)
);

alter table public.relationship_private_profile_photos enable row level security;

create or replace function public.can_read_relationship_private_profile_photo(
  p_relationship_id uuid,
  p_subject_user_id uuid,
  p_selected_by uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null
    and exists (
      select 1 from public.relationships r
      where r.id=p_relationship_id
        and r.status='active'
        and auth.uid() in (r.initiator_id,r.invitee_id)
        and p_subject_user_id in (r.initiator_id,r.invitee_id)
        and p_selected_by in (r.initiator_id,r.invitee_id)
        and public.is_age_verified(r.initiator_id)
        and public.is_age_verified(r.invitee_id)
        and not exists (
          select 1 from public.blocks b
          where (b.blocker_id=r.initiator_id and b.blocked_id=r.invitee_id)
             or (b.blocker_id=r.invitee_id and b.blocked_id=r.initiator_id)
        )
    );
$$;

revoke all on function public.can_read_relationship_private_profile_photo(uuid,uuid,uuid)
  from public,anon;
grant execute on function public.can_read_relationship_private_profile_photo(uuid,uuid,uuid)
  to authenticated;

drop policy if exists "Relationship private profile photo participants read"
  on public.relationship_private_profile_photos;
create policy "Relationship private profile photo participants read"
on public.relationship_private_profile_photos
for select to authenticated
using (
  public.can_read_relationship_private_profile_photo(
    relationship_id,subject_user_id,selected_by
  )
);

revoke all on table public.relationship_private_profile_photos from anon, authenticated;
grant select on table public.relationship_private_profile_photos to authenticated;

create or replace function public.set_relationship_private_profile_photo(
  p_relationship_id uuid,
  p_gallery_item_id uuid default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  partner_id uuid;
  my_role text;
  partner_role text;
  gallery_item public.private_gallery_items%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and r.status='active'
    and auth.uid() in (r.initiator_id,r.invitee_id)
  for update;

  if not found then raise exception 'Active relationship required'; end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Verified adult participants required';
  end if;
  if exists (
    select 1 from public.blocks b
    where (b.blocker_id=rel.initiator_id and b.blocked_id=rel.invitee_id)
       or (b.blocker_id=rel.invitee_id and b.blocked_id=rel.initiator_id)
  ) then raise exception 'Blocked relationship'; end if;

  partner_id := case when auth.uid()=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  my_role := case when auth.uid()=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  partner_role := case when partner_id=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;

  if my_role not in ('dominant','undefined') then
    raise exception 'Only the governing participant can select the relationship photo';
  end if;
  if partner_role not in ('sub','slave') then
    raise exception 'The selected participant must have a Sub or Slave role';
  end if;

  if p_gallery_item_id is null then
    delete from public.relationship_private_profile_photos
    where relationship_id=p_relationship_id;
    return true;
  end if;

  select * into gallery_item
  from public.private_gallery_items i
  where i.id=p_gallery_item_id
    and i.owner_id=partner_id;

  if not found then raise exception 'Image must belong to the other participant private gallery'; end if;
  if not public.can_view_private_gallery(partner_id,p_relationship_id) then
    raise exception 'Private gallery access is not available';
  end if;

  insert into public.relationship_private_profile_photos(
    relationship_id,subject_user_id,selected_by,gallery_item_id,updated_at
  ) values (
    p_relationship_id,partner_id,auth.uid(),p_gallery_item_id,clock_timestamp()
  )
  on conflict (relationship_id) do update
    set subject_user_id=excluded.subject_user_id,
        selected_by=excluded.selected_by,
        gallery_item_id=excluded.gallery_item_id,
        updated_at=clock_timestamp();

  return true;
end;
$$;

revoke all on function public.set_relationship_private_profile_photo(uuid,uuid)
  from public,anon;
grant execute on function public.set_relationship_private_profile_photo(uuid,uuid)
  to authenticated;

create or replace function public.get_my_relationship_private_profile_photo(
  p_relationship_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  photo jsonb;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and r.status='active'
    and auth.uid() in (r.initiator_id,r.invitee_id);

  if not found
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or exists (
       select 1 from public.blocks b
       where (b.blocker_id=rel.initiator_id and b.blocked_id=rel.invitee_id)
          or (b.blocker_id=rel.invitee_id and b.blocked_id=rel.initiator_id)
     ) then
    raise exception 'Active relationship participant access required';
  end if;

  select jsonb_build_object(
    'gallery_item_id',i.id,
    'object_path',i.object_path,
    'caption',i.caption,
    'content_type',i.content_type,
    'updated_at',p.updated_at
  ) into photo
  from public.relationship_private_profile_photos p
  join public.private_gallery_items i on i.id=p.gallery_item_id
  where p.relationship_id=p_relationship_id
    and p.subject_user_id in (rel.initiator_id,rel.invitee_id)
    and p.selected_by in (rel.initiator_id,rel.invitee_id)
    and i.owner_id=p.subject_user_id;

  return coalesce(photo,jsonb_build_object('selected',false));
end;
$$;

revoke all on function public.get_my_relationship_private_profile_photo(uuid)
  from public,anon;
grant execute on function public.get_my_relationship_private_profile_photo(uuid)
  to authenticated;

-- The selected image remains a private-gallery object. Grant read access only
-- to the two members of this active relation, subject to age/block checks.
create or replace function public.can_read_private_gallery_object(p_path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.private_gallery_items i
    where i.object_path=p_path
      and (
        i.owner_id=(select auth.uid())
        or exists (
          select 1 from public.relationships r
          where r.status='active'
            and (select auth.uid()) in (r.initiator_id,r.invitee_id)
            and i.owner_id in (r.initiator_id,r.invitee_id)
            and public.can_view_private_gallery(i.owner_id,r.id)
        )
        or exists (
          select 1
          from public.relationship_private_profile_photos p
          join public.relationships r on r.id=p.relationship_id
          where p.gallery_item_id=i.id
            and p.subject_user_id=i.owner_id
            and r.status='active'
            and (select auth.uid()) in (r.initiator_id,r.invitee_id)
            and p.subject_user_id in (r.initiator_id,r.invitee_id)
            and p.selected_by in (r.initiator_id,r.invitee_id)
            and public.is_age_verified(r.initiator_id)
            and public.is_age_verified(r.invitee_id)
            and not exists (
              select 1 from public.blocks b
              where (b.blocker_id=r.initiator_id and b.blocked_id=r.invitee_id)
                 or (b.blocker_id=r.invitee_id and b.blocked_id=r.initiator_id)
            )
        )
      )
  );
$$;

revoke all on function public.can_read_private_gallery_object(text)
  from public,anon;
grant execute on function public.can_read_private_gallery_object(text)
  to authenticated;

-- A role swap changes who the relation profile represents. Clear the old
-- selection so the newly submissive participant is not shown with the former one.
create or replace function public.reset_relationship_private_profile_photo_on_role_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_subject uuid;
  new_subject uuid;
begin
  old_subject := case
    when coalesce(old.initiator_relation_role,'undefined') in ('sub','slave') then old.initiator_id
    when coalesce(old.invitee_relation_role,'undefined') in ('sub','slave') then old.invitee_id
    else null
  end;
  new_subject := case
    when coalesce(new.initiator_relation_role,'undefined') in ('sub','slave') then new.initiator_id
    when coalesce(new.invitee_relation_role,'undefined') in ('sub','slave') then new.invitee_id
    else null
  end;

  if old_subject is distinct from new_subject then
    delete from public.relationship_private_profile_photos
    where relationship_id=new.id;
  end if;
  return new;
end;
$$;

revoke all on function public.reset_relationship_private_profile_photo_on_role_change()
  from public,anon,authenticated;
drop trigger if exists reset_relationship_private_profile_photo_on_role_change
  on public.relationships;
create trigger reset_relationship_private_profile_photo_on_role_change
after update of initiator_relation_role,invitee_relation_role
on public.relationships
for each row
execute function public.reset_relationship_private_profile_photo_on_role_change();

comment on table public.relationship_private_profile_photos is
  'Relationship-only avatar selected by the governing participant from the other participant private gallery. Never modifies public profile photo.';

-- ===== supabase/migrations/20261212140000_asymmetric_gallery_authority.sql =====

-- Enforce DOMINUS asymmetric private-gallery authority.
-- The governing/undecided participant always controls their own gallery access.
-- A Sub/Slave cannot change permissions; their gallery is always visible to the
-- governing/undecided partner in an active, verified, unblocked relationship.

create or replace function public.can_view_private_gallery(p_owner_id uuid,p_relationship_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
  viewer uuid := (select auth.uid());
  owner_role text;
  viewer_role text;
begin
  if viewer is null then return false; end if;
  if viewer=p_owner_id then return true; end if;
  if p_relationship_id is null then return false; end if;
  if not public.is_age_verified(viewer) or not public.is_age_verified(p_owner_id) then return false; end if;
  if exists (
    select 1 from public.blocks b
    where (b.blocker_id=viewer and b.blocked_id=p_owner_id)
       or (b.blocker_id=p_owner_id and b.blocked_id=viewer)
  ) then return false; end if;

  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and r.status='active'
    and viewer in (r.initiator_id,r.invitee_id)
    and p_owner_id in (r.initiator_id,r.invitee_id);
  if not found then return false; end if;

  owner_role := case when p_owner_id=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  viewer_role := case when viewer=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;

  -- A time-limited lock_gallery action restricts only the Sub/Slave participant's
  -- access to the governing participant's own gallery. It never blocks the
  -- governing participant from viewing the Sub/Slave gallery.
  if owner_role in ('dominant','undefined')
     and viewer_role in ('sub','slave')
     and exists (
       select 1 from public.relationship_point_actions pa
       where pa.relationship_id=rel.id
         and pa.subject_id=viewer
         and pa.action_code='lock_gallery'
         and pa.revoked_at is null
         and pa.expires_at>now()
     ) then
    return false;
  end if;

  -- Governing/undecided partner always has access to a Sub/Slave gallery.
  if owner_role in ('sub','slave') and viewer_role in ('dominant','undefined') then
    return true;
  end if;

  -- The Sub/Slave only sees a governing/undecided partner's gallery when
  -- that gallery owner explicitly grants access. When both are undecided,
  -- the owner still controls their own gallery through the same setting.
  if owner_role in ('dominant','undefined')
     and viewer_role in ('sub','slave','undefined') then
    return coalesce((
      select gp.enabled
      from public.relationship_gallery_permissions gp
      where gp.relationship_id=rel.id
        and gp.owner_id=p_owner_id
        and gp.viewer_id=viewer
    ),false);
  end if;

  return false;
end;
$$;

revoke all on function public.can_view_private_gallery(uuid,uuid) from public,anon;
grant execute on function public.can_view_private_gallery(uuid,uuid) to authenticated;

create or replace function public.set_relationship_gallery_access(
  p_relationship_id uuid,
  p_enabled boolean
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
  other_user uuid;
  my_role text;
begin
  if (select auth.uid()) is null then
    raise exception 'Authentication required';
  end if;

  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and r.status='active'
    and (select auth.uid()) in (r.initiator_id,r.invitee_id)
  for update;

  if not found then raise exception 'Active relationship required'; end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Verified adult participants required';
  end if;
  if exists (
    select 1 from public.blocks b
    where (b.blocker_id=rel.initiator_id and b.blocked_id=rel.invitee_id)
       or (b.blocker_id=rel.invitee_id and b.blocked_id=rel.initiator_id)
  ) then raise exception 'Blocked relationship'; end if;

  other_user := case when (select auth.uid())=rel.initiator_id
    then rel.invitee_id else rel.initiator_id end;
  my_role := case when (select auth.uid())=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;

  if my_role not in ('dominant','undefined') then
    raise exception 'Only the governing or undecided participant can manage their own gallery access';
  end if;

  insert into public.relationship_gallery_permissions(
    relationship_id,owner_id,viewer_id,enabled,updated_at
  ) values (
    p_relationship_id,(select auth.uid()),other_user,p_enabled,now()
  )
  on conflict (relationship_id,owner_id,viewer_id) do update
    set enabled=excluded.enabled,updated_at=now();

  return true;
end;
$$;

revoke all on function public.set_relationship_gallery_access(uuid,boolean) from public,anon;
grant execute on function public.set_relationship_gallery_access(uuid,boolean) to authenticated;

comment on function public.can_view_private_gallery(uuid,uuid) is
  'Private gallery access: governing/undecided participant always sees Sub/Slave gallery; only governing/undecided owner can grant access to their own gallery.';
comment on function public.set_relationship_gallery_access(uuid,boolean) is
  'Only dominant or undefined relationship participant may grant/revoke access to their own private gallery.';

-- ===== supabase/migrations/20261212160000_private_physical_roulette_options.sql =====

-- Keep the private physical Roulette path feature-complete: prerequisites are
-- stored atomically before the private result is returned to its creator.
create or replace function public.create_top_only_roulette_session_with_options(
  target_relationship_id uuid,
  target_category text,
  target_options jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  normalized jsonb;
  new_session_id uuid;
begin
  if coalesce(jsonb_typeof(target_options),'') <> 'object'
     or (target_options - array['clothing','equipment','timeframe']) <> '{}'::jsonb
     or coalesce(length(target_options->>'clothing'),0)>200
     or coalesce(length(target_options->>'equipment'),0)>200
     or coalesce(length(target_options->>'timeframe'),0)>40 then
    raise exception 'Invalid Roulette options';
  end if;

  normalized := jsonb_strip_nulls(jsonb_build_object(
    'clothing',nullif(btrim(target_options->>'clothing'),''),
    'equipment',nullif(btrim(target_options->>'equipment'),''),
    'timeframe',nullif(btrim(target_options->>'timeframe'),'')
  ));

  new_session_id := public.create_top_only_roulette_session(
    target_relationship_id,target_category
  );

  update public.roulette_sessions
  set task_options=normalized
  where id=new_session_id
    and created_by=auth.uid()
    and display_mode='top_only'
    and interaction_mode='in_person';

  if not found then
    raise exception 'Private physical Roulette session could not be initialized';
  end if;

  return new_session_id;
end;
$$;

revoke all on function public.create_top_only_roulette_session_with_options(uuid,text,jsonb) from public,anon;
grant execute on function public.create_top_only_roulette_session_with_options(uuid,text,jsonb) to authenticated;

-- ===== supabase/migrations/20261212170000_enforce_gallery_block_revocation.sql =====

-- Keep private gallery access aligned with durable relationship revocation.
-- Unblocking must not restore any partner gallery access or permit new sharing.
create or replace function public.can_view_private_gallery(p_owner_id uuid,p_relationship_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
  viewer uuid := (select auth.uid());
  owner_role text;
  viewer_role text;
begin
  if viewer is null then return false; end if;
  if viewer=p_owner_id then return true; end if;
  if p_relationship_id is null then return false; end if;
  if not public.is_age_verified(viewer) or not public.is_age_verified(p_owner_id) then return false; end if;

  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and r.status='active'
    and viewer in (r.initiator_id,r.invitee_id)
    and p_owner_id in (r.initiator_id,r.invitee_id);
  if not found or not public.can_access_relationship_content(p_relationship_id) then
    return false;
  end if;

  owner_role := case when p_owner_id=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  viewer_role := case when viewer=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;

  if owner_role in ('dominant','undefined')
     and viewer_role in ('sub','slave')
     and exists (
       select 1 from public.relationship_point_actions pa
       where pa.relationship_id=rel.id
         and pa.subject_id=viewer
         and pa.action_code='lock_gallery'
         and pa.revoked_at is null
         and pa.paused_at is null
         and pa.expires_at>clock_timestamp()
     ) then
    return false;
  end if;

  if owner_role in ('sub','slave') and viewer_role in ('dominant','undefined') then
    return true;
  end if;

  if owner_role in ('dominant','undefined')
     and viewer_role in ('sub','slave','undefined') then
    return coalesce((
      select gp.enabled
      from public.relationship_gallery_permissions gp
      where gp.relationship_id=rel.id
        and gp.owner_id=p_owner_id
        and gp.viewer_id=viewer
    ),false);
  end if;

  return false;
end;
$$;

revoke all on function public.can_view_private_gallery(uuid,uuid) from public,anon;
grant execute on function public.can_view_private_gallery(uuid,uuid) to authenticated;

create or replace function public.set_relationship_gallery_access(
  p_relationship_id uuid,
  p_enabled boolean
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
  other_user uuid;
  my_role text;
begin
  if (select auth.uid()) is null then
    raise exception 'Authentication required';
  end if;

  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and r.status='active'
    and (select auth.uid()) in (r.initiator_id,r.invitee_id)
  for update;

  if not found or not public.can_access_relationship_content(p_relationship_id) then
    raise exception 'Relationship access is unavailable';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Verified adult participants required';
  end if;

  other_user := case when (select auth.uid())=rel.initiator_id
    then rel.invitee_id else rel.initiator_id end;
  my_role := case when (select auth.uid())=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;

  if my_role not in ('dominant','undefined') then
    raise exception 'Only the governing or undecided participant can manage their own gallery access';
  end if;

  insert into public.relationship_gallery_permissions(
    relationship_id,owner_id,viewer_id,enabled,updated_at
  ) values (
    p_relationship_id,(select auth.uid()),other_user,p_enabled,now()
  )
  on conflict (relationship_id,owner_id,viewer_id) do update
    set enabled=excluded.enabled,updated_at=now();

  return true;
end;
$$;

revoke all on function public.set_relationship_gallery_access(uuid,boolean) from public,anon;
grant execute on function public.set_relationship_gallery_access(uuid,boolean) to authenticated;

comment on function public.can_view_private_gallery(uuid,uuid) is
  'Private gallery access requires an active, unrevoked relationship. Blocking permanently revokes partner access until a future explicit reauthorization flow; owners retain access to their own images.';
comment on function public.set_relationship_gallery_access(uuid,boolean) is
  'Only dominant or undefined relationship participants may manage their own gallery access while shared relationship access remains authorized.';

-- ===== supabase/migrations/20261212180000_restore_top_governed_relationship_pause.sql =====

-- Restore the intended authority boundary in a forward-only migration.
-- Either participant may always end; only assigned Top (or both Ubestemt)
-- may pause or resume. This supersedes the later permissive override without
-- rewriting an already-recorded migration.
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
  elsif old.status = 'active' and new.status = 'paused' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can change its state'; end if;
    if not (
      (auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (
        coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined'
        and auth.uid() in (old.initiator_id,old.invitee_id)
      )
    ) then raise exception 'Only the assigned Top or a participant in an undecided relationship may pause it'; end if;
  elsif old.status = 'active' and new.status = 'ended' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can end it'; end if;
    new.ended_at := now();
  elsif old.status = 'paused' and new.status = 'active' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can resume it'; end if;
    if not (
      (auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (
        coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined'
        and auth.uid() in (old.initiator_id,old.invitee_id)
      )
    ) then raise exception 'Only the assigned Top or a participant in an undecided relationship may resume it'; end if;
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

-- ===== supabase/migrations/20261212181000_restore_private_roulette_role_permissions.sql =====

-- Preserve relationship-aware private physical Roulette permissions and optional rulesets.
-- Either the assigned Top or either participant in a genuinely undecided
-- relationship may create/confirm the private physical result.
create or replace function public.create_top_only_roulette_session(target_relationship_id uuid,target_category text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  new_session_id uuid;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise') then
    raise exception 'Invalid Roulette category';
  end if;
  select * into rel from public.relationships r where r.id=target_relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then
    raise exception 'An active, eligible relationship is required';
  end if;
  if not public.can_manage_roulette_relationship(target_relationship_id) then
    raise exception 'Only the assigned Top or an undecided participant may start private top-only Roulette';
  end if;
  select * into chosen from public.roulette_activity_pool p
  where p.category=target_category and p.active=true and p.mode in ('in_person','hybrid')
  order by random() limit 1;
  if not found then raise exception 'No physical Roulette activities in this category'; end if;
  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,duration_minutes,
    intensity,mode,completion_criteria,revealed_at,resolved_at,interaction_mode,display_mode,delivery_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,chosen.title,chosen.description,
    chosen.duration_minutes,chosen.intensity,chosen.mode,chosen.completion_criteria,now(),null,
    'in_person','top_only','local'
  ) returning id into new_session_id;
  return new_session_id;
end;
$$;

create or replace function public.confirm_top_only_roulette_session(target_session_id uuid,target_decision text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid decision'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or session_row.created_by<>auth.uid()
     or session_row.display_mode<>'top_only' or session_row.interaction_mode<>'in_person'
     or session_row.status<>'revealed' then
    raise exception 'Private physical Roulette result not found';
  end if;
  select * into rel from public.relationships r where r.id=session_row.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id)
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'An active, eligible relationship is required';
  end if;
  update public.roulette_sessions
  set status=target_decision,
      resolved_at=case when target_decision='declined' then now() else null end,
      top_only_confirmed_by=case when target_decision='accepted' then auth.uid() else null end,
      top_only_confirmed_at=case when target_decision='accepted' then now() else null end
  where id=target_session_id;
  return target_decision;
end;
$$;

revoke all on function public.create_top_only_roulette_session(uuid,text) from public,anon;
grant execute on function public.create_top_only_roulette_session(uuid,text) to authenticated;
revoke all on function public.confirm_top_only_roulette_session(uuid,text) from public,anon;
grant execute on function public.confirm_top_only_roulette_session(uuid,text) to authenticated;

-- ===== supabase/migrations/20261212190000_enforce_relationship_photo_revocation.sql =====

-- Close the private relationship-photo access path after durable block revocation.
-- General gallery sharing may be closed independently; a selected relationship
-- photo remains visible while the relationship is authorized. A block, however,
-- permanently revokes shared access even after the block row is removed.

create or replace function public.can_read_relationship_private_profile_photo(
  p_relationship_id uuid,
  p_subject_user_id uuid,
  p_selected_by uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null
    and public.can_access_relationship_content(p_relationship_id)
    and exists (
      select 1 from public.relationships r
      where r.id=p_relationship_id
        and r.status='active'
        and auth.uid() in (r.initiator_id,r.invitee_id)
        and p_subject_user_id in (r.initiator_id,r.invitee_id)
        and p_selected_by in (r.initiator_id,r.invitee_id)
        and public.is_age_verified(r.initiator_id)
        and public.is_age_verified(r.invitee_id)
    );
$$;

revoke all on function public.can_read_relationship_private_profile_photo(uuid,uuid,uuid)
  from public,anon;
grant execute on function public.can_read_relationship_private_profile_photo(uuid,uuid,uuid)
  to authenticated;

create or replace function public.set_relationship_private_profile_photo(
  p_relationship_id uuid,
  p_gallery_item_id uuid default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  partner_id uuid;
  my_role text;
  partner_role text;
  gallery_item public.private_gallery_items%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and r.status='active'
    and auth.uid() in (r.initiator_id,r.invitee_id)
  for update;

  if not found or not public.can_access_relationship_content(p_relationship_id) then
    raise exception 'Active relationship participant access required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Verified adult participants required';
  end if;

  partner_id := case when auth.uid()=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  my_role := case when auth.uid()=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  partner_role := case when partner_id=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;

  if my_role not in ('dominant','undefined') then
    raise exception 'Only the governing participant can select the relationship photo';
  end if;
  if partner_role not in ('sub','slave') then
    raise exception 'The selected participant must have a Sub or Slave role';
  end if;

  if p_gallery_item_id is null then
    delete from public.relationship_private_profile_photos
    where relationship_id=p_relationship_id;
    return true;
  end if;

  select * into gallery_item
  from public.private_gallery_items i
  where i.id=p_gallery_item_id
    and i.owner_id=partner_id;

  if not found then raise exception 'Image must belong to the other participant private gallery'; end if;
  if not public.can_view_private_gallery(partner_id,p_relationship_id) then
    raise exception 'Private gallery access is not available';
  end if;

  insert into public.relationship_private_profile_photos(
    relationship_id,subject_user_id,selected_by,gallery_item_id,updated_at
  ) values (
    p_relationship_id,partner_id,auth.uid(),p_gallery_item_id,clock_timestamp()
  )
  on conflict (relationship_id) do update
    set subject_user_id=excluded.subject_user_id,
        selected_by=excluded.selected_by,
        gallery_item_id=excluded.gallery_item_id,
        updated_at=clock_timestamp();

  return true;
end;
$$;

revoke all on function public.set_relationship_private_profile_photo(uuid,uuid)
  from public,anon;
grant execute on function public.set_relationship_private_profile_photo(uuid,uuid)
  to authenticated;

create or replace function public.get_my_relationship_private_profile_photo(
  p_relationship_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  photo jsonb;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and r.status='active'
    and auth.uid() in (r.initiator_id,r.invitee_id);

  if not found
     or not public.can_access_relationship_content(p_relationship_id)
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Active relationship participant access required';
  end if;

  select jsonb_build_object(
    'gallery_item_id',i.id,
    'object_path',i.object_path,
    'caption',i.caption,
    'content_type',i.content_type,
    'updated_at',p.updated_at
  ) into photo
  from public.relationship_private_profile_photos p
  join public.private_gallery_items i on i.id=p.gallery_item_id
  where p.relationship_id=p_relationship_id
    and p.subject_user_id in (rel.initiator_id,rel.invitee_id)
    and p.selected_by in (rel.initiator_id,rel.invitee_id)
    and i.owner_id=p.subject_user_id;

  return coalesce(photo,jsonb_build_object('selected',false));
end;
$$;

revoke all on function public.get_my_relationship_private_profile_photo(uuid)
  from public,anon;
grant execute on function public.get_my_relationship_private_profile_photo(uuid)
  to authenticated;

-- The image owner always retains access to their own object. Partner access
-- through the explicit relationship-photo selection requires the durable
-- relationship authorization helper, not merely an absent current block row.
create or replace function public.can_read_private_gallery_object(p_path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.private_gallery_items i
    where i.object_path=p_path
      and (
        i.owner_id=(select auth.uid())
        or exists (
          select 1 from public.relationships r
          where r.status='active'
            and (select auth.uid()) in (r.initiator_id,r.invitee_id)
            and i.owner_id in (r.initiator_id,r.invitee_id)
            and public.can_access_relationship_content(r.id)
            and public.can_view_private_gallery(i.owner_id,r.id)
        )
        or exists (
          select 1
          from public.relationship_private_profile_photos p
          join public.relationships r on r.id=p.relationship_id
          where p.gallery_item_id=i.id
            and p.subject_user_id=i.owner_id
            and r.status='active'
            and (select auth.uid()) in (r.initiator_id,r.invitee_id)
            and p.subject_user_id in (r.initiator_id,r.invitee_id)
            and p.selected_by in (r.initiator_id,r.invitee_id)
            and public.can_access_relationship_content(r.id)
            and public.is_age_verified(r.initiator_id)
            and public.is_age_verified(r.invitee_id)
        )
      )
  );
$$;

revoke all on function public.can_read_private_gallery_object(text)
  from public,anon;
grant execute on function public.can_read_private_gallery_object(text)
  to authenticated;

-- ===== supabase/migrations/20261212200000_enforce_private_gallery_storage_restriction.sql =====

-- Storage policies are permissive by default and combine with OR.
-- Add a restrictive SELECT policy so no older/broader policy can bypass the
-- current private-gallery authorization helper after durable relationship
-- revocation. Owners still pass through the helper for their own objects.
drop policy if exists "Private gallery durable relationship restriction" on storage.objects;
create policy "Private gallery durable relationship restriction"
on storage.objects
as restrictive
for select
to authenticated
using (
  bucket_id <> 'private-galleries'
  or public.can_read_private_gallery_object(name)
);

-- ===== supabase/migrations/20261213090000_require_sender_profile_consent_for_likes.sql =====

-- A like is a Connect action by the sender. Require the sender's active
-- age-verified, consenting and visible profile as well as recipient eligibility.
drop policy if exists "users send a like to an eligible profile" on public.likes;

create policy "users send a like to an eligible profile"
on public.likes
for insert
to authenticated
with check (
  sender_id = (select auth.uid())
  and public.can_publish_own_profile()
  and exists (
    select 1
    from public.profiles own_profile
    where own_profile.id = (select auth.uid())
      and own_profile.is_visible = true
  )
  and public.can_view_profile(recipient_id)
);

-- ===== supabase/migrations/20261213100000_require_visible_profiles_for_private_connect.sql =====

-- Exact DOMINUS-ID lookup is a private, user-initiated discovery path, not a
-- public directory. Visibility is not required when users share an exact ID;
-- age verification, active consent and mutual block checks still apply.
create or replace function public.lookup_profile_by_public_id(p_public_id text)
returns table (
  id uuid,
  handle text,
  display_name text,
  role text,
  city text,
  bio text,
  avatar_path text,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.handle, p.display_name, p.role, p.city, p.bio, p.avatar_path, p.created_at
  from public.profiles p
  where auth.uid() is not null
    and p_public_id ~ '^DOM-[0-9A-F]{32}$'
    and p.public_id = p_public_id
    and p.id <> auth.uid()
    and public.is_age_verified(auth.uid())
    and public.has_active_profile_consent(auth.uid())
    and public.is_age_verified(p.id)
    and public.has_active_profile_consent(p.id)
    and not exists (
      select 1 from public.blocks b
      where (b.blocker_id = auth.uid() and b.blocked_id = p.id)
         or (b.blocker_id = p.id and b.blocked_id = auth.uid())
    )
  limit 1;
$$;

create or replace function public.create_connect_invitation_by_public_id(
  target_public_id text,
  target_initiator_role text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  recipient_id uuid;
  recipient_role text;
  relationship_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if target_public_id is null or target_public_id !~ '^DOM-[0-9A-F]{32}$' then
    raise exception 'A valid, exact DOMINUS ID is required';
  end if;

  if target_initiator_role is null
     or target_initiator_role not in ('dominant','slave','undefined') then
    raise exception 'Invalid relationship role proposal';
  end if;

  if not public.is_age_verified(auth.uid())
     or not public.has_active_profile_consent(auth.uid()) then
    raise exception 'Your age-verified profile and active consent are required';
  end if;

  select p.id into recipient_id
  from public.profiles p
  where p.public_id = target_public_id
    and p.id <> auth.uid()
;

  if not found
     or not public.is_age_verified(recipient_id)
     or not public.has_active_profile_consent(recipient_id) then
    raise exception 'The shared DOMINUS ID is invalid or its owner is not eligible';
  end if;

  if exists (
    select 1 from public.blocks b
    where (b.blocker_id = auth.uid() and b.blocked_id = recipient_id)
       or (b.blocker_id = recipient_id and b.blocked_id = auth.uid())
  ) then
    raise exception 'This profile is not available for Connect';
  end if;

  if exists (
    select 1 from public.relationships r
    where r.status in ('pending','counter_proposed','active','paused')
      and ((r.initiator_id = auth.uid() and r.invitee_id = recipient_id)
        or (r.initiator_id = recipient_id and r.invitee_id = auth.uid()))
  ) then
    raise exception 'A pending or active relationship already exists';
  end if;

  recipient_role := case
    when target_initiator_role = 'dominant' then 'slave'
    when target_initiator_role = 'slave' then 'dominant'
    else 'undefined'
  end;

  insert into public.relationships(
    initiator_id, invitee_id, status, initiator_relation_role, invitee_relation_role
  ) values (
    auth.uid(), recipient_id, 'pending', target_initiator_role, recipient_role
  ) returning id into relationship_id;

  return relationship_id;
end;
$$;

revoke all on function public.lookup_profile_by_public_id(text) from public, anon;
grant execute on function public.lookup_profile_by_public_id(text) to authenticated;

revoke all on function public.create_connect_invitation_by_public_id(text,text) from public, anon;
grant execute on function public.create_connect_invitation_by_public_id(text,text) to authenticated;

comment on function public.lookup_profile_by_public_id(text) is
  'Resolves one exact shared DOMINUS ID regardless of public visibility, only when both participants are age-verified, actively consenting and not mutually blocked.';
comment on function public.create_connect_invitation_by_public_id(text,text) is
  'Creates a direct Connect invitation by exact shared DOMINUS ID regardless of public visibility, only when both participants are age-verified, actively consenting and not mutually blocked.';

-- ===== supabase/migrations/20261213110000_preserve_relationship_chat_when_profile_hidden.sql =====

-- Keep an established private relationship chat open when a participant
-- hides their profile from public CONNECT discovery. Visibility is a discovery
-- gate, not a relationship-lifecycle or private-chat revocation signal.
create or replace function public.close_chats_for_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_user_id uuid;
begin
  if tg_table_name = 'blocks' then
    target_user_id := new.blocker_id;
  elsif tg_table_name = 'profile_consents' then
    target_user_id := new.user_id;
  elsif tg_table_name = 'age_assurance' then
    target_user_id := new.user_id;
  elsif tg_table_name = 'likes' then
    target_user_id := old.sender_id;
  elsif tg_table_name = 'profiles' then
    target_user_id := new.id;
  end if;

  if target_user_id is not null then
    update public.chat_conversations c
       set status = 'closed', closed_at = now()
     where c.status in ('pending','active')
       and (c.requester_id = target_user_id or c.recipient_id = target_user_id)
       and (
         not public.is_age_verified(c.requester_id)
         or not public.is_age_verified(c.recipient_id)
         or not public.has_active_profile_consent(c.requester_id)
         or not public.has_active_profile_consent(c.recipient_id)
         or (
           c.relationship_id is null
           and (
             not exists (select 1 from public.profiles p where p.id = c.requester_id and p.is_visible = true)
             or not exists (select 1 from public.profiles p where p.id = c.recipient_id and p.is_visible = true)
           )
         )
         or (
           not exists (
             select 1 from public.likes a
             join public.likes b on b.sender_id = a.recipient_id and b.recipient_id = a.sender_id
             where a.sender_id = c.requester_id and a.recipient_id = c.recipient_id
           )
           and not exists (
             select 1 from public.relationships r
             where r.status in ('active','paused','ended')
               and c.requester_id in (r.initiator_id,r.invitee_id)
               and c.recipient_id in (r.initiator_id,r.invitee_id)
           )
         )
         or exists (
           select 1 from public.blocks b
           where (b.blocker_id = c.requester_id and b.blocked_id = c.recipient_id)
              or (b.blocker_id = c.recipient_id and b.blocked_id = c.requester_id)
         )
       );
  end if;
  return new;
end;
$$;

revoke all on function public.close_chats_for_user() from public, anon, authenticated;

comment on function public.close_chats_for_user() is
  'Closes chats when age assurance, profile consent, match eligibility, or blocking is revoked. Public profile visibility gates unbound discovery chats, but does not close an established relationship chat.';

-- ===== supabase/migrations/20261213120000_preserve_relationship_exit_after_block.sql =====

-- Preserve the independent right to end a relationship after a block.
-- Blocking revokes shared content access; it must not revoke either participant's
-- ability to leave the relationship.

create or replace function public.end_relationship(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  relationship_row public.relationships%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select * into relationship_row
  from public.relationships
  where id = target_relationship_id
  for update;

  if not found
     or auth.uid() not in (relationship_row.initiator_id, relationship_row.invitee_id) then
    raise exception 'Relationship not found';
  end if;

  if relationship_row.status = 'ended' then
    return 'ended';
  end if;

  if relationship_row.status not in ('active', 'paused') then
    raise exception 'Only an accepted relationship can be ended';
  end if;

  -- Deliberately do not require can_access_relationship_content(): a block
  -- revokes shared content, not the participant's right to exit.
  update public.relationships
  set status = 'ended',
      ended_at = coalesce(ended_at, now())
  where id = target_relationship_id;

  return 'ended';
end;
$$;

revoke all on function public.end_relationship(uuid) from public, anon;
grant execute on function public.end_relationship(uuid) to authenticated;

comment on function public.end_relationship(uuid) is
  'Allows either authenticated relationship participant to end an active or paused relationship, including after a block has revoked shared content access.';

-- ===== supabase/migrations/20261213130000_backfill_existing_relationship_block_revocations.sql =====

-- Backfill durable relationship revocations for blocks that existed before
-- the AFTER INSERT trigger in 20261211057000 was installed.
-- Without this backfill, a pre-existing block removed after deployment could
-- otherwise restore shared access to historical relationship content.
insert into public.relationship_access_revocations (
  relationship_id,
  revoked_by,
  revoked_at
)
select
  r.id,
  b.blocker_id,
  coalesce(b.created_at, now())
from public.blocks b
join public.relationships r
  on (r.initiator_id = b.blocker_id and r.invitee_id = b.blocked_id)
  or (r.initiator_id = b.blocked_id and r.invitee_id = b.blocker_id)
on conflict (relationship_id) do nothing;

-- ===== supabase/migrations/20261213140000_preserve_relationship_chat_when_profile_hidden_in_eligibility.sql =====

-- Public visibility gates discovery, not an already-established private relationship.
-- Keep established relationship chat eligibility when either profile is hidden,
-- while preserving visibility requirements for ordinary mutual-like chat.
create or replace function public.can_chat_with(target_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    auth.uid() is not null
    and target_user_id is not null
    and target_user_id <> auth.uid()
    and public.is_age_verified(auth.uid())
    and public.is_age_verified(target_user_id)
    and public.has_active_profile_consent(auth.uid())
    and public.has_active_profile_consent(target_user_id)
    and not exists (
      select 1 from public.blocks bl
      where (bl.blocker_id = auth.uid() and bl.blocked_id = target_user_id)
         or (bl.blocker_id = target_user_id and bl.blocked_id = auth.uid())
    )
    and (
      exists (
        select 1 from public.relationships r
        where r.status in ('active','paused','ended')
          and auth.uid() in (r.initiator_id,r.invitee_id)
          and target_user_id in (r.initiator_id,r.invitee_id)
          and r.initiator_id <> r.invitee_id
          and public.can_access_relationship_content(r.id)
      )
      or (
        exists (
          select 1 from public.profiles p
          where p.id = auth.uid() and p.is_visible = true
        )
        and exists (
          select 1 from public.profiles p
          where p.id = target_user_id and p.is_visible = true
        )
        and exists (
          select 1 from public.likes a
          join public.likes b
            on b.sender_id = a.recipient_id
           and b.recipient_id = a.sender_id
          where a.sender_id = auth.uid()
            and a.recipient_id = target_user_id
        )
      )
    );
$$;

revoke all on function public.can_chat_with(uuid) from public, anon;
grant execute on function public.can_chat_with(uuid) to authenticated;

comment on function public.can_chat_with(uuid) is
  'Allows chat eligibility for age-verified, consenting, unblocked participants. Public visibility is required for mutual-like discovery chats, but not for an existing relationship chat with unrevoked relationship access.';

-- ===== supabase/migrations/20261213150000_harden_counterproposal_role_validation.sql =====

-- Reject NULL/unknown role values during relationship counterproposals.
-- SQL three-valued logic makes "NULL NOT IN (...)" evaluate to NULL, not TRUE;
-- the explicit NULL guards prevent incomplete role pairs from being persisted.
create or replace function public.respond_to_relationship_invitation(
  target_relationship_id uuid,
  response text,
  chosen_initiator_role text default null,
  chosen_invitee_role text default null
)
returns public.relationships
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if response is null then
    raise exception 'Unsupported response';
  end if;

  select * into rel
  from public.relationships
  where id = target_relationship_id
  for update;

  if not found then
    raise exception 'Relationship not found';
  end if;

  if response = 'accept' then
    if rel.status <> 'pending' or rel.invitee_id <> auth.uid() then
      raise exception 'Only the invitee can accept a pending invitation';
    end if;
    update public.relationships
      set status = 'active', accepted_at = now()
      where id = rel.id
      returning * into rel;

  elsif response = 'counter' then
    if rel.status <> 'pending' or rel.invitee_id <> auth.uid() then
      raise exception 'Only the invitee can counter a pending invitation';
    end if;

    if chosen_initiator_role is null
       or chosen_invitee_role is null
       or chosen_initiator_role not in ('dominant','slave','undefined')
       or chosen_invitee_role not in ('dominant','slave','undefined') then
      raise exception 'Invalid role selection';
    end if;

    if not (
      (chosen_initiator_role = 'undefined' and chosen_invitee_role = 'undefined')
      or (chosen_initiator_role = 'dominant' and chosen_invitee_role = 'slave')
      or (chosen_initiator_role = 'slave' and chosen_invitee_role = 'dominant')
    ) then
      raise exception 'Role pairing is not complementary';
    end if;

    update public.relationships
      set status = 'counter_proposed',
          initiator_relation_role = chosen_initiator_role,
          invitee_relation_role = chosen_invitee_role,
          accepted_at = null
      where id = rel.id
      returning * into rel;

  elsif response = 'accept_counter' then
    if rel.status <> 'counter_proposed' or rel.initiator_id <> auth.uid() then
      raise exception 'Only the original proposer can accept a counterproposal';
    end if;
    update public.relationships
      set status = 'active', accepted_at = now()
      where id = rel.id
      returning * into rel;

  elsif response = 'decline' then
    if rel.status not in ('pending','counter_proposed')
       or auth.uid() not in (rel.initiator_id, rel.invitee_id) then
      raise exception 'Invitation cannot be declined by this user';
    end if;
    update public.relationships
      set status = 'declined', ended_at = now()
      where id = rel.id
      returning * into rel;
  else
    raise exception 'Unsupported response';
  end if;

  return rel;
end;
$$;

revoke all on function public.respond_to_relationship_invitation(uuid,text,text,text) from public, anon;
grant execute on function public.respond_to_relationship_invitation(uuid,text,text,text) to authenticated;

-- ===== supabase/migrations/20261213160000_revalidate_connect_eligibility_on_response.sql =====

-- Revalidate both participants at the moment a pending invitation or counterproposal
-- becomes an active relationship. A later consent withdrawal or block must win
-- over an earlier invitation. Decline remains available as an independent exit.
create or replace function public.respond_to_relationship_invitation(
  target_relationship_id uuid,
  response text,
  chosen_initiator_role text default null,
  chosen_invitee_role text default null
)
returns public.relationships
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if response is null then
    raise exception 'Unsupported response';
  end if;

  select * into rel
  from public.relationships
  where id = target_relationship_id
  for update;

  if not found then
    raise exception 'Relationship not found';
  end if;

  -- Accepting either the original invitation or its counterproposal creates an
  -- active relationship. A counterproposal is also a new interaction and must
  -- not proceed after either participant has withdrawn eligibility or blocked.
  if response in ('accept','counter','accept_counter') then
    if not public.is_age_verified(rel.initiator_id)
       or not public.is_age_verified(rel.invitee_id)
       or not public.has_active_profile_consent(rel.initiator_id)
       or not public.has_active_profile_consent(rel.invitee_id)
       or not public.can_access_relationship_content(rel.id)
       or exists (
         select 1 from public.blocks b
         where (b.blocker_id=rel.initiator_id and b.blocked_id=rel.invitee_id)
            or (b.blocker_id=rel.invitee_id and b.blocked_id=rel.initiator_id)
       ) then
      raise exception 'Both participants must remain age-verified, consenting and unblocked';
    end if;
  end if;

  if response = 'accept' then
    if rel.status <> 'pending' or rel.invitee_id <> auth.uid() then
      raise exception 'Only the invitee can accept a pending invitation';
    end if;
    update public.relationships
      set status='active', accepted_at=now()
      where id=rel.id
      returning * into rel;

  elsif response = 'counter' then
    if rel.status <> 'pending' or rel.invitee_id <> auth.uid() then
      raise exception 'Only the invitee can counter a pending invitation';
    end if;
    if chosen_initiator_role is null
       or chosen_invitee_role is null
       or chosen_initiator_role not in ('dominant','slave','undefined')
       or chosen_invitee_role not in ('dominant','slave','undefined') then
      raise exception 'Invalid role selection';
    end if;
    if not (
      (chosen_initiator_role='undefined' and chosen_invitee_role='undefined')
      or (chosen_initiator_role='dominant' and chosen_invitee_role='slave')
      or (chosen_initiator_role='slave' and chosen_invitee_role='dominant')
    ) then
      raise exception 'Role pairing is not complementary';
    end if;
    update public.relationships
      set status='counter_proposed',
          initiator_relation_role=chosen_initiator_role,
          invitee_relation_role=chosen_invitee_role,
          accepted_at=null
      where id=rel.id
      returning * into rel;

  elsif response = 'accept_counter' then
    if rel.status <> 'counter_proposed' or rel.initiator_id <> auth.uid() then
      raise exception 'Only the original proposer can accept a counterproposal';
    end if;
    update public.relationships
      set status='active', accepted_at=now()
      where id=rel.id
      returning * into rel;

  elsif response = 'decline' then
    if rel.status not in ('pending','counter_proposed')
       or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
      raise exception 'Invitation cannot be declined by this user';
    end if;
    update public.relationships
      set status='declined', ended_at=now()
      where id=rel.id
      returning * into rel;
  else
    raise exception 'Unsupported response';
  end if;

  return rel;
end;
$$;

revoke all on function public.respond_to_relationship_invitation(uuid,text,text,text) from public, anon;
grant execute on function public.respond_to_relationship_invitation(uuid,text,text,text) to authenticated;

-- ===== supabase/migrations/20261213170000_guard_relationship_points_after_block.sql =====

-- Guard points state and mutations with the same durable block revocation
-- used by other relationship content. SECURITY DEFINER bypasses table RLS,
-- so these RPCs must enforce the access gate themselves.

CREATE OR REPLACE FUNCTION public.add_relationship_points(target_relationship_id uuid, target_delta integer, target_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships%rowtype;
  settings jsonb;
  ps jsonb;
  top_id uuid;
  bottom_id uuid;
  period text;
  before_balance integer;
  after_balance integer;
  entry_id uuid;
  threshold_id uuid;
  negative_threshold integer;
  positive_threshold integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_delta is null or target_delta=0 or target_delta not between -100 and 100
     or target_reason is null or char_length(btrim(target_reason)) not between 3 and 500 then
    raise exception 'A non-zero point change and a reason of 3-500 characters are required';
  end if;
  select * into rel from public.relationships r where r.id=target_relationship_id for update;
  if not found or rel.status<>'active' or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then raise exception 'An active, age-verified relationship is required'; end if;
  if not public.can_access_relationship_content(target_relationship_id) then raise exception 'Relationship access is unavailable'; end if;
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  elsif coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined' then
    top_id:=auth.uid();
    bottom_id:=case when auth.uid()=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  else raise exception 'A defined Top/Sub relationship or two Ubestemt participants is required'; end if;
  if auth.uid()<>top_id then raise exception 'Only Top may award or deduct points'; end if;
  if not (
    (coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined')
    or (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) in ('sub','slave')
  ) then
    raise exception 'The point recipient must be Sub/Slave unless both participants are Ubestemt';
  end if;
  settings:=public.current_relationship_control_settings(target_relationship_id);
  ps:=settings->'points';
  if coalesce((ps->>'enabled')::boolean,false) is not true then raise exception 'The accepted ruleset has not enabled the point system'; end if;
  period:=public.relationship_points_period_key(target_relationship_id);
  select coalesce(sum(e.delta),0)::integer into before_balance
    from public.relationship_point_entries e where e.relationship_id=target_relationship_id and e.period_key=period;
  insert into public.relationship_point_entries(relationship_id,actor_id,subject_id,delta,reason,period_key)
  values(target_relationship_id,auth.uid(),bottom_id,target_delta,btrim(target_reason),period)
  returning id into entry_id;
  after_balance:=before_balance+target_delta;
  negative_threshold:=(ps->>'punishment_threshold')::integer;
  positive_threshold:=(ps->>'reward_threshold')::integer;

  if before_balance>negative_threshold and after_balance<=negative_threshold then
    insert into public.relationship_point_threshold_events(relationship_id,period_key,threshold_kind,threshold_value,resulting_balance)
    values(target_relationship_id,period,'punishment',negative_threshold,after_balance)
    on conflict(relationship_id,period_key,threshold_kind) do nothing
    returning id into threshold_id;
    if threshold_id is not null then
      perform public.enqueue_notification(top_id,bottom_id,target_relationship_id,null,'points_threshold',
        'Pointgrænse nået','Straffetærsklen er nået. Vælg eventuelt en konsekvens fra det accepterede katalog.','dynamic',
        'relationship_point_threshold_events',threshold_id,'points-threshold:'||threshold_id::text||':top');
      perform public.enqueue_notification(bottom_id,auth.uid(),target_relationship_id,null,'points_threshold',
        'Status på jeres pointsystem','En aftalt pointgrænse er nået. Top tager stilling til næste skridt.','dynamic',
        'relationship_point_threshold_events',threshold_id,'points-threshold:'||threshold_id::text||':bottom');
    end if;
  end if;
  if before_balance<positive_threshold and after_balance>=positive_threshold then
    threshold_id:=null;
    insert into public.relationship_point_threshold_events(relationship_id,period_key,threshold_kind,threshold_value,resulting_balance)
    values(target_relationship_id,period,'reward',positive_threshold,after_balance)
    on conflict(relationship_id,period_key,threshold_kind) do nothing
    returning id into threshold_id;
    if threshold_id is not null then
      perform public.enqueue_notification(top_id,auth.uid(),target_relationship_id,null,'points_threshold',
        'Belønningstærskel nået','Belønningstærsklen er nået. Vælg eventuelt en belønning fra det accepterede katalog.','dynamic',
        'relationship_point_threshold_events',threshold_id,'points-threshold:'||threshold_id::text||':top');
      perform public.enqueue_notification(bottom_id,auth.uid(),target_relationship_id,null,'points_threshold',
        'Status på jeres pointsystem','En aftalt pointgrænse er nået. Top tager stilling til næste skridt.','dynamic',
        'relationship_point_threshold_events',threshold_id,'points-threshold:'||threshold_id::text||':bottom');
    end if;
  end if;
  return jsonb_build_object('entry_id',entry_id,'balance',after_balance,'period_key',period);
end;
$function$;

CREATE OR REPLACE FUNCTION public.apply_relationship_point_action(target_relationship_id uuid, target_action_type text, target_action_code text, target_reason text, target_duration_minutes integer, target_action_config jsonb DEFAULT '{}'::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships%rowtype;
  settings jsonb;
  ps jsonb;
  top_id uuid;
  bottom_id uuid;
  action_id uuid;
  action_end timestamptz;
  config_limit integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_action_type is null or target_action_type not in ('punishment','reward') or target_action_code is null
     or target_reason is null or char_length(btrim(target_reason)) not between 3 and 500
     or target_duration_minutes is null or target_duration_minutes not between 1 and 10080
     or target_action_config is null or jsonb_typeof(target_action_config)<>'object' then
    raise exception 'Invalid point action, reason or expiry';
  end if;
  if not (
    (target_action_type='punishment' and target_action_code in ('skammekrog','lower_message_limit','hide_online','lock_gallery'))
    or (target_action_type='reward' and target_action_code='extra_messages')
  ) then
    raise exception 'This point action is not implemented yet';
  end if;
  if target_action_code='skammekrog' and (target_action_type<>'punishment' or target_duration_minutes>1440) then
    raise exception 'Skammekrog must be a punishment and cannot exceed 24 hours';
  end if;
  if target_action_code='lower_message_limit' then
    config_limit:=nullif(target_action_config->>'limit','')::integer;
    if target_action_type<>'punishment' or config_limit is null or config_limit not between 1 and 3 then raise exception 'A lower message limit must be between one and three'; end if;
  elsif target_action_code='extra_messages' then
    config_limit:=nullif(target_action_config->>'count','')::integer;
    if target_action_type<>'reward' or config_limit is null or config_limit not between 1 and 3 then raise exception 'Extra messages must be between one and three'; end if;
  end if;
  select * into rel from public.relationships r where r.id=target_relationship_id for update;
  if not found or rel.status<>'active' or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then raise exception 'An active, age-verified relationship is required'; end if;
  if not public.can_access_relationship_content(target_relationship_id) then raise exception 'Relationship access is unavailable'; end if;
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  elsif coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined' then
    top_id:=auth.uid();
    bottom_id:=case when auth.uid()=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  else raise exception 'A defined Top/Sub relationship or two Ubestemt participants is required'; end if;
  if auth.uid()<>top_id then raise exception 'Only Top may apply point actions'; end if;
  if not (
    (coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined')
    or (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) in ('sub','slave')
  ) then
    raise exception 'The action recipient must be Sub/Slave unless both participants are Ubestemt';
  end if;
  settings:=public.current_relationship_control_settings(target_relationship_id);
  ps:=settings->'points';
  if coalesce((ps->>'enabled')::boolean,false) is not true then raise exception 'The accepted ruleset has not enabled the point system'; end if;
  if target_action_type='punishment' and not (ps->'punishments' ? target_action_code) then raise exception 'This punishment is not in the accepted catalogue'; end if;
  if target_action_type='reward' and not (ps->'rewards' ? target_action_code) then raise exception 'This reward is not in the accepted catalogue'; end if;
  action_end:=clock_timestamp()+make_interval(mins=>target_duration_minutes);
  insert into public.relationship_point_actions(relationship_id,created_by,subject_id,action_type,action_code,reason,action_config,expires_at)
  values(target_relationship_id,auth.uid(),bottom_id,target_action_type,target_action_code,btrim(target_reason),target_action_config,action_end)
  returning id into action_id;
  if target_action_code='skammekrog' then
    update public.relationships set submissive_silenced_until=greatest(coalesce(submissive_silenced_until,action_end),action_end)
    where id=target_relationship_id;
  end if;
  return action_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_relationship_points_state(target_relationship_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships%rowtype;
  settings jsonb;
  points_settings jsonb;
  period text;
  balance integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships r
   where r.id=target_relationship_id and auth.uid() in (r.initiator_id,r.invitee_id);
  if not found or not public.can_access_relationship_content(target_relationship_id) then raise exception 'Relationship access is unavailable'; end if;
  settings:=public.current_relationship_control_settings(target_relationship_id);
  points_settings:=settings->'points';
  period:=public.relationship_points_period_key(target_relationship_id);
  select coalesce(sum(e.delta),0)::integer into balance
    from public.relationship_point_entries e
    where e.relationship_id=target_relationship_id and e.period_key=period;
  return jsonb_build_object(
    'enabled',coalesce((points_settings->>'enabled')::boolean,false),
    'period_key',period,'balance',balance,
    'punishment_threshold',(points_settings->>'punishment_threshold')::integer,
    'reward_threshold',(points_settings->>'reward_threshold')::integer,
    'reset_period',points_settings->>'reset_period',
    'timezone',points_settings->>'timezone',
    'status_line',jsonb_build_object(
      'punishment_remaining',greatest(0,balance-(points_settings->>'punishment_threshold')::integer),
      'reward_remaining',greatest(0,(points_settings->>'reward_threshold')::integer-balance)
    )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.revoke_relationship_point_action(target_action_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  action_row public.relationship_point_actions%rowtype;
  rel public.relationships%rowtype;
  remaining_silence_until timestamptz;
  both_undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into action_row from public.relationship_point_actions a
    where a.id=target_action_id for update;
  if not found or action_row.action_type<>'punishment' or action_row.revoked_at is not null then
    raise exception 'An active punishment was not found';
  end if;
  select * into rel from public.relationships r
    where r.id=action_row.relationship_id for update;
  both_undecided:=coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined';
  if not found or rel.status<>'active' then
    raise exception 'Only Top, or the creator in an Ubestemt relationship, may revoke a punishment';
  end if;
  if not public.can_access_relationship_content(action_row.relationship_id) then
    raise exception 'Relationship access is unavailable';
  end if;
  if not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (both_undecided and action_row.created_by=auth.uid())
     ) then
    raise exception 'Only Top, or the creator in an Ubestemt relationship, may revoke a punishment';
  end if;
  update public.relationship_point_actions set revoked_at=clock_timestamp()
    where id=target_action_id;
  if action_row.action_code='skammekrog' then
    select max(a.expires_at) into remaining_silence_until
    from public.relationship_point_actions a
    where a.relationship_id=action_row.relationship_id
      and a.subject_id=action_row.subject_id
      and a.action_code='skammekrog'
      and a.action_type='punishment'
      and a.revoked_at is null
      and a.paused_at is null
      and a.expires_at>clock_timestamp();
    update public.relationships
      set submissive_silenced_until=remaining_silence_until
      where id=action_row.relationship_id;
  end if;
  return true;
end;
$function$;

revoke all on function public.get_relationship_points_state(uuid) from public, anon;
grant execute on function public.get_relationship_points_state(uuid) to authenticated;
revoke all on function public.add_relationship_points(uuid,integer,text) from public, anon;
grant execute on function public.add_relationship_points(uuid,integer,text) to authenticated;
revoke all on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) from public, anon;
grant execute on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) to authenticated;
revoke all on function public.revoke_relationship_point_action(uuid) from public, anon;
grant execute on function public.revoke_relationship_point_action(uuid) to authenticated;

-- Direct SELECT policies must enforce the same durable revocation as the RPCs.
-- Otherwise participant-only RLS would still expose point history after a block.
drop policy if exists relationship_point_entries_read on public.relationship_point_entries;
create policy relationship_point_entries_read on public.relationship_point_entries
  for select to authenticated
  using (public.can_access_relationship_content(relationship_id));

drop policy if exists relationship_point_threshold_events_read on public.relationship_point_threshold_events;
create policy relationship_point_threshold_events_read on public.relationship_point_threshold_events
  for select to authenticated
  using (public.can_access_relationship_content(relationship_id));

drop policy if exists relationship_point_actions_read on public.relationship_point_actions;
create policy relationship_point_actions_read on public.relationship_point_actions
  for select to authenticated
  using (public.can_access_relationship_content(relationship_id));

drop policy if exists relationship_control_pause_read on public.relationship_control_pause_periods;
create policy relationship_control_pause_read on public.relationship_control_pause_periods
  for select to authenticated
  using (public.can_access_relationship_content(relationship_id));

-- ===== supabase/migrations/20261213180000_guard_permission_workflows_after_block.sql =====

-- Apply durable block revocation to permission and ask workflows.
-- These SECURITY DEFINER RPCs bypass RLS and must enforce relationship access.
-- Ask-request state is mutated only through RPCs, never by direct client UPDATE.

CREATE OR REPLACE FUNCTION public.guard_relationship_ask_request()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  rel public.relationships%rowtype;
  top_id uuid;
begin
  if tg_op='INSERT' then
    if new.requester_id is distinct from auth.uid() or new.status<>'pending'
       or new.responded_by is not null or new.responded_at is not null
       or new.grant_type is not null or new.grant_expires_at is not null then
      raise exception 'Ask requests must be created by the requesting participant';
    end if;
    return new;
  end if;
  if new.id is distinct from old.id or new.relationship_id is distinct from old.relationship_id
     or new.conversation_id is distinct from old.conversation_id
     or new.requester_id is distinct from old.requester_id
     or new.created_at is distinct from old.created_at or new.expires_at is distinct from old.expires_at then
    raise exception 'Ask request identity is immutable';
  end if;
  if old.status='pending' and new.status in ('allowed','declined') then
    select * into rel from public.relationships where id=old.relationship_id;
    if not found or rel.status<>'active'
       or not public.can_access_relationship_content(rel.id) then
      raise exception 'An active relationship is required';
    end if;
    top_id:=case when rel.initiator_relation_role='dominant' then rel.initiator_id else rel.invitee_id end;
    if auth.uid() is distinct from top_id or new.responded_by is distinct from top_id or new.responded_at is null then
      raise exception 'Only Top may respond to an ask request';
    end if;
    if new.status='allowed' then
      if new.grant_type is null or new.grant_type not in ('single_message','time_window')
         or new.grant_expires_at is null
         or new.grant_expires_at<=clock_timestamp()
         or new.grant_expires_at>clock_timestamp()+interval '24 hours'
         or (new.grant_type='single_message' and new.messages_remaining is distinct from 1)
         or (new.grant_type='time_window' and new.messages_remaining is not null) then
        raise exception 'Ask permission must be one message or a maximum 24-hour time window';
      end if;
    elsif new.grant_type is not null or new.grant_expires_at is not null or new.messages_remaining is not null then
      raise exception 'A declined request cannot contain a message grant';
    end if;
  elsif old.status='pending' and new.status='expired' then
    if old.expires_at>clock_timestamp() then raise exception 'Ask request has not expired'; end if;
    if new.grant_type is not null or new.grant_expires_at is not null or new.messages_remaining is not null
       or new.responded_by is not null or new.responded_at is not null then
      raise exception 'Expired requests cannot contain a grant';
    end if;
  elsif old.status='pending' and new.status='cancelled' then
    if auth.uid() is distinct from old.requester_id then raise exception 'Only the requester may cancel their request'; end if;
    if new.responded_by is not null or new.responded_at is not null
       or new.grant_type is not null or new.grant_expires_at is not null or new.messages_remaining is not null then
      raise exception 'Cancelled requests cannot contain a response or grant';
    end if;
  elsif old.status='allowed' and new.status='consumed' then
    if auth.uid() is distinct from old.requester_id or old.grant_type<>'single_message'
       or new.messages_remaining<>0 or new.grant_type is distinct from old.grant_type
       or new.grant_expires_at is distinct from old.grant_expires_at
       or new.responded_by is distinct from old.responded_by
       or new.responded_at is distinct from old.responded_at
       or new.response_note is distinct from old.response_note then
      raise exception 'Only the requester may consume a single-message permission';
    end if;
  elsif old.status='allowed' and new.status='expired' then
    if old.grant_expires_at>clock_timestamp() then raise exception 'Ask permission has not expired'; end if;
    if new.grant_type is not null or new.grant_expires_at is not null or new.messages_remaining is not null
       or new.responded_by is distinct from old.responded_by or new.responded_at is distinct from old.responded_at
       or new.response_note is distinct from old.response_note then
      raise exception 'Expired permissions cannot retain a grant';
    end if;
  else
    raise exception 'Invalid ask request state transition';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_permission_to_ask(target_conversation_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  conv public.chat_conversations%rowtype;
  rel public.relationships%rowtype;
  settings jsonb;
  ask_mode jsonb;
  top_id uuid;
  my_role text;
  latest_request timestamptz;
  recent_count integer;
  request_id uuid;
  display_name text;
  dominant_id uuid;
  last_dominant_message timestamptz;
  sent_since_reply integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into conv from public.chat_conversations c where c.id=target_conversation_id for update;
  if not found or conv.status<>'active' or auth.uid() not in (conv.requester_id,conv.recipient_id) then
    raise exception 'An active relationship chat is required';
  end if;
  select * into rel from public.relationships r where r.id=conv.relationship_id for update;
  if not found or rel.status<>'active' or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id)
     or not public.can_access_relationship_content(rel.id) then raise exception 'The relationship must be active and age-verified'; end if;
  my_role:=case when auth.uid()=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end;
  if my_role not in ('sub','slave') then raise exception 'Only the Sub/Slave participant can request permission to ask'; end if;
  if rel.submissive_silenced_until is not null and rel.submissive_silenced_until>clock_timestamp() then
    raise exception 'A chat restriction is active';
  end if;
  settings:=public.current_relationship_control_settings(rel.id);
  ask_mode:=settings->'ask_permission';
  if coalesce((ask_mode->>'enabled')::boolean,false) is not true then
    raise exception 'Permission-to-ask mode is not enabled by the accepted ruleset';
  end if;
  dominant_id:=case when rel.initiator_relation_role='dominant' then rel.initiator_id else rel.invitee_id end;
  select max(m.created_at) into last_dominant_message from public.chat_messages m
    where m.conversation_id=conv.id and m.sender_id=dominant_id;
  select count(*)::integer into sent_since_reply from public.chat_messages m
    where m.conversation_id=conv.id and m.sender_id=auth.uid()
      and (last_dominant_message is null or m.created_at>last_dominant_message);
  if rel.submissive_message_limit is not null and sent_since_reply>=rel.submissive_message_limit then
    raise exception 'The consecutive message limit is active';
  end if;
  update public.relationship_ask_requests set status='expired'
    where relationship_id=rel.id and status='pending' and expires_at<=clock_timestamp();
  update public.relationship_ask_requests
    set status='expired',grant_type=null,grant_expires_at=null,messages_remaining=null
    where relationship_id=rel.id and requester_id=auth.uid()
      and status='allowed' and grant_expires_at<=clock_timestamp();
  if exists(select 1 from public.relationship_ask_requests q where q.relationship_id=rel.id and q.status='pending') then
    raise exception 'An ask request is already pending';
  end if;
  if exists(select 1 from public.relationship_ask_requests q where q.relationship_id=rel.id
      and q.requester_id=auth.uid() and q.status='allowed' and q.grant_expires_at>clock_timestamp()) then
    raise exception 'An ask permission is already active';
  end if;
  select max(created_at),count(*) filter(where created_at>clock_timestamp()-interval '24 hours')::integer
    into latest_request,recent_count
    from public.relationship_ask_requests
    where relationship_id=rel.id and requester_id=auth.uid();
  if recent_count>=3 then raise exception 'The daily ask-request limit has been reached'; end if;
  if latest_request is not null and latest_request>clock_timestamp()-make_interval(mins=>(ask_mode->>'cooldown_minutes')::integer) then
    raise exception 'Please wait before sending another ask request';
  end if;
  insert into public.relationship_ask_requests(relationship_id,conversation_id,requester_id,expires_at)
  values(rel.id,conv.id,auth.uid(),clock_timestamp()+make_interval(hours=>(ask_mode->>'request_expiry_hours')::integer))
  returning id into request_id;
  select p.display_name into display_name from public.profiles p where p.id=auth.uid();
  top_id:=dominant_id;
  perform public.enqueue_notification(top_id,auth.uid(),rel.id,conv.id,'ask_permission_request',
    'Anmodning om at spørge',
    coalesce(nullif(display_name,''),'Din relation')||' ønsker tilladelse til at spørge om noget.',
    'connect','relationship_ask_requests',request_id,'ask-permission-request:'||request_id::text);
  return request_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_relationship_permission(target_relationship_id uuid, request_category text, request_title text, request_details text, requested_for timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships;
  my_role text;
  other_role text;
  request_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'An active relationship is required';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  if coalesce(my_role,'undefined') not in ('sub','slave') or coalesce(other_role,'undefined')<>'dominant' then
    raise exception 'Only the Sub/Slave can submit a permission request';
  end if;
  if request_category not in ('activity','schedule','purchase','communication','other') then
    raise exception 'Invalid permission request category';
  end if;
  if length(btrim(coalesce(request_title,''))) not between 3 and 100
     or length(btrim(coalesce(request_details,''))) not between 3 and 1200 then
    raise exception 'A title and details are required';
  end if;
  insert into public.relationship_permission_requests(
    relationship_id,requested_by,request_category,title,details,requested_for
  ) values (
    rel.id,auth.uid(),request_category,btrim(request_title),btrim(request_details),requested_for
  ) returning id into request_id;
  return request_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.respond_permission_to_ask(target_request_id uuid, target_decision text, target_grant_type text DEFAULT NULL::text, target_grant_minutes integer DEFAULT NULL::integer, target_response_note text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  q public.relationship_ask_requests%rowtype;
  rel public.relationships%rowtype;
  ask_mode jsonb;
  top_id uuid;
  bottom_name text;
  next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision is null or target_decision not in ('allow','decline')
     or (target_response_note is not null and char_length(btrim(target_response_note))>240) then
    raise exception 'Invalid ask response';
  end if;
  select * into q from public.relationship_ask_requests where id=target_request_id for update;
  if not found or q.status<>'pending' then raise exception 'Pending ask request not found'; end if;
  select * into rel from public.relationships where id=q.relationship_id for update;
  if not found or rel.status<>'active' or not public.can_access_relationship_content(rel.id) then raise exception 'An active relationship is required'; end if;
  top_id:=case when rel.initiator_relation_role='dominant' then rel.initiator_id else rel.invitee_id end;
  if auth.uid()<>top_id then raise exception 'Only Top may respond to an ask request'; end if;
  if q.expires_at<=clock_timestamp() then
    update public.relationship_ask_requests set status='expired' where id=q.id;
    return 'expired';
  end if;
  ask_mode:=public.current_relationship_control_settings(rel.id)->'ask_permission';
  if coalesce((ask_mode->>'enabled')::boolean,false) is not true then
    raise exception 'Permission-to-ask mode is no longer enabled';
  end if;
  if target_decision='allow' then
    if target_grant_type is null or target_grant_type not in ('single_message','time_window')
       or target_grant_minutes is null or target_grant_minutes not between 1 and 1440 then
      raise exception 'Choose one message or a time window of 1-1440 minutes';
    end if;
    next_status:='allowed';
    update public.relationship_ask_requests
      set status=next_status,responded_by=auth.uid(),responded_at=clock_timestamp(),
          response_note=nullif(btrim(target_response_note),''),
          grant_type=target_grant_type,
          grant_expires_at=clock_timestamp()+make_interval(mins=>case when target_grant_type='single_message' then 1440 else target_grant_minutes end),
          messages_remaining=case when target_grant_type='single_message' then 1 else null end
      where id=q.id;
  else
    next_status:='declined';
    update public.relationship_ask_requests
      set status=next_status,responded_by=auth.uid(),responded_at=clock_timestamp(),
          response_note=nullif(btrim(target_response_note),'')
      where id=q.id;
  end if;
  select p.display_name into bottom_name from public.profiles p where p.id=q.requester_id;
  perform public.enqueue_notification(q.requester_id,auth.uid(),rel.id,q.conversation_id,'ask_permission_response',
    case when next_status='allowed' then 'Tilladelse til at spørge' else 'Anmodning afslået' end,
    case when next_status='allowed'
      then case when target_grant_type='single_message' then 'Top har givet tilladelse til én besked.'
                else 'Top har åbnet et tidsvindue, hvor du kan sende beskeder.' end
      else coalesce(nullif(btrim(target_response_note),''),'Top har valgt: Ikke nu.') end,
    'connect','relationship_ask_requests',q.id,'ask-permission-response:'||q.id::text);
  return next_status;
end;
$function$;

CREATE OR REPLACE FUNCTION public.respond_relationship_permission(target_request_id uuid, decision text, response_note text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  req public.relationship_permission_requests;
  rel public.relationships;
  my_role text;
  other_role text;
  next_status text;
  both_undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('approve','decline','clarification') then
    raise exception 'Unsupported permission decision';
  end if;
  if length(coalesce($3,''))>500
     or (decision='clarification' and length(btrim(coalesce($3,'')))<3) then
    raise exception 'A short clarification note is required';
  end if;

  select * into req from public.relationship_permission_requests
    where id=target_request_id;
  if not found then raise exception 'Permission request is no longer pending'; end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or req.requested_by not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(rel.id) then
    raise exception 'An active relationship is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'pending' or req.relationship_id<>rel.id then
    raise exception 'Permission request is no longer pending';
  end if;

  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  both_undecided:=coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined';
  if not (
      (coalesce(my_role,'undefined')='dominant' and coalesce(other_role,'undefined') in ('sub','slave'))
      or both_undecided
    ) or auth.uid()=req.requested_by then
    raise exception 'Only the assigned Top or an undecided participant can decide this request';
  end if;
  next_status:=case decision
    when 'approve' then 'approved'
    when 'decline' then 'declined'
    else 'clarification_requested' end;
  update public.relationship_permission_requests
    set status=next_status,response_note=nullif(btrim(coalesce($3,'')), ''),
        responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  return next_status;
end;
$function$;

CREATE OR REPLACE FUNCTION public.revise_relationship_permission_request(target_request_id uuid, follow_up text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  req public.relationship_permission_requests;
  rel public.relationships;
  my_role text;
  other_role text;
  both_undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if length(btrim(coalesce($2,''))) not between 3 and 1200 then
    raise exception 'A follow-up explanation is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id;
  if not found then raise exception 'This request is not awaiting your clarification'; end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(rel.id) then
    raise exception 'An active relationship is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'clarification_requested'
     or req.requested_by<>auth.uid() or req.relationship_id<>rel.id then
    raise exception 'This request is not awaiting your clarification';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  both_undecided:=coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined';
  if not (
    (coalesce(my_role,'undefined') in ('sub','slave') and coalesce(other_role,'undefined')='dominant')
    or both_undecided
  ) then
    raise exception 'Only the assigned Sub/Slave or a participant in an undecided relationship can clarify this request';
  end if;
  update public.relationship_permission_requests
    set requester_follow_up=btrim($2),followed_up_at=now(),status='pending'
    where id=req.id;
  return 'pending';
end;
$function$;

drop policy if exists relationship_permission_requests_participant_read
  on public.relationship_permission_requests;
create policy relationship_permission_requests_participant_read
  on public.relationship_permission_requests
  for select to authenticated
  using (public.can_access_relationship_content(relationship_id));

drop policy if exists relationship_ask_requests_read
  on public.relationship_ask_requests;
create policy relationship_ask_requests_read
  on public.relationship_ask_requests
  for select to authenticated
  using (public.can_access_relationship_content(relationship_id));

drop policy if exists relationship_ask_requests_update
  on public.relationship_ask_requests;

revoke update on public.relationship_ask_requests from public, anon, authenticated;
grant select on public.relationship_ask_requests to authenticated;

revoke all on function public.request_relationship_permission(uuid,text,text,text,timestamptz) from public, anon;
grant execute on function public.request_relationship_permission(uuid,text,text,text,timestamptz) to authenticated;
revoke all on function public.respond_relationship_permission(uuid,text,text) from public, anon;
grant execute on function public.respond_relationship_permission(uuid,text,text) to authenticated;
revoke all on function public.revise_relationship_permission_request(uuid,text) from public, anon;
grant execute on function public.revise_relationship_permission_request(uuid,text) to authenticated;
revoke all on function public.request_permission_to_ask(uuid) from public, anon;
grant execute on function public.request_permission_to_ask(uuid) to authenticated;
revoke all on function public.respond_permission_to_ask(uuid,text,text,integer,text) from public, anon;
grant execute on function public.respond_permission_to_ask(uuid,text,text,integer,text) to authenticated;

-- ===== supabase/migrations/20261213190000_guard_remaining_relationship_controls_after_block.sql =====

-- Apply durable block revocation to remaining relationship control RPCs.
-- SECURITY DEFINER bypasses table RLS; each public RPC must enforce this gate.
create or replace function public.set_relationship_gallery_access(
  p_relationship_id uuid,
  p_enabled boolean
)
returns boolean
language plpgsql
security definer
set search_path to ''
as $function$
declare
  rel public.relationships;
  other_user uuid;
  my_role text;
begin
  if (select auth.uid()) is null then
    raise exception 'Authentication required';
  end if;

  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and r.status='active'
    and (select auth.uid()) in (r.initiator_id,r.invitee_id)
  for update;

  if not found then raise exception 'Active relationship required'; end if;
  if not public.can_access_relationship_content(p_relationship_id) then
    raise exception 'Relationship access is unavailable';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Verified adult participants required';
  end if;
  if exists (
    select 1 from public.blocks b
    where (b.blocker_id=rel.initiator_id and b.blocked_id=rel.invitee_id)
       or (b.blocker_id=rel.invitee_id and b.blocked_id=rel.initiator_id)
  ) then raise exception 'Blocked relationship'; end if;

  other_user := case when (select auth.uid())=rel.initiator_id
    then rel.invitee_id else rel.initiator_id end;
  my_role := case when (select auth.uid())=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;

  if my_role not in ('dominant','undefined') then
    raise exception 'Only the governing or undecided participant can manage their own gallery access';
  end if;

  insert into public.relationship_gallery_permissions(
    relationship_id,owner_id,viewer_id,enabled,updated_at
  ) values (
    p_relationship_id,(select auth.uid()),other_user,p_enabled,now()
  )
  on conflict (relationship_id,owner_id,viewer_id) do update
    set enabled=excluded.enabled,updated_at=now();

  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.current_relationship_control_settings(target_relationship_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or not public.is_relationship_participant(target_relationship_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'Relationship participant access required';
  end if;
  return coalesce((
    select rs.control_settings
    from public.relationship_rulesets rs
    where rs.relationship_id=target_relationship_id
      and rs.mode='remote' and rs.status='accepted'
    order by rs.version desc,rs.accepted_at desc
    limit 1
  ),'{
    "points":{"enabled":false,"reset_period":"never","timezone":"Europe/Copenhagen","punishment_threshold":-10,"reward_threshold":100,"punishments":["skammekrog","write_list","extra_roulette","lower_message_limit","hide_online","lock_gallery","apology_letter","recovery_task"],"rewards":["extra_messages","gallery_access_offer","special_task"]},
    "ask_permission":{"enabled":false,"request_expiry_hours":24,"cooldown_minutes":60}
  }'::jsonb);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_roulette_task_states(target_conversation_id uuid, target_session_ids uuid[])
 RETURNS TABLE(id uuid, status text, task_sent_at timestamp with time zone, relationship_id uuid)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  conversation_row public.chat_conversations%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_session_ids is null or cardinality(target_session_ids)>50 then
    raise exception 'Invalid task list';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.id=target_conversation_id
    and c.status='active'
    and auth.uid() in (c.requester_id,c.recipient_id)
  for share;

  if not found or not public.can_access_relationship_content(conversation_row.relationship_id) then raise exception 'An active participant chat is required'; end if;

  if not exists(
    select 1 from public.relationships r
    where r.id=conversation_row.relationship_id
      and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and public.can_chat_with(
        case when auth.uid()=conversation_row.requester_id
          then conversation_row.recipient_id else conversation_row.requester_id end
      )
  ) then
    raise exception 'An active, eligible relationship is required';
  end if;

  return query
  select s.id,s.status,s.task_sent_at,s.relationship_id
  from public.roulette_sessions s
  where s.relationship_id=conversation_row.relationship_id
    and s.id=any(target_session_ids)
    and s.task_sent_at is not null
    and exists(
      select 1 from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.roulette_session_id=s.id
    );
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_relationship_role_change(target_relationship_id uuid, chosen_my_role text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id) then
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
$function$;

CREATE OR REPLACE FUNCTION public.respond_relationship_role_change(target_request_id uuid, response text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  target_relationship_id uuid;
  req public.relationship_role_change_requests;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if response is null or response not in ('approve','decline','cancel') then
    raise exception 'Unsupported response';
  end if;

  -- Read the parent identifier without taking the request lock. All writers
  -- then lock the relationship first, followed by the request row.
  select relationship_id into target_relationship_id
  from public.relationship_role_change_requests
  where id=target_request_id;
  if not found then raise exception 'Role change request is no longer pending'; end if;

  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or (response<>'cancel' and not public.can_access_relationship_content(target_relationship_id)) then
    raise exception 'An active relationship is required';
  end if;

  select * into req from public.relationship_role_change_requests
    where id=target_request_id
      and relationship_id=rel.id
    for update;
  if not found or req.status <> 'pending' then
    raise exception 'Role change request is no longer pending';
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

  -- Open permission requests belong to the previous role pairing.
  update public.relationship_permission_requests
    set status='superseded',
        responded_at=now(),
        response_note='Lukket automatisk, fordi rollefordelingen blev ændret.'
    where relationship_id=rel.id
      and status in ('pending','clarification_requested');

  update public.relationship_role_change_requests
    set applied_at=now()
    where id=req.id;
  return 'approved';
end;
$function$;

CREATE OR REPLACE FUNCTION public.respond_relationship_ruleset(target_ruleset_id uuid, target_response text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  ruleset_row public.relationship_rulesets%rowtype;
  relationship_row public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_response is null
     or target_response not in ('accepted','declined','changes_requested') then
    raise exception 'Invalid ruleset response';
  end if;

  select * into ruleset_row
  from public.relationship_rulesets rs
  where rs.id=target_ruleset_id
    and rs.assigned_to=auth.uid()
    and rs.status='proposed'
  for update;

  if not found then raise exception 'Proposed ruleset not found'; end if;

  select * into relationship_row
  from public.relationships r
  where r.id=ruleset_row.relationship_id
  for update;

  if not found
     or relationship_row.status<>'active'
     or auth.uid() not in (relationship_row.initiator_id,relationship_row.invitee_id)
     or not public.can_access_relationship_content(relationship_row.id)
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'An active relationship with current age assurance for both participants is required';
  end if;

  update public.relationship_rulesets
  set status=target_response
  where id=target_ruleset_id;

  return target_response;
end;
$function$;

-- Relationship proposals and role-change history are shared relationship content.
-- Hide them after a durable block revocation, even if the block is later removed.
drop policy if exists "participants read visible relationship rulesets" on public.relationship_rulesets;
create policy "participants read visible relationship rulesets"
on public.relationship_rulesets for select to authenticated
using (
  public.can_access_relationship_content(relationship_id)
  and public.is_relationship_participant(relationship_id)
  and ((status <> 'accepted') or (not hide_after_acceptance) or (created_by = (select auth.uid())))
);

drop policy if exists "participants create ruleset drafts" on public.relationship_rulesets;
create policy "participants create ruleset drafts"
on public.relationship_rulesets for insert to authenticated
with check (
  public.can_access_relationship_content(relationship_id)
  and public.is_relationship_participant(relationship_id)
  and created_by = (select auth.uid())
  and assigned_to <> (select auth.uid())
);

drop policy if exists "ruleset participants update proposal state" on public.relationship_rulesets;
create policy "ruleset participants update proposal state"
on public.relationship_rulesets for update to authenticated
using (
  public.can_access_relationship_content(relationship_id)
  and public.is_relationship_participant(relationship_id)
  and ((created_by = (select auth.uid())) or (assigned_to = (select auth.uid())))
)
with check (
  public.can_access_relationship_content(relationship_id)
  and public.is_relationship_participant(relationship_id)
  and ((created_by = (select auth.uid())) or (assigned_to = (select auth.uid())))
);

drop policy if exists relationship_role_change_participant_read on public.relationship_role_change_requests;
create policy relationship_role_change_participant_read
on public.relationship_role_change_requests for select to authenticated
using (
  public.can_access_relationship_content(relationship_id)
  and public.is_relationship_participant(relationship_id)
);

revoke all on function public.set_relationship_gallery_access(uuid,boolean) from public,anon;
grant execute on function public.set_relationship_gallery_access(uuid,boolean) to authenticated;
revoke all on function public.set_relationship_online_visibility(uuid,boolean) from public,anon;
grant execute on function public.set_relationship_online_visibility(uuid,boolean) to authenticated;
revoke all on function public.request_relationship_role_change(uuid,text) from public,anon;
grant execute on function public.request_relationship_role_change(uuid,text) to authenticated;
revoke all on function public.respond_relationship_role_change(uuid,text) from public,anon;
grant execute on function public.respond_relationship_role_change(uuid,text) to authenticated;
revoke all on function public.respond_relationship_ruleset(uuid,text) from public,anon;
grant execute on function public.respond_relationship_ruleset(uuid,text) to authenticated;
revoke all on function public.set_submissive_chat_silence(uuid,integer) from public,anon;
grant execute on function public.set_submissive_chat_silence(uuid,integer) to authenticated;
revoke all on function public.update_submissive_chat_controls(uuid,smallint) from public,anon;
grant execute on function public.update_submissive_chat_controls(uuid,smallint) to authenticated;
revoke all on function public.update_relationship_display_names(uuid,text,text) from public,anon;
grant execute on function public.update_relationship_display_names(uuid,text,text) to authenticated;
revoke all on function public.current_relationship_control_settings(uuid) from public,anon;
grant execute on function public.current_relationship_control_settings(uuid) to authenticated;
revoke all on function public.get_my_roulette_task_states(uuid,uuid[]) from public,anon;
grant execute on function public.get_my_roulette_task_states(uuid,uuid[]) to authenticated;

-- ===== supabase/migrations/20261213200000_secure_ask_grant_consumption_trigger.sql =====

-- The chat insert trigger consumes single-message ask grants internally.
-- Run it as a fixed-search_path definer so clients do not need direct UPDATE
-- permission on relationship_ask_requests.
CREATE OR REPLACE FUNCTION public.guard_chat_message_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  conversation_row public.chat_conversations%rowtype;
  relationship_row public.relationships%rowtype;
  other_user_id uuid;
  my_relationship_role text;
  dominant_user_id uuid;
  message_limit integer;
  base_message_limit integer;
  extra_messages integer:=0;
  lowered_limit integer;
  silence_until timestamptz;
  last_dominant_message_at timestamptz;
  submissive_messages_since_reply integer;
  settings jsonb;
  ask_grant public.relationship_ask_requests%rowtype;
begin
  if new.sender_id is distinct from auth.uid() then raise exception 'Messages must be sent by the authenticated participant'; end if;
  select * into conversation_row from public.chat_conversations c where c.id=new.conversation_id for update;
  if not found or conversation_row.status<>'active'
     or auth.uid() not in (conversation_row.requester_id,conversation_row.recipient_id) then
    raise exception 'An active chat conversation is required';
  end if;
  select * into relationship_row from public.relationships r
    where r.id=conversation_row.relationship_id and auth.uid() in (r.initiator_id,r.invitee_id)
      and conversation_row.requester_id in (r.initiator_id,r.invitee_id)
      and conversation_row.recipient_id in (r.initiator_id,r.invitee_id)
    for update;
  if not found or relationship_row.status<>'active'
     or not public.can_access_relationship_content(relationship_row.id) then
    raise exception 'The relationship must be active to send messages';
  end if;
  other_user_id:=case when auth.uid()=conversation_row.requester_id then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then raise exception 'Chat eligibility or consent changed'; end if;
  my_relationship_role:=case when auth.uid()=relationship_row.initiator_id then relationship_row.initiator_relation_role else relationship_row.invitee_relation_role end;

  if my_relationship_role in ('sub','slave') then
    silence_until:=relationship_row.submissive_silenced_until;
    if silence_until is not null and silence_until>clock_timestamp() then
      raise exception 'Chat is paused until %',silence_until;
    end if;

    settings:=public.current_relationship_control_settings(relationship_row.id);
    if coalesce((settings#>>'{ask_permission,enabled}')::boolean,false) then
      select * into ask_grant from public.relationship_ask_requests q
        where q.relationship_id=relationship_row.id and q.requester_id=auth.uid()
          and q.status='allowed' and q.grant_expires_at>clock_timestamp()
          and (q.grant_type='time_window' or q.messages_remaining>0)
        order by q.responded_at desc limit 1 for update;
      if not found then
        raise exception 'Anmod om tilladelse til at spørge, før du sender fri tekst';
      end if;
      if ask_grant.grant_type='single_message' then
        update public.relationship_ask_requests set status='consumed',messages_remaining=0 where id=ask_grant.id;
      end if;
    end if;

    base_message_limit:=relationship_row.submissive_message_limit;
    select coalesce(sum((a.action_config->>'count')::integer),0)::integer into extra_messages
      from public.relationship_point_actions a
      where a.relationship_id=relationship_row.id and a.subject_id=auth.uid()
        and a.action_code='extra_messages' and a.revoked_at is null
        and a.paused_at is null and a.expires_at>clock_timestamp();
    select min((a.action_config->>'limit')::integer) into lowered_limit
      from public.relationship_point_actions a
      where a.relationship_id=relationship_row.id and a.subject_id=auth.uid()
        and a.action_code='lower_message_limit' and a.revoked_at is null
        and a.paused_at is null and a.expires_at>clock_timestamp();
    message_limit:=case when base_message_limit is null then null else base_message_limit+extra_messages end;
    if lowered_limit is not null then message_limit:=least(coalesce(message_limit,lowered_limit),lowered_limit); end if;
    if message_limit is not null then
      dominant_user_id:=case when relationship_row.initiator_relation_role='dominant' then relationship_row.initiator_id else relationship_row.invitee_id end;
      select max(m.created_at) into last_dominant_message_at from public.chat_messages m
        where m.conversation_id=conversation_row.id and m.sender_id=dominant_user_id;
      select count(*)::integer into submissive_messages_since_reply from public.chat_messages m
        where m.conversation_id=conversation_row.id and m.sender_id=auth.uid()
          and (last_dominant_message_at is null or m.created_at>last_dominant_message_at);
      if submissive_messages_since_reply>=message_limit then
        raise exception 'You have reached the consecutive message limit. Wait for the Dominant to reply.';
      end if;
    end if;
  end if;
  new.created_at:=clock_timestamp();
  return new;
end;
$function$;

revoke all on function public.guard_chat_message_insert() from public, anon, authenticated;

-- ===== supabase/migrations/20261213210000_guard_remaining_controls_after_block.sql =====

-- Guard remaining relationship-control SECURITY DEFINER RPCs with durable
-- relationship access revocation. A block must stop settings mutations too.
CREATE OR REPLACE FUNCTION public.set_submissive_chat_silence(target_relationship_id uuid, target_duration_minutes integer)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships%rowtype;
  silence_end timestamptz;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_duration_minutes is null or target_duration_minutes not between 0 and 1440 then
    raise exception 'Silence duration must be between zero and 1440 minutes';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (rel.initiator_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
       or (rel.invitee_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may set chat silence';
  end if;

  silence_end:=case when target_duration_minutes=0 then null
    else clock_timestamp()+make_interval(mins=>target_duration_minutes) end;
  update public.relationships
  set submissive_silenced_until=silence_end
  where id=target_relationship_id;

  return silence_end;
end;
$function$;

CREATE OR REPLACE FUNCTION public.update_relationship_display_names(target_relationship_id uuid, target_dominant_name text, target_submissive_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships%rowtype;
  dominant_name text;
  submissive_name text;
  conversation_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  dominant_name:=nullif(btrim(target_dominant_name),'');
  submissive_name:=nullif(btrim(target_submissive_name),'');
  if dominant_name is null or submissive_name is null
     or char_length(dominant_name)>32 or char_length(submissive_name)>32 then
    raise exception 'Both display names must contain 1 to 32 characters';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status not in ('active','paused')
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (
         auth.uid() in (rel.initiator_id,rel.invitee_id)
         and coalesce(rel.initiator_relation_role,'undefined')='undefined'
         and coalesce(rel.invitee_relation_role,'undefined')='undefined'
       )
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may change its display names';
  end if;

  update public.relationships
  set dominant_display_name=dominant_name,
      submissive_display_name=submissive_name
  where id=target_relationship_id
  returning * into rel;

  select id into conversation_id from public.chat_conversations
  where relationship_id=target_relationship_id and status='active'
  order by created_at desc limit 1;

  if conversation_id is not null and rel.status='active' then
    insert into public.chat_messages(conversation_id,sender_id,body)
    values(
      conversation_id,
      auth.uid(),
      case
        when coalesce(rel.initiator_relation_role,'undefined')='undefined'
         and coalesce(rel.invitee_relation_role,'undefined')='undefined'
        then 'Visningsnavne til jeres eventuelle Top/Sub-roller er ændret: Top vises som "'||dominant_name||'", og Sub/Slave vises som "'||submissive_name||'".'
        else 'Visningsnavne ændret: Du vises fremover som "'||dominant_name||'", og din Sub/Slave vises som "'||submissive_name||'".'
      end
    );
  end if;

  return jsonb_build_object(
    'dominant_display_name',rel.dominant_display_name,
    'submissive_display_name',rel.submissive_display_name
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.update_submissive_chat_controls(target_relationship_id uuid, target_message_limit smallint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_message_limit is not null and target_message_limit not between 1 and 3 then
    raise exception 'Message limit must be unlimited or between one and three';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (rel.initiator_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
       or (rel.invitee_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may set chat controls';
  end if;

  update public.relationships
  set submissive_message_limit=target_message_limit
  where id=target_relationship_id
  returning * into rel;

  return jsonb_build_object(
    'submissive_message_limit',rel.submissive_message_limit,
    'submissive_silenced_until',rel.submissive_silenced_until
  );
end;
$function$;

revoke all on function public.set_submissive_chat_silence(uuid,integer) from public, anon;
grant execute on function public.set_submissive_chat_silence(uuid,integer) to authenticated;
revoke all on function public.update_submissive_chat_controls(uuid,smallint) from public, anon;
grant execute on function public.update_submissive_chat_controls(uuid,smallint) to authenticated;
revoke all on function public.update_relationship_display_names(uuid,text,text) from public, anon;
grant execute on function public.update_relationship_display_names(uuid,text,text) to authenticated;

-- ===== supabase/migrations/20261213220000_online_visibility_revocation_error_contract.sql =====

-- Preserve the ability to turn off relationship-scoped online visibility after
-- a block, while refusing any attempt to re-enable it after durable revocation.
CREATE OR REPLACE FUNCTION public.set_relationship_online_visibility(p_relationship_id uuid,p_enabled boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  my_role text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and auth.uid() in (r.initiator_id,r.invitee_id);
  if not found then raise exception 'Relationship participant required'; end if;

  -- Turning visibility off is always allowed for the owner, including after a
  -- block, consent withdrawal, role change, pause, or relationship end.
  if not p_enabled then
    delete from public.relationship_presence_preferences
    where relationship_id=p_relationship_id and visible_user_id=auth.uid();
    return true;
  end if;

  if rel.status<>'active' then
    raise exception 'Active relationship required';
  end if;
  if not public.can_access_relationship_content(rel.id) then
    raise exception 'Relationship access is unavailable';
  end if;

  my_role:=case when rel.initiator_id=auth.uid()
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  if my_role not in ('dominant','undefined') then
    raise exception 'Only a Dominant or Undefined participant may control their own online visibility';
  end if;
  if not public.is_age_verified(auth.uid())
     or not public.has_active_profile_consent(auth.uid()) then
    raise exception 'Active profile consent and age verification required';
  end if;

  insert into public.relationship_presence_preferences(
    relationship_id,visible_user_id,enabled,updated_at
  ) values(p_relationship_id,auth.uid(),true,now())
  on conflict(relationship_id,visible_user_id)
  do update set enabled=true,updated_at=now();
  return true;
end;
$$;

revoke all on function public.set_relationship_online_visibility(uuid,boolean) from public,anon;
grant execute on function public.set_relationship_online_visibility(uuid,boolean) to authenticated;

-- ===== supabase/migrations/20261214100000_revalidate_schedule_age_and_preserve_refusal.sql =====

-- Revalidate current age assurance for schedule creation/acceptance.
-- Keep decline and cancellation available as safety/refusal actions after a
-- participant loses age assurance or either side blocks the other.

create or replace function public.guard_relationship_blocked_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_relationship_id uuid;
begin
  if tg_table_name in ('relationship_tasks','relationship_schedule_items','roulette_sessions') then
    target_relationship_id := case when tg_op='DELETE' then old.relationship_id else new.relationship_id end;
  elsif tg_table_name in ('roulette_ready','roulette_responses') then
    select s.relationship_id into target_relationship_id
    from public.roulette_sessions s
    where s.id = case when tg_op='DELETE' then old.session_id else new.session_id end;
  end if;

  -- A participant must retain the ability to refuse a pending schedule
  -- proposal or cancel a pending/accepted item after shared access is revoked.
  if tg_table_name='relationship_schedule_items' and tg_op='UPDATE' then
    if old.status='pending' and new.status='declined'
       and new.created_by is distinct from auth.uid()
       and new.responded_by=auth.uid() and new.responded_at is not null
       and exists (
         select 1 from public.relationships r
         where r.id=old.relationship_id and auth.uid() in (r.initiator_id,r.invitee_id)
       ) then
      return new;
    end if;
    if old.status in ('pending','accepted') and new.status='cancelled'
       and new.cancelled_by=auth.uid() and new.cancelled_at is not null
       and exists (
         select 1 from public.relationships r
         where r.id=old.relationship_id and auth.uid() in (r.initiator_id,r.invitee_id)
       ) then
      return new;
    end if;
  end if;

  if target_relationship_id is null
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'Relationship access is unavailable';
  end if;

  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;
revoke all on function public.guard_relationship_blocked_write() from public, anon, authenticated;

create or replace function public.propose_relationship_schedule_item(
  target_relationship_id uuid, chosen_kind text, chosen_title text,
  chosen_details text, chosen_start_at timestamptz,
  chosen_end_at timestamptz default null, chosen_recurrence text default 'none',
  chosen_recurrence_until timestamptz default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare rel public.relationships; item_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.can_access_relationship_content(target_relationship_id)
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  if chosen_kind is null or chosen_kind not in ('appointment','routine')
     or chosen_recurrence is null or chosen_recurrence not in ('none','daily','weekly','monthly') then
    raise exception 'Invalid schedule item type';
  end if;
  if length(btrim(coalesce(chosen_title,''))) not between 3 and 100
     or length(btrim(coalesce(chosen_details,''))) not between 3 and 1200
     or chosen_start_at is null then raise exception 'A title, details and start time are required'; end if;
  if chosen_end_at is not null and chosen_end_at<=chosen_start_at then raise exception 'The end time must be after the start time'; end if;
  if chosen_kind='routine' and chosen_recurrence='none' then raise exception 'A routine must have a repeat frequency'; end if;
  if chosen_recurrence='none' and chosen_recurrence_until is not null then raise exception 'A one-time appointment cannot have a recurrence end date'; end if;
  if chosen_recurrence<>'none' and (chosen_recurrence_until is null or chosen_recurrence_until<chosen_start_at
     or chosen_recurrence_until>chosen_start_at+interval '1 year') then
    raise exception 'A recurring routine needs an end date within one year';
  end if;
  insert into public.relationship_schedule_items(relationship_id,created_by,item_kind,title,details,start_at,end_at,recurrence,recurrence_until)
  values(rel.id,auth.uid(),chosen_kind,btrim(chosen_title),btrim(chosen_details),chosen_start_at,chosen_end_at,chosen_recurrence,chosen_recurrence_until)
  returning id into item_id;
  return item_id;
end; $$;

create or replace function public.respond_relationship_schedule_item(target_item_id uuid, decision text, response_note text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare item public.relationship_schedule_items; rel public.relationships; next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('accept','decline') then raise exception 'Unsupported schedule response'; end if;
  if length(coalesce($3,''))>500 then raise exception 'Response note is too long'; end if;
  select * into item from public.relationship_schedule_items where id=target_item_id for update;
  if not found or item.status<>'pending' or item.created_by=auth.uid() then
    raise exception 'Only the other participant can respond to a pending proposal';
  end if;
  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  -- Declining is always a safe refusal. Only acceptance continues shared
  -- relationship activity and therefore requires access plus current age checks.
  if decision='accept' and (
       not public.can_access_relationship_content(item.relationship_id)
       or not public.is_age_verified(rel.initiator_id)
       or not public.is_age_verified(rel.invitee_id)
     ) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  next_status:=case decision when 'accept' then 'accepted' else 'declined' end;
  update public.relationship_schedule_items set status=next_status,
    response_note=nullif(btrim(coalesce($3,'')),''),
    responded_by=auth.uid(),responded_at=now()
  where id=item.id;
  return next_status;
end; $$;

create or replace function public.cancel_relationship_schedule_item(target_item_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare item public.relationship_schedule_items; rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items where id=target_item_id for update;
  if not found or item.status not in ('pending','accepted') then
    raise exception 'This schedule item can no longer be cancelled';
  end if;
  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  update public.relationship_schedule_items
  set status='cancelled',cancelled_by=auth.uid(),cancelled_at=now()
  where id=item.id;
  return 'cancelled';
end; $$;

create or replace function public.complete_relationship_schedule_item(target_item_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare item public.relationship_schedule_items; rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items where id=target_item_id for update;
  if not found or item.status<>'accepted' or item.recurrence<>'none' or item.start_at>now() then
    raise exception 'Only an accepted one-time item that has started can be completed';
  end if;
  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.can_access_relationship_content(item.relationship_id)
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  update public.relationship_schedule_items set status='completed' where id=item.id;
  return 'completed';
end; $$;

revoke all on function public.propose_relationship_schedule_item(uuid,text,text,text,timestamptz,timestamptz,text,timestamptz) from public,anon;
revoke all on function public.respond_relationship_schedule_item(uuid,text,text) from public,anon;
revoke all on function public.cancel_relationship_schedule_item(uuid) from public,anon;
revoke all on function public.complete_relationship_schedule_item(uuid) from public,anon;
grant execute on function public.propose_relationship_schedule_item(uuid,text,text,text,timestamptz,timestamptz,text,timestamptz) to authenticated;
grant execute on function public.respond_relationship_schedule_item(uuid,text,text) to authenticated;
grant execute on function public.cancel_relationship_schedule_item(uuid) to authenticated;
grant execute on function public.complete_relationship_schedule_item(uuid) to authenticated;

-- ===== supabase/migrations/20261214110000_revoke_schedule_history_read_after_block.sql =====

-- Schedule entries are shared relationship content. Keep historical entries
-- readable while a relationship is merely paused/ended, but hide them from
-- both participants after a durable block revocation.
drop policy if exists relationship_schedule_items_participant_read
  on public.relationship_schedule_items;

create policy relationship_schedule_items_participant_read
  on public.relationship_schedule_items
  for select to authenticated
  using (
    public.can_access_relationship_content(relationship_id)
    and public.is_relationship_participant(relationship_id)
  );

-- ===== supabase/migrations/20261214120000_enforce_relationship_state_eligibility.sql =====

-- Every path into an active relationship or counterproposal must enforce the
-- same current eligibility rules. The table still exposes narrowly scoped
-- UPDATE privileges for pause/resume and the guarded invitation workflow, so
-- the trigger is the final authority even if a client bypasses the RPC.
create or replace function public.guard_relationship_state()
returns trigger
language plpgsql
security definer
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

  -- This check deliberately lives in the trigger, not only in the RPC:
  -- direct PostgREST UPDATE calls must not activate stale invitations,
  -- counterproposals, or paused relationships after consent/age/block changes.
  if new.status is distinct from old.status
     and new.status in ('active','counter_proposed') then
    if not public.is_age_verified(old.initiator_id)
       or not public.is_age_verified(old.invitee_id)
       or not public.has_active_profile_consent(old.initiator_id)
       or not public.has_active_profile_consent(old.invitee_id)
       or not public.can_access_relationship_content(old.id)
       or exists (
         select 1 from public.blocks b
         where (b.blocker_id=old.initiator_id and b.blocked_id=old.invitee_id)
            or (b.blocker_id=old.invitee_id and b.blocked_id=old.initiator_id)
       ) then
      raise exception 'Both participants must remain age-verified, consenting and unblocked';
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
  elsif old.status = 'active' and new.status = 'paused' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can change its state'; end if;
    if not (
      (auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (
        coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined'
        and auth.uid() in (old.initiator_id,old.invitee_id)
      )
    ) then raise exception 'Only the assigned Top or a participant in an undecided relationship may pause it'; end if;
  elsif old.status = 'active' and new.status = 'ended' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can end it'; end if;
    new.ended_at := now();
  elsif old.status = 'paused' and new.status = 'active' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can resume it'; end if;
    if not (
      (auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (
        coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined'
        and auth.uid() in (old.initiator_id,old.invitee_id)
      )
    ) then raise exception 'Only the assigned Top or a participant in an undecided relationship may resume it'; end if;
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

revoke all on function public.guard_relationship_state() from public, anon, authenticated;

-- ===== supabase/migrations/20261214130000_clear_legacy_self_declared_birth_dates.sql =====

-- The checkbox-only 18+ declaration no longer needs a date of birth.
-- Scrub values collected by the earlier DOB-based self-declaration flow.
-- This is intentionally limited to self-declared records; provider-verified
-- records are not modified by this privacy cleanup.
update public.age_assurance
   set date_of_birth = null
 where provider = 'self_declaration'
   and date_of_birth is not null;

-- ===== supabase/migrations/20261214140000_harden_ruleset_questionnaire_author_guard.sql =====

-- A missing auth.uid() must never pass the questionnaire author check.
-- Keep the guard null-safe even when a caller has no authenticated subject.

create or replace function public.guard_relationship_ruleset_questionnaire()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  item jsonb;
  answer_value jsonb;
  item_count integer;
  unique_item_count integer;
begin
  if jsonb_typeof(new.questionnaire_answers) <> 'object'
     or jsonb_array_length(jsonb_path_query_array(new.questionnaire_answers, '$.*')) > 80
     or jsonb_typeof(new.structured_rules) <> 'array'
     or jsonb_array_length(new.structured_rules) > 80 then
    raise exception 'Invalid structured ruleset questionnaire';
  end if;

  for answer_value in
    select value from jsonb_each(new.questionnaire_answers)
  loop
    if jsonb_typeof(answer_value) <> 'string'
       or char_length(btrim(answer_value #>> '{}')) > 1000 then
      raise exception 'Questionnaire answers must be strings of at most 1000 characters';
    end if;
  end loop;

  for item in
    select value from jsonb_array_elements(new.structured_rules)
  loop
    if jsonb_typeof(item) <> 'object'
       or not (item ?& array['id','category','label','value','scope'])
       or (item - array['id','category','label','value','scope']::text[]) <> '{}'::jsonb
       or jsonb_typeof(item->'id') <> 'string'
       or jsonb_typeof(item->'category') <> 'string'
       or jsonb_typeof(item->'label') <> 'string'
       or jsonb_typeof(item->'value') <> 'string'
       or jsonb_typeof(item->'scope') <> 'string'
       or char_length(btrim(item->>'id')) not between 1 and 80
       or char_length(btrim(item->>'category')) not between 1 and 80
       or char_length(btrim(item->>'label')) not between 1 and 200
       or char_length(btrim(item->>'value')) not between 1 and 1000
       or item->>'scope' <> new.mode then
      raise exception 'Invalid structured rule or mismatched ruleset context';
    end if;
  end loop;

  select count(*), count(distinct value->>'id')
    into item_count, unique_item_count
  from jsonb_array_elements(new.structured_rules);

  if item_count <> unique_item_count then
    raise exception 'Structured rule identifiers must be unique';
  end if;

  if tg_op = 'INSERT' then
    -- The row is inserted as a draft with its complete questionnaire payload.
    -- The existing ruleset guard requires draft status and author identity;
    -- the following state transition to proposed requires at least one rule.
    return new;
  end if;

  if new.questionnaire_answers is distinct from old.questionnaire_answers
     or new.structured_rules is distinct from old.structured_rules then
    if auth.uid() is distinct from old.created_by or old.status not in ('draft','changes_requested') then
      raise exception 'Only the author may edit questionnaire answers before resubmission';
    end if;
  end if;

  if new.status = 'proposed'
     and old.status in ('draft','changes_requested')
     and jsonb_array_length(new.structured_rules) = 0 then
    raise exception 'A ruleset proposal must contain at least one concrete selected rule';
  end if;

  return new;
end;
$$;

-- ===== supabase/migrations/20261214150000_guard_ruleset_requests_and_control_pause_after_block.sql =====

-- Durable block revocation must also hide ruleset-request and control-pause history.
-- These tables are shared relationship content; participant identity alone is
-- not sufficient after a block, including after the block row is later removed.

drop policy if exists "participants read their ruleset requests"
  on public.relationship_ruleset_requests;
create policy "participants read their ruleset requests"
on public.relationship_ruleset_requests
for select to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and public.can_access_relationship_content(relationship_id)
  and (
    requested_by = (select auth.uid())
    or requested_from = (select auth.uid())
  )
);

drop policy if exists "participants update their ruleset request state"
  on public.relationship_ruleset_requests;
create policy "participants update their ruleset request state"
on public.relationship_ruleset_requests
for update to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and public.can_access_relationship_content(relationship_id)
  and (
    requested_by = (select auth.uid())
    or requested_from = (select auth.uid())
  )
)
with check (
  public.is_relationship_participant(relationship_id)
  and public.can_access_relationship_content(relationship_id)
  and (
    requested_by = (select auth.uid())
    or requested_from = (select auth.uid())
  )
);

drop policy if exists "submissives request rulesets"
  on public.relationship_ruleset_requests;
create policy "submissives request rulesets"
on public.relationship_ruleset_requests
for insert to authenticated
with check (
  requested_by = (select auth.uid())
  and public.is_relationship_participant(relationship_id)
  and public.can_access_relationship_content(relationship_id)
);

drop policy if exists relationship_control_pause_read
  on public.relationship_control_pause_periods;
create policy relationship_control_pause_read
on public.relationship_control_pause_periods
for select to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and public.can_access_relationship_content(relationship_id)
);

-- ===== supabase/migrations/20261215100000_help_safety_pause_two_party_resume.sql =====

-- Independent Help safety pause.
-- Either participant may stop all relationship activity immediately. Unlike the
-- ordinary Top-governed pause, resumption requires a request by one participant
-- and explicit confirmation by the other participant.

alter table public.relationships
  add column if not exists safety_pause_by uuid,
  add column if not exists safety_pause_resume_requested_by uuid;

comment on column public.relationships.safety_pause_by is
  'Non-null only when paused through the independent participant-initiated Help safety pause.';
comment on column public.relationships.safety_pause_resume_requested_by is
  'Participant who requested mutual resumption of a Help safety pause; the other participant must confirm.';

create or replace function public.guard_relationship_state()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  safety_rpc boolean;
begin
  if tg_op = 'INSERT' then
    if new.initiator_id <> auth.uid()
       or new.status <> 'pending'
       or new.accepted_at is not null
       or new.ended_at is not null
       or new.safety_pause_by is not null
       or new.safety_pause_resume_requested_by is not null then
      raise exception 'Relationship invitations must be created by the initiator in pending state';
    end if;
    return new;
  end if;

  safety_rpc := coalesce(current_setting('dominus.safety_pause_rpc', true), '') = old.id::text;

  if new.id is distinct from old.id
     or new.initiator_id is distinct from old.initiator_id
     or new.invitee_id is distinct from old.invitee_id
     or new.created_at is distinct from old.created_at then
    raise exception 'Relationship identity is immutable';
  end if;

  if (new.safety_pause_by is distinct from old.safety_pause_by
      or new.safety_pause_resume_requested_by is distinct from old.safety_pause_resume_requested_by)
     and not safety_rpc then
    raise exception 'Safety-pause state must be changed through the Help safety controls';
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

  if new.status is distinct from old.status
     and new.status in ('active','counter_proposed') then
    if not public.is_age_verified(old.initiator_id)
       or not public.is_age_verified(old.invitee_id)
       or not public.has_active_profile_consent(old.initiator_id)
       or not public.has_active_profile_consent(old.invitee_id)
       or not public.can_access_relationship_content(old.id)
       or exists (
         select 1 from public.blocks b
         where (b.blocker_id=old.initiator_id and b.blocked_id=old.invitee_id)
            or (b.blocker_id=old.invitee_id and b.blocked_id=old.initiator_id)
       ) then
      raise exception 'Both participants must remain age-verified, consenting and unblocked';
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
  elsif old.status = 'active' and new.status = 'paused' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can change its state';
    end if;
    if new.safety_pause_by is not null then
      if not safety_rpc or new.safety_pause_by is distinct from auth.uid()
         or new.safety_pause_resume_requested_by is not null then
        raise exception 'A safety pause must be initiated by the authenticated participant through Help';
      end if;
    elsif not (
      (auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (
        coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined'
        and auth.uid() in (old.initiator_id,old.invitee_id)
      )
    ) then
      raise exception 'Only the assigned Top or a participant in an undecided relationship may pause it';
    end if;
  elsif old.status = 'active' and new.status = 'ended' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can end it'; end if;
    new.ended_at := now();
  elsif old.status = 'paused' and new.status = 'active' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then raise exception 'Only a relationship participant can resume it'; end if;
    if old.safety_pause_by is not null then
      if not safety_rpc
         or old.safety_pause_resume_requested_by is null
         or old.safety_pause_resume_requested_by = auth.uid()
         or new.safety_pause_by is not null
         or new.safety_pause_resume_requested_by is not null then
        raise exception 'A safety pause can only end after the other participant confirms resumption';
      end if;
    elsif not (
      (auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (
        coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined'
        and auth.uid() in (old.initiator_id,old.invitee_id)
      )
    ) then
      raise exception 'Only the assigned Top or a participant in an undecided relationship may resume it';
    end if;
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

revoke all on function public.guard_relationship_state() from public, anon, authenticated;

create or replace function public.activate_relationship_safety_pause(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Relationship participant access required';
  end if;
  if rel.status <> 'active' then
    raise exception 'Only an active relationship can enter a safety pause';
  end if;
  perform set_config('dominus.safety_pause_rpc',rel.id::text,true);
  update public.relationships
     set status='paused',
         safety_pause_by=auth.uid(),
         safety_pause_resume_requested_by=null
   where id=rel.id;
  return 'paused';
end;
$$;

create or replace function public.request_relationship_safety_resume(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Relationship participant access required';
  end if;
  if rel.status <> 'paused' or rel.safety_pause_by is null then
    raise exception 'There is no active Help safety pause';
  end if;
  if rel.safety_pause_resume_requested_by is not null then
    if rel.safety_pause_resume_requested_by=auth.uid() then return 'awaiting_other_participant'; end if;
    raise exception 'The other participant has already requested resumption';
  end if;
  perform set_config('dominus.safety_pause_rpc',rel.id::text,true);
  update public.relationships
     set safety_pause_resume_requested_by=auth.uid()
   where id=rel.id;
  return 'awaiting_other_participant';
end;
$$;

create or replace function public.confirm_relationship_safety_resume(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Relationship participant access required';
  end if;
  if rel.status <> 'paused' or rel.safety_pause_by is null
     or rel.safety_pause_resume_requested_by is null
     or rel.safety_pause_resume_requested_by=auth.uid() then
    raise exception 'The other participant must request resumption first';
  end if;
  perform set_config('dominus.safety_pause_rpc',rel.id::text,true);
  update public.relationships
     set status='active',
         safety_pause_by=null,
         safety_pause_resume_requested_by=null
   where id=rel.id;
  return 'active';
end;
$$;

revoke all on function public.activate_relationship_safety_pause(uuid) from public, anon;
revoke all on function public.request_relationship_safety_resume(uuid) from public, anon;
revoke all on function public.confirm_relationship_safety_resume(uuid) from public, anon;
grant execute on function public.activate_relationship_safety_pause(uuid) to authenticated;
grant execute on function public.request_relationship_safety_resume(uuid) to authenticated;
grant execute on function public.confirm_relationship_safety_resume(uuid) to authenticated;

-- ===== supabase/migrations/20261215110000_allow_withdraw_safety_resume_request.sql =====

-- A participant may withdraw their own proposed safety-pause resumption.
-- The other participant must never be able to confirm a request after it was
-- withdrawn by its requester.
create or replace function public.cancel_relationship_safety_resume_request(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Relationship participant access required';
  end if;
  if rel.status <> 'paused' or rel.safety_pause_by is null
     or rel.safety_pause_resume_requested_by is distinct from auth.uid() then
    raise exception 'You do not have an active resumption request to withdraw';
  end if;
  perform set_config('dominus.safety_pause_rpc',rel.id::text,true);
  update public.relationships
     set safety_pause_resume_requested_by=null
   where id=rel.id;
  return 'cancelled';
end;
$$;

revoke all on function public.cancel_relationship_safety_resume_request(uuid) from public, anon;
grant execute on function public.cancel_relationship_safety_resume_request(uuid) to authenticated;

-- ===== supabase/migrations/20261215120000_require_caller_consent_for_private_id_lookup.sql =====

-- Exact private-ID lookup requires active consent from both sides.
-- A shared ID is a discovery address, not a way to bypass the caller's own
-- profile-consent withdrawal.
create or replace function public.lookup_profile_by_public_id(p_public_id text)
returns table (
  id uuid,
  handle text,
  display_name text,
  role text,
  city text,
  bio text,
  avatar_path text,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.handle, p.display_name, p.role, p.city, p.bio, p.avatar_path, p.created_at
  from public.profiles p
  where auth.uid() is not null
    and p_public_id ~ '^DOM-[0-9A-F]{32}$'
    and p.public_id = p_public_id
    and p.id <> auth.uid()
    and public.is_age_verified(auth.uid())
    and public.is_age_verified(p.id)
    and public.has_active_profile_consent(auth.uid())
    and public.has_active_profile_consent(p.id)
    and not exists (
      select 1 from public.blocks b
      where (b.blocker_id = auth.uid() and b.blocked_id = p.id)
         or (b.blocker_id = p.id and b.blocked_id = auth.uid())
    )
  limit 1;
$$;

revoke all on function public.lookup_profile_by_public_id(text) from public, anon, authenticated;
grant execute on function public.lookup_profile_by_public_id(text) to authenticated;

comment on function public.lookup_profile_by_public_id(text) is
  'Resolves one exact privately shared DOMINUS ID regardless of discovery visibility, while requiring both users to retain age assurance, active profile consent and no mutual block.';

-- ===== supabase/migrations/20261215130000_allow_safe_decline_after_relationship_revocation.sql =====

-- Preserve safe refusal/closure after durable relationship revocation.
-- A block must prevent approvals and further negotiation, but must not trap a
-- participant in a pending proposal they no longer consent to.
create or replace function public.respond_relationship_role_change(
  target_request_id uuid,
  response text
)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  target_relationship_id uuid;
  req public.relationship_role_change_requests;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if response is null or response not in ('approve','decline','cancel') then
    raise exception 'Unsupported response';
  end if;

  -- Keep the established parent-then-child lock order.
  select relationship_id into target_relationship_id
  from public.relationship_role_change_requests
  where id=target_request_id;
  if not found then raise exception 'Role change request is no longer pending'; end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or (response='approve' and not public.can_access_relationship_content(target_relationship_id)) then
    raise exception 'An active relationship is required';
  end if;

  select * into req from public.relationship_role_change_requests
  where id=target_request_id and relationship_id=rel.id
  for update;
  if not found or req.status <> 'pending' then
    raise exception 'Role change request is no longer pending';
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

  update public.relationship_permission_requests
    set status='superseded',
        responded_at=now(),
        response_note='Lukket automatisk, fordi rollefordelingen blev ændret.'
    where relationship_id=rel.id
      and status in ('pending','clarification_requested');

  update public.relationship_role_change_requests
    set applied_at=now()
    where id=req.id;
  return 'approved';
end;
$function$;

create or replace function public.respond_relationship_ruleset(
  target_ruleset_id uuid,
  target_response text
)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  ruleset_row public.relationship_rulesets%rowtype;
  relationship_row public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_response is null
     or target_response not in ('accepted','declined','changes_requested') then
    raise exception 'Invalid ruleset response';
  end if;

  select * into ruleset_row
  from public.relationship_rulesets rs
  where rs.id=target_ruleset_id
    and rs.assigned_to=auth.uid()
    and rs.status='proposed'
  for update;

  if not found then raise exception 'Proposed ruleset not found'; end if;

  select * into relationship_row
  from public.relationships r
  where r.id=ruleset_row.relationship_id
  for update;

  if not found
     or relationship_row.status<>'active'
     or auth.uid() not in (relationship_row.initiator_id,relationship_row.invitee_id)
     or (target_response <> 'declined' and (
       not public.can_access_relationship_content(relationship_row.id)
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id)
     )) then
    raise exception 'An active relationship with current age assurance for both participants is required';
  end if;

  update public.relationship_rulesets
  set status=target_response
  where id=target_ruleset_id;

  return target_response;
end;
$function$;

revoke all on function public.respond_relationship_role_change(uuid,text) from public,anon;
grant execute on function public.respond_relationship_role_change(uuid,text) to authenticated;
revoke all on function public.respond_relationship_ruleset(uuid,text) from public,anon;
grant execute on function public.respond_relationship_ruleset(uuid,text) to authenticated;

-- ===== supabase/migrations/20261215140000_reject_null_relationship_role_change.sql =====

-- Reject NULL role choices before constructing a role-change proposal.
-- SQL three-valued logic makes "NULL NOT IN (...)" evaluate to NULL, not TRUE.
CREATE OR REPLACE FUNCTION public.request_relationship_role_change(target_relationship_id uuid, chosen_my_role text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'An active relationship is required';
  end if;
  if chosen_my_role is null
     or chosen_my_role not in ('dominant','sub','slave','undefined') then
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
$function$;


-- Do not create relationship notifications after durable access revocation.
-- Safe decline/cancel remains available, but must not reopen contact through
-- a notification side effect.
CREATE OR REPLACE FUNCTION public.notify_role_change_request()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  recipient uuid;
begin
  if tg_op='INSERT' and new.status='pending' then
    select case when new.requested_by=r.initiator_id then r.invitee_id else r.initiator_id end
      into recipient
    from public.relationships r where r.id=new.relationship_id;
    if public.can_access_relationship_content(new.relationship_id) then
      perform public.enqueue_notification(
        recipient,new.requested_by,new.relationship_id,null,'role_change',
        'Rolleforslag afventer dig',
        'Den anden part foreslår en ny rollefordeling. Intet ændres, før du godkender.',
        'dynamic','relationship_role_change_requests',new.id,'role-change:'||new.id::text
      );
    end if;
  elsif tg_op='UPDATE' and old.status='pending' and new.status in ('approved','declined') then
    if public.can_access_relationship_content(new.relationship_id) then
      perform public.enqueue_notification(
        new.requested_by,new.responded_by,new.relationship_id,null,'role_change_response',
        case when new.status='approved' then 'Rolleforslaget er godkendt' else 'Rolleforslaget er afslået' end,
        case when new.status='approved'
          then 'Den anden part har godkendt den nye rollefordeling.'
          else 'Den anden part har afslået rolleforslaget. Den nuværende rollefordeling er uændret.' end,
        'dynamic','relationship_role_change_requests',new.id,
        'role-change-response:'||new.id::text||':'||new.status
      );
    end if;
  end if;
  return new;
end;
$function$;

-- ===== supabase/migrations/20261217100000_terminate_roulette_on_relationship_revocation.sql =====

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

-- ===== supabase/migrations/20261217110000_preserve_schedule_exit_after_block.sql =====

-- Preserve non-affirmative schedule exits after a durable block.
-- Decline/cancel are terminal safety choices; acceptance and completion remain
-- unavailable once relationship content access has been revoked.

create or replace function public.guard_relationship_blocked_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_relationship_id uuid;
  safe_roulette_termination boolean := false;
  safe_schedule_exit boolean := false;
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
    elsif tg_table_name = 'relationship_schedule_items' and tg_op = 'UPDATE' then
      safe_schedule_exit :=
        (
          old.status = 'pending'
          and new.status = 'declined'
          and auth.uid() is not null
          and new.responded_by = auth.uid()
          and new.responded_at is not null
          and (to_jsonb(new) - 'status' - 'response_note' - 'responded_by' - 'responded_at')
              = (to_jsonb(old) - 'status' - 'response_note' - 'responded_by' - 'responded_at')
        )
        or
        (
          old.status in ('pending','accepted')
          and new.status = 'cancelled'
          and auth.uid() is not null
          and new.cancelled_by = auth.uid()
          and new.cancelled_at is not null
          and (to_jsonb(new) - 'status' - 'cancelled_by' - 'cancelled_at')
              = (to_jsonb(old) - 'status' - 'cancelled_by' - 'cancelled_at')
        );
    end if;

    if not safe_roulette_termination and not safe_schedule_exit then
      raise exception 'Relationship access is unavailable';
    end if;
  end if;

  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;

-- Declining is a refusal, not renewed participation. Keep it available to the
-- invited participant after a block or relationship revocation.
create or replace function public.respond_relationship_schedule_item(
  target_item_id uuid, decision text, response_note text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
  next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('accept','decline') then
    raise exception 'Unsupported schedule response';
  end if;
  if length(coalesce(response_note,''))>500 then
    raise exception 'Response note is too long';
  end if;

  select * into item from public.relationship_schedule_items
  where id=target_item_id for update;
  if not found or item.status<>'pending' or item.created_by=auth.uid() then
    raise exception 'Only the other participant can respond to a pending proposal';
  end if;

  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;

  if decision='accept' then
    if rel.status<>'active'
       or not public.can_access_relationship_content(item.relationship_id) then
      raise exception 'An active relationship is required';
    end if;
    next_status := 'accepted';
  else
    next_status := 'declined';
  end if;

  update public.relationship_schedule_items
  set status=next_status,
      response_note=nullif(btrim(coalesce($3,'')),''),
      responded_by=auth.uid(),
      responded_at=now()
  where id=item.id;
  return next_status;
end;
$$;

-- Cancellation is always a terminal, non-affirmative exit for a participant.
-- It remains available after block/revocation; completion does not.
create or replace function public.cancel_relationship_schedule_item(target_item_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items
  where id=target_item_id for update;
  if not found or item.status not in ('pending','accepted') then
    raise exception 'This schedule item can no longer be cancelled';
  end if;

  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;

  update public.relationship_schedule_items
  set status='cancelled',cancelled_by=auth.uid(),cancelled_at=now()
  where id=item.id;
  return 'cancelled';
end;
$$;

revoke all on function public.guard_relationship_blocked_write() from public, anon, authenticated;
revoke all on function public.respond_relationship_schedule_item(uuid,text,text) from public, anon;
revoke all on function public.cancel_relationship_schedule_item(uuid) from public, anon;
grant execute on function public.respond_relationship_schedule_item(uuid,text,text) to authenticated;
grant execute on function public.cancel_relationship_schedule_item(uuid) to authenticated;

-- ===== supabase/migrations/20261218100000_tighten_schedule_safety_after_revocation.sql =====

-- Tighten schedule actions after pause/revocation and re-check age at acceptance.
create or replace function public.respond_relationship_schedule_item(
  target_item_id uuid, decision text, response_note text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
  next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('accept','decline') then
    raise exception 'Unsupported schedule response';
  end if;
  if length(coalesce(response_note,''))>500 then
    raise exception 'Response note is too long';
  end if;

  select * into item from public.relationship_schedule_items
  where id=target_item_id for update;
  if not found or item.status<>'pending' or item.created_by=auth.uid() then
    raise exception 'Only the other participant can respond to a pending proposal';
  end if;

  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;

  if decision='accept' then
    if rel.status<>'active'
       or not public.can_access_relationship_content(item.relationship_id)
       or not public.is_age_verified(rel.initiator_id)
       or not public.is_age_verified(rel.invitee_id) then
      raise exception 'Both verified adults must remain in an active relationship';
    end if;
    next_status := 'accepted';
  else
    next_status := 'declined';
  end if;

  update public.relationship_schedule_items
  set status=next_status,
      response_note=nullif(btrim(coalesce($3,'')),''),
      responded_by=auth.uid(),
      responded_at=now()
  where id=item.id;
  return next_status;
end;
$$;

create or replace function public.cancel_relationship_schedule_item(target_item_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
  content_access boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items
  where id=target_item_id for update;
  if not found or item.status not in ('pending','accepted') then
    raise exception 'This schedule item can no longer be cancelled';
  end if;

  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Only a relationship participant can cancel this item';
  end if;

  content_access := public.can_access_relationship_content(item.relationship_id);
  if rel.status<>'active' and content_access then
    raise exception 'An active relationship is required';
  end if;

  update public.relationship_schedule_items
  set status='cancelled',cancelled_by=auth.uid(),cancelled_at=now()
  where id=item.id;
  return 'cancelled';
end;
$$;

create or replace function public.complete_relationship_schedule_item(target_item_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items
  where id=target_item_id for update;
  if not found or item.status<>'accepted' or item.recurrence<>'none'
     or item.start_at>now() then
    raise exception 'Only an accepted one-time item that has started can be completed';
  end if;

  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(item.relationship_id)
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;

  update public.relationship_schedule_items set status='completed' where id=item.id;
  return 'completed';
end;
$$;

revoke all on function public.respond_relationship_schedule_item(uuid,text,text) from public,anon;
revoke all on function public.cancel_relationship_schedule_item(uuid) from public,anon;
revoke all on function public.complete_relationship_schedule_item(uuid) from public,anon;
grant execute on function public.respond_relationship_schedule_item(uuid,text,text) to authenticated;
grant execute on function public.cancel_relationship_schedule_item(uuid) to authenticated;
grant execute on function public.complete_relationship_schedule_item(uuid) to authenticated;

-- ===== supabase/migrations/20261218110000_revoke_boundary_trigger_api_execute.sql =====

-- Revoke direct API execution of boundary trigger functions.
-- Trigger execution does not require client EXECUTE privileges.

revoke all on function public.require_boundary_consent_for_profile() from public, anon, authenticated;
revoke all on function public.withdraw_boundary_profile_on_consent_withdrawal() from public, anon, authenticated;

-- ===== supabase/migrations/20261218230000_revoke_boundary_consent_trigger_execute.sql =====

-- Trigger functions are invoked by PostgreSQL through their triggers, not by API callers.
-- Keep this trigger-only function unavailable to PUBLIC, anon, and authenticated RPC callers.
revoke all on function public.guard_participant_boundary_consent_update() from public, anon, authenticated;

-- ===== supabase/migrations/20261218235900_revoke_default_public_function_execute.sql =====

-- PostgreSQL grants EXECUTE on new functions to PUBLIC by default.
-- Remove that default for functions created by the postgres migration role.
-- Existing functions keep their explicit grants; this only protects future functions.
alter default privileges for role postgres
revoke execute on functions from public;

-- ===== supabase/migrations/20261219100000_enforce_top_governed_help_safety_pause.sql =====

begin;

-- Keep the existing relationship guard's complete lifecycle, role-change,
-- age/consent, and durable block checks. Only replace Help safety-pause
-- authority and remove the obsolete mutual-resumption state.
drop function if exists public.cancel_relationship_safety_resume_request(uuid);
drop function if exists public.confirm_relationship_safety_resume(uuid);
drop function if exists public.request_relationship_safety_resume(uuid);

create or replace function public.guard_relationship_state()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  safety_rpc boolean;
begin
  if tg_op = 'INSERT' then
    if new.initiator_id <> auth.uid()
       or new.status <> 'pending'
       or new.accepted_at is not null
       or new.ended_at is not null
       or new.safety_pause_by is not null then
      raise exception 'Relationship invitations must be created by the initiator in pending state';
    end if;
    return new;
  end if;

  safety_rpc := coalesce(current_setting('dominus.safety_pause_rpc', true), '') = old.id::text;

  if new.id is distinct from old.id
     or new.initiator_id is distinct from old.initiator_id
     or new.invitee_id is distinct from old.invitee_id
     or new.created_at is distinct from old.created_at then
    raise exception 'Relationship identity is immutable';
  end if;

  if new.safety_pause_by is distinct from old.safety_pause_by
     and not safety_rpc then
    raise exception 'Safety-pause state must be changed through the Help safety controls';
  end if;

  if new.initiator_relation_role is distinct from old.initiator_relation_role
     or new.invitee_relation_role is distinct from old.invitee_relation_role then
    if old.status = 'active' and new.status = 'active' then
      if not exists (
        select 1 from public.relationship_role_change_requests q
        where q.relationship_id = old.id
          and q.status = 'approved'
          and q.responded_by = auth.uid()
          and q.requested_by <> auth.uid()
          and q.applied_at is null
          and q.requested_initiator_role = new.initiator_relation_role
          and q.requested_invitee_role = new.invitee_relation_role
      ) then
        raise exception 'A role change requires explicit approval by the other participant';
      end if;
    elsif old.status <> 'pending'
       or new.status not in ('active', 'counter_proposed')
       or auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee may set the final role pairing while accepting';
    end if;
  end if;

  if new.status is distinct from old.status
     and new.status in ('active', 'counter_proposed') then
    if not public.is_age_verified(old.initiator_id)
       or not public.is_age_verified(old.invitee_id)
       or not public.has_active_profile_consent(old.initiator_id)
       or not public.has_active_profile_consent(old.invitee_id)
       or not public.can_access_relationship_content(old.id)
       or exists (
         select 1 from public.blocks b
         where (b.blocker_id = old.initiator_id and b.blocked_id = old.invitee_id)
            or (b.blocker_id = old.invitee_id and b.blocked_id = old.initiator_id)
       ) then
      raise exception 'Both participants must remain age-verified, consenting and unblocked';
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
    if auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee can accept a relationship invitation';
    end if;
    new.accepted_at := now();
    new.ended_at := null;
  elsif old.status = 'pending' and new.status = 'counter_proposed' then
    if auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee can counter a relationship invitation';
    end if;
    new.accepted_at := null;
    new.ended_at := null;
  elsif old.status = 'counter_proposed' and new.status = 'active' then
    if auth.uid() <> old.initiator_id then
      raise exception 'Only the original proposer can accept a counterproposal';
    end if;
    new.accepted_at := now();
    new.ended_at := null;
  elsif old.status = 'pending' and new.status = 'declined' then
    if auth.uid() <> old.invitee_id then
      raise exception 'Only the invitee can decline a relationship invitation';
    end if;
    new.accepted_at := null;
    new.ended_at := now();
  elsif old.status = 'counter_proposed' and new.status = 'declined' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can decline a counterproposal';
    end if;
    new.accepted_at := null;
    new.ended_at := now();
  elsif old.status = 'pending' and new.status = 'cancelled' then
    if auth.uid() <> old.initiator_id then
      raise exception 'Only the initiator can cancel a pending relationship invitation';
    end if;
    new.accepted_at := null;
    new.ended_at := now();
  elsif old.status = 'active' and new.status = 'paused' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can change its state';
    end if;
    if new.safety_pause_by is not null
       and (not safety_rpc or new.safety_pause_by is distinct from auth.uid()) then
      raise exception 'A Help safety pause must be activated through its authorized control';
    end if;
    if not (
      (auth.uid() = old.initiator_id and old.initiator_relation_role = 'dominant')
      or (auth.uid() = old.invitee_id and old.invitee_relation_role = 'dominant')
      or (
        coalesce(old.initiator_relation_role, 'undefined') = 'undefined'
        and coalesce(old.invitee_relation_role, 'undefined') = 'undefined'
        and auth.uid() in (old.initiator_id, old.invitee_id)
      )
    ) then
      raise exception 'Only the assigned Top or a participant in an undecided relationship may pause it';
    end if;
  elsif old.status = 'active' and new.status = 'ended' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can end it';
    end if;
    new.ended_at := now();
  elsif old.status = 'paused' and new.status = 'active' then
    if auth.uid() not in (old.initiator_id, old.invitee_id) then
      raise exception 'Only a relationship participant can resume it';
    end if;
    if old.safety_pause_by is not null
       and (not safety_rpc or new.safety_pause_by is not null) then
      raise exception 'A Help safety pause must be resumed through its authorized control';
    end if;
    if not (
      (auth.uid() = old.initiator_id and old.initiator_relation_role = 'dominant')
      or (auth.uid() = old.invitee_id and old.invitee_relation_role = 'dominant')
      or (
        coalesce(old.initiator_relation_role, 'undefined') = 'undefined'
        and coalesce(old.invitee_relation_role, 'undefined') = 'undefined'
        and auth.uid() in (old.initiator_id, old.invitee_id)
      )
    ) then
      raise exception 'Only the assigned Top or a participant in an undecided relationship may resume it';
    end if;
    new.ended_at := null;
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

alter table public.relationships
  drop column if exists safety_pause_resume_requested_by;

create or replace function public.activate_relationship_safety_pause(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
begin
  select * into rel
  from public.relationships
  where id = target_relationship_id
    and auth.uid() in (initiator_id, invitee_id)
  for update;

  if not found then
    raise exception 'Relationship not found or access denied';
  end if;
  if rel.status <> 'active' then
    raise exception 'Only an active relationship can enter a safety pause';
  end if;
  if not (
    (auth.uid() = rel.initiator_id and rel.initiator_relation_role = 'dominant')
    or (auth.uid() = rel.invitee_id and rel.invitee_relation_role = 'dominant')
    or (
      coalesce(rel.initiator_relation_role, 'undefined') = 'undefined'
      and coalesce(rel.invitee_relation_role, 'undefined') = 'undefined'
    )
  ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may activate a safety pause';
  end if;

  perform pg_catalog.set_config('dominus.safety_pause_rpc', target_relationship_id::text, true);
  update public.relationships
  set status = 'paused', safety_pause_by = auth.uid()
  where id = target_relationship_id;

  return 'paused';
end;
$$;

create or replace function public.resume_relationship_safety_pause(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
begin
  select * into rel
  from public.relationships
  where id = target_relationship_id
    and auth.uid() in (initiator_id, invitee_id)
  for update;

  if not found then
    raise exception 'Relationship not found or access denied';
  end if;
  if rel.status <> 'paused' or rel.safety_pause_by is null then
    raise exception 'No active Help safety pause exists for this relationship';
  end if;
  if not (
    (auth.uid() = rel.initiator_id and rel.initiator_relation_role = 'dominant')
    or (auth.uid() = rel.invitee_id and rel.invitee_relation_role = 'dominant')
    or (
      coalesce(rel.initiator_relation_role, 'undefined') = 'undefined'
      and coalesce(rel.invitee_relation_role, 'undefined') = 'undefined'
    )
  ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may resume a safety pause';
  end if;

  perform pg_catalog.set_config('dominus.safety_pause_rpc', target_relationship_id::text, true);
  update public.relationships
  set status = 'active', safety_pause_by = null
  where id = target_relationship_id;

  return 'active';
end;
$$;

revoke all on function public.activate_relationship_safety_pause(uuid) from public, anon;
grant execute on function public.activate_relationship_safety_pause(uuid) to authenticated;
revoke all on function public.resume_relationship_safety_pause(uuid) from public, anon;
grant execute on function public.resume_relationship_safety_pause(uuid) to authenticated;

comment on function public.activate_relationship_safety_pause(uuid) is
  'Activates the Help safety pause for the assigned Top, or either participant while both relationship roles are undefined.';
comment on function public.resume_relationship_safety_pause(uuid) is
  'Resumes a Help safety pause for the assigned Top, or either participant while both relationship roles are undefined.';
comment on column public.relationships.safety_pause_by is
  'Actor who activated the Help safety pause; only the assigned Top or either participant in an undecided relationship may activate or resume it.';

commit;
