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
