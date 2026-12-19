-- Keep role-change approval on the same relationship-first lock order
-- used by permission requests and role-change proposal creation. This avoids
-- a request-row/relationship-row deadlock during concurrent actions.
create or replace function public.respond_relationship_role_change(
  target_request_id uuid,
  response text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_relationship_id uuid;
  req public.relationship_role_change_requests;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if response not in ('approve','decline','cancel') then
    raise exception 'Unsupported response';
  end if;

  -- Read the parent identifier without taking the request lock. All writers
  -- then lock the relationship first, followed by the request row.
  select relationship_id into target_relationship_id
  from public.relationship_role_change_requests
  where id=target_request_id;
  if not found then raise exception 'Role change request is no longer pending'; end if;

  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;

  select * into req from public.relationship_role_change_requests
    where id=target_request_id
      and relationship_id=rel.id
    for update;
  if not found or req.status <> 'pending' then
    raise exception 'Role change request is no longer pending';
  end if;

  if response='cancel' then
    if auth.uid()<>req.requested_by then raise exception 'Only the requester can cancel'; end if;
    update public.relationship_role_change_requests
      set status='cancelled',responded_by=auth.uid(),responded_at=now()
      where id=req.id;
    return 'cancelled';
  end if;
  if auth.uid()=req.requested_by then
    raise exception 'The other participant must respond';
  end if;
  if response='decline' then
    update public.relationship_role_change_requests
      set status='declined',responded_by=auth.uid(),responded_at=now()
      where id=req.id;
    return 'declined';
  end if;

  update public.relationship_role_change_requests
    set status='approved',responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  update public.relationships
    set initiator_relation_role=req.requested_initiator_role,
        invitee_relation_role=req.requested_invitee_role
    where id=rel.id;

  -- Open permission requests belong to the previous role pairing.
  update public.relationship_permission_requests
    set status='superseded',
        responded_at=now(),
        response_note='Lukket automatisk, fordi rollefordelingen blev ændret.'
    where relationship_id=rel.id
      and status in ('pending','clarification_requested');

  update public.relationship_role_change_requests
    set applied_at=now()
    where id=req.id;
  return 'approved';
end;
$$;

revoke all on function public.respond_relationship_role_change(uuid,text) from public,anon;
grant execute on function public.respond_relationship_role_change(uuid,text) to authenticated;
