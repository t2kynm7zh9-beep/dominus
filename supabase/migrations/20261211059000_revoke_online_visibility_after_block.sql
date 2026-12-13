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
