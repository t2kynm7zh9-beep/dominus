begin;
drop function if exists public.cancel_relationship_safety_resume_request(uuid);
drop function if exists public.confirm_relationship_safety_resume(uuid);
drop function if exists public.request_relationship_safety_resume(uuid);

create or replace function public.guard_relationship_state()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare safety_rpc boolean;
begin
  if tg_op = 'INSERT' then
    if new.status not in ('pending', 'counter_proposed') or new.accepted_at is not null then
      raise exception 'Relationships must start pending or counter-proposed and cannot be inserted as active';
    end if;
    if new.safety_pause_by is not null then
      raise exception 'A relationship cannot be inserted with an active safety pause';
    end if;
    return new;
  end if;
  safety_rpc := coalesce(current_setting('dominus.safety_pause_rpc', true), '') = old.id::text;
  if new.id is distinct from old.id
     or new.initiator_id is distinct from old.initiator_id
     or new.invitee_id is distinct from old.invitee_id then
    raise exception 'Relationship participants and identity are immutable';
  end if;
  if new.safety_pause_by is distinct from old.safety_pause_by and not safety_rpc then
    raise exception 'Safety-pause metadata can only be changed through the authorized Help control';
  end if;
  if old.status = 'ended' and new.status is distinct from old.status then
    raise exception 'An ended relationship is terminal';
  end if;
  if new.status = old.status then
    if new.accepted_at is distinct from old.accepted_at and old.accepted_at is not null then
      raise exception 'Relationship acceptance is immutable once recorded';
    end if;
    if new.initiator_relation_role is distinct from old.initiator_relation_role
       or new.invitee_relation_role is distinct from old.invitee_relation_role then
      if old.status <> 'active' then
        raise exception 'Relationship roles can only be changed while active';
      end if;
      if auth.uid() not in (old.initiator_id, old.invitee_id) then
        raise exception 'Only relationship participants can propose role changes';
      end if;
    end if;
    return new;
  end if;
  if auth.uid() not in (old.initiator_id, old.invitee_id) then
    raise exception 'Only relationship participants can change relationship state';
  end if;
  if old.status = 'pending' and new.status in ('active', 'counter_proposed') then
    if new.status = 'active' and auth.uid() <> old.invitee_id then
      raise exception 'Only the invited participant can accept a relationship';
    end if;
    if new.status = 'counter_proposed' and auth.uid() <> old.invitee_id then
      raise exception 'Only the invited participant can counter-propose a relationship';
    end if;
    if new.status = 'active' then
      if new.accepted_at is null then new.accepted_at := now(); end if;
    elsif new.accepted_at is not null then
      raise exception 'A counter-proposed relationship cannot be marked accepted';
    end if;
  elsif old.status = 'counter_proposed' and new.status = 'active' then
    if auth.uid() <> old.initiator_id then
      raise exception 'Only the original initiator can accept a counter-proposal';
    end if;
    if new.accepted_at is null then new.accepted_at := now(); end if;
  elsif old.status = 'active' and new.status = 'paused' then
    if new.safety_pause_by is not null then
      if not safety_rpc or new.safety_pause_by is distinct from auth.uid() then
        raise exception 'A Help safety pause can only be activated through its authorized control';
      end if;
    end if;
    if not (
      (auth.uid() = old.initiator_id and old.initiator_relation_role = 'dominant')
      or (auth.uid() = old.invitee_id and old.invitee_relation_role = 'dominant')
      or (coalesce(old.initiator_relation_role, 'undefined') = 'undefined'
          and coalesce(old.invitee_relation_role, 'undefined') = 'undefined')
    ) then
      raise exception 'Only the assigned Top or a participant in an undecided relationship may pause it';
    end if;
  elsif old.status = 'paused' and new.status = 'active' then
    if old.safety_pause_by is not null then
      if not safety_rpc or new.safety_pause_by is not null then
        raise exception 'A Help safety pause must be resumed through its authorized control';
      end if;
    end if;
    if not (
      (auth.uid() = old.initiator_id and old.initiator_relation_role = 'dominant')
      or (auth.uid() = old.invitee_id and old.invitee_relation_role = 'dominant')
      or (coalesce(old.initiator_relation_role, 'undefined') = 'undefined'
          and coalesce(old.invitee_relation_role, 'undefined') = 'undefined')
    ) then
      raise exception 'Only the assigned Top or a participant in an undecided relationship may resume it';
    end if;
    new.ended_at := null;
  elsif new.status = 'ended' then
    new.ended_at := coalesce(new.ended_at, now());
  else
    raise exception 'Unsupported relationship state transition: % -> %', old.status, new.status;
  end if;
  if new.status = 'active' then
    if exists (
      select 1 from public.blocks b
      where (b.blocker_id = old.initiator_id and b.blocked_id = old.invitee_id)
         or (b.blocker_id = old.invitee_id and b.blocked_id = old.initiator_id)
    ) then raise exception 'A blocked relationship cannot become active'; end if;
    if exists (
      select 1 from public.profile_consents pc
      where pc.user_id in (old.initiator_id, old.invitee_id)
        and pc.purpose = 'sensitive_profile' and pc.withdrawn_at is not null
    ) then raise exception 'A relationship cannot become active after consent withdrawal'; end if;
    if exists (
      select 1 from public.age_assurance aa
      where aa.user_id in (old.initiator_id, old.invitee_id) and aa.status <> 'verified'
    ) then raise exception 'Both participants must retain verified age assurance'; end if;
  end if;
  return new;
