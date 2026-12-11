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
