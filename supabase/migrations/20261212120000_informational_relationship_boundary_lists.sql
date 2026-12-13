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
