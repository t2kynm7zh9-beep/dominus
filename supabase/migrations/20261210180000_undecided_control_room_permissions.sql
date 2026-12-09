-- Undecided participants have the same Top-level decision rights in the control room.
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
  if length(coalesce(response_note,''))>500
     or (decision='clarification' and length(btrim(coalesce(response_note,'')))<3) then
    raise exception 'A short clarification note is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'pending' then
    raise exception 'Permission request is no longer pending';
  end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or req.requested_by not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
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
    set status=next_status,response_note=nullif(btrim(coalesce(response_note,'')),''),
        responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  return next_status;
end;
$$;
revoke all on function public.respond_relationship_permission(uuid,text,text) from public,anon;
grant execute on function public.respond_relationship_permission(uuid,text,text) to authenticated;
