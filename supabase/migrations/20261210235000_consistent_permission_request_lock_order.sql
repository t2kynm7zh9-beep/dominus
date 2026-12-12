-- Keep permission-request and role-change transactions on one lock order.
-- Role changes lock the relationship before superseding its open requests. Permission
-- decisions and clarification updates must do the same to avoid a relationship/request
-- row deadlock when both actions happen at nearly the same time.
create or replace function public.respond_relationship_permission(
  target_request_id uuid,
  decision text,
  response_note text default null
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
  next_status text;
  both_undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('approve','decline','clarification') then
    raise exception 'Unsupported permission decision';
  end if;
  if length(coalesce($3,''))>500
     or (decision='clarification' and length(btrim(coalesce($3,'')))<3) then
    raise exception 'A short clarification note is required';
  end if;

  select * into req from public.relationship_permission_requests
    where id=target_request_id;
  if not found then raise exception 'Permission request is no longer pending'; end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or req.requested_by not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'pending' or req.relationship_id<>rel.id then
    raise exception 'Permission request is no longer pending';
  end if;

  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  both_undecided:=coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined';
  if not (
      (coalesce(my_role,'undefined')='dominant' and coalesce(other_role,'undefined') in ('sub','slave'))
      or both_undecided
    ) or auth.uid()=req.requested_by then
    raise exception 'Only the assigned Top or an undecided participant can decide this request';
  end if;
  next_status:=case decision
    when 'approve' then 'approved'
    when 'decline' then 'declined'
    else 'clarification_requested' end;
  update public.relationship_permission_requests
    set status=next_status,response_note=nullif(btrim(coalesce($3,'')), ''),
        responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  return next_status;
end;
$$;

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
  if length(btrim(coalesce($2,''))) not between 3 and 1200 then
    raise exception 'A follow-up explanation is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id;
  if not found then raise exception 'This request is not awaiting your clarification'; end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'clarification_requested'
     or req.requested_by<>auth.uid() or req.relationship_id<>rel.id then
    raise exception 'This request is not awaiting your clarification';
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
    set requester_follow_up=btrim($2),followed_up_at=now(),status='pending'
    where id=req.id;
  return 'pending';
end;
$$;

revoke all on function public.respond_relationship_permission(uuid,text,text) from public,anon;
revoke all on function public.revise_relationship_permission_request(uuid,text) from public,anon;
grant execute on function public.respond_relationship_permission(uuid,text,text) to authenticated;
grant execute on function public.revise_relationship_permission_request(uuid,text) to authenticated;
