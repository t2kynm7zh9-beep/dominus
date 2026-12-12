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
