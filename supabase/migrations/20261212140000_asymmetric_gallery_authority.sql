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
