-- Close open permission requests when a mutually approved role change is applied.
-- Requests are role-contextual: carrying them across a role transition could leave
-- a request actionable by the wrong participant or strand it without an authorized decider.
alter table public.relationship_permission_requests
  drop constraint if exists relationship_permission_requests_status_check;
alter table public.relationship_permission_requests
  add constraint relationship_permission_requests_status_check check (
    status in ('pending','approved','declined','clarification_requested','withdrawn','superseded')
  );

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
  req public.relationship_role_change_requests;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if response not in ('approve','decline','cancel') then
    raise exception 'Unsupported response';
  end if;
  select * into req from public.relationship_role_change_requests
    where id=target_request_id for update;
  if not found or req.status <> 'pending' then
    raise exception 'Role change request is no longer pending';
  end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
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
