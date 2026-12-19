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