end;
$$;

alter table public.relationships drop column if exists safety_pause_resume_requested_by;

create or replace function public.activate_relationship_safety_pause(target_relationship_id uuid)
returns text language plpgsql security definer set search_path = ''
as $$
declare rel public.relationships%rowtype;
begin
  select * into rel from public.relationships
  where id = target_relationship_id and auth.uid() in (initiator_id, invitee_id)
  for update;
  if not found then raise exception 'Relationship not found or access denied'; end if;
  if rel.status <> 'active' then raise exception 'Only an active relationship can enter a safety pause'; end if;
  if not (
    (auth.uid() = rel.initiator_id and rel.initiator_relation_role = 'dominant')
    or (auth.uid() = rel.invitee_id and rel.invitee_relation_role = 'dominant')
    or (coalesce(rel.initiator_relation_role, 'undefined') = 'undefined'
        and coalesce(rel.invitee_relation_role, 'undefined') = 'undefined')
  ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may activate a safety pause';
  end if;
  perform pg_catalog.set_config('dominus.safety_pause_rpc', target_relationship_id::text, true);
  update public.relationships set status = 'paused', safety_pause_by = auth.uid()
  where id = target_relationship_id;
  return 'paused';
end;
$$;

create or replace function public.resume_relationship_safety_pause(target_relationship_id uuid)
returns text language plpgsql security definer set search_path = ''
as $$
declare rel public.relationships%rowtype;
begin
  select * into rel from public.relationships
  where id = target_relationship_id and auth.uid() in (initiator_id, invitee_id)
  for update;
  if not found then raise exception 'Relationship not found or access denied'; end if;
  if rel.status <> 'paused' or rel.safety_pause_by is null then
    raise exception 'No active Help safety pause exists for this relationship';
  end if;
  if not (
    (auth.uid() = rel.initiator_id and rel.initiator_relation_role = 'dominant')
    or (auth.uid() = rel.invitee_id and rel.invitee_relation_role = 'dominant')
    or (coalesce(rel.initiator_relation_role, 'undefined') = 'undefined'
        and coalesce(rel.invitee_relation_role, 'undefined') = 'undefined')
  ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may resume a safety pause';
  end if;
  perform pg_catalog.set_config('dominus.safety_pause_rpc', target_relationship_id::text, true);
  update public.relationships set status = 'active', safety_pause_by = null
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
