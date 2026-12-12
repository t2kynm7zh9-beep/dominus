-- Preserve permission-request clarification when a relationship returns to the undecided phase.
-- The requester may revise their own pending clarification as a Sub/Slave in an
-- assigned relationship, or as either participant while both roles are undefined.
create or replace function public.revise_relationship_permission_request(
  target_request_id uuid,
  follow_up text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  req public.relationship_permission_requests;
  rel public.relationships;
  my_role text;
  other_role text;
  both_undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if length(btrim(coalesce(follow_up,''))) not between 3 and 1200 then
    raise exception 'A follow-up explanation is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'clarification_requested' or req.requested_by<>auth.uid() then
    raise exception 'This request is not awaiting your clarification';
  end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  both_undecided:=coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined';
  if not (
    (coalesce(my_role,'undefined') in ('sub','slave') and coalesce(other_role,'undefined')='dominant')
    or both_undecided
  ) then
    raise exception 'Only the assigned Sub/Slave or a participant in an undecided relationship can clarify this request';
  end if;
  update public.relationship_permission_requests
    set requester_follow_up=btrim(follow_up),followed_up_at=now(),status='pending'
    where id=req.id;
  return 'pending';
end;
$$;

revoke all on function public.revise_relationship_permission_request(uuid,text) from public,anon;
grant execute on function public.revise_relationship_permission_request(uuid,text) to authenticated;
