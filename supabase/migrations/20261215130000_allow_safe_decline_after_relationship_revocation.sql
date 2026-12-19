-- Preserve safe refusal/closure after durable relationship revocation.
-- A block must prevent approvals and further negotiation, but must not trap a
-- participant in a pending proposal they no longer consent to.
create or replace function public.respond_relationship_role_change(
  target_request_id uuid,
  response text
)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  target_relationship_id uuid;
  req public.relationship_role_change_requests;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if response is null or response not in ('approve','decline','cancel') then
    raise exception 'Unsupported response';
  end if;

  -- Keep the established parent-then-child lock order.
  select relationship_id into target_relationship_id
  from public.relationship_role_change_requests
  where id=target_request_id;
  if not found then raise exception 'Role change request is no longer pending'; end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or (response='approve' and not public.can_access_relationship_content(target_relationship_id)) then
    raise exception 'An active relationship is required';
  end if;

  select * into req from public.relationship_role_change_requests
  where id=target_request_id and relationship_id=rel.id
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
$function$;

create or replace function public.respond_relationship_ruleset(
  target_ruleset_id uuid,
  target_response text
)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  ruleset_row public.relationship_rulesets%rowtype;
  relationship_row public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_response is null
     or target_response not in ('accepted','declined','changes_requested') then
    raise exception 'Invalid ruleset response';
  end if;

  select * into ruleset_row
  from public.relationship_rulesets rs
  where rs.id=target_ruleset_id
    and rs.assigned_to=auth.uid()
    and rs.status='proposed'
  for update;

  if not found then raise exception 'Proposed ruleset not found'; end if;

  select * into relationship_row
  from public.relationships r
  where r.id=ruleset_row.relationship_id
  for update;

  if not found
     or relationship_row.status<>'active'
     or auth.uid() not in (relationship_row.initiator_id,relationship_row.invitee_id)
     or (target_response <> 'declined' and (
       not public.can_access_relationship_content(relationship_row.id)
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id)
     )) then
    raise exception 'An active relationship with current age assurance for both participants is required';
  end if;

  update public.relationship_rulesets
  set status=target_response
  where id=target_ruleset_id;

  return target_response;
end;
$function$;

revoke all on function public.respond_relationship_role_change(uuid,text) from public,anon;
grant execute on function public.respond_relationship_role_change(uuid,text) to authenticated;
revoke all on function public.respond_relationship_ruleset(uuid,text) from public,anon;
grant execute on function public.respond_relationship_ruleset(uuid,text) to authenticated;
