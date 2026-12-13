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
