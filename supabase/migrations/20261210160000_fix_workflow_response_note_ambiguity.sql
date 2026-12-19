-- Resolve PL/pgSQL parameter/column ambiguity in workflow response RPCs.
-- Positional argument references keep the public RPC signatures stable.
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
  if coalesce(my_role,'undefined')<>'dominant'
     or coalesce(other_role,'undefined') not in ('sub','slave')
     or auth.uid()=req.requested_by then
    raise exception 'Only the assigned Top can decide this request';
  end if;
  next_status:=case decision
    when 'approve' then 'approved'
    when 'decline' then 'declined'
    else 'clarification_requested' end;
  update public.relationship_permission_requests
    set status=next_status,response_note=nullif(btrim(coalesce($3,'')),''),
        responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  return next_status;
end;
$$;

create or replace function public.respond_relationship_schedule_item(
  target_item_id uuid,
  decision text,
  response_note text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
  next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('accept','decline') then
    raise exception 'Unsupported schedule response';
  end if;
  if length(coalesce($3,''))>500 then raise exception 'Response note is too long'; end if;
  select * into item from public.relationship_schedule_items
    where id=target_item_id for update;
  if not found or item.status<>'pending' or item.created_by=auth.uid() then
    raise exception 'Only the other participant can respond to a pending proposal';
  end if;
  select * into rel from public.relationships
    where id=item.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  next_status:=case decision when 'accept' then 'accepted' else 'declined' end;
  update public.relationship_schedule_items
    set status=next_status,response_note=nullif(btrim(coalesce($3,'')),''),
        responded_by=auth.uid(),responded_at=now()
    where id=item.id;
  return next_status;
end;
$$;
