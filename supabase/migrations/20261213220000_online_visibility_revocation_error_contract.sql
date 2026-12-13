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
