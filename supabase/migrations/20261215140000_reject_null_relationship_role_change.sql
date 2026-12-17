-- Reject NULL role choices before constructing a role-change proposal.
-- SQL three-valued logic makes "NULL NOT IN (...)" evaluate to NULL, not TRUE.
CREATE OR REPLACE FUNCTION public.request_relationship_role_change(target_relationship_id uuid, chosen_my_role text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships;
  my_is_initiator boolean;
  next_initiator_role text;
  next_invitee_role text;
  new_request_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'An active relationship is required';
  end if;
  if chosen_my_role is null
     or chosen_my_role not in ('dominant','sub','slave','undefined') then
    raise exception 'Invalid role selection';
  end if;
  my_is_initiator := auth.uid()=rel.initiator_id;
  if chosen_my_role='undefined' then
    next_initiator_role := 'undefined';
    next_invitee_role := 'undefined';
  elsif chosen_my_role='dominant' then
    next_initiator_role := case when my_is_initiator then 'dominant' else 'slave' end;
    next_invitee_role := case when my_is_initiator then 'slave' else 'dominant' end;
  else
    next_initiator_role := case when my_is_initiator then chosen_my_role else 'dominant' end;
    next_invitee_role := case when my_is_initiator then 'dominant' else chosen_my_role end;
  end if;
  if next_initiator_role=coalesce(rel.initiator_relation_role,'undefined')
     and next_invitee_role=coalesce(rel.invitee_relation_role,'undefined') then
    raise exception 'The requested role pairing is already active';
  end if;
  if exists (select 1 from public.relationship_role_change_requests
    where relationship_id=rel.id and status='pending') then
    raise exception 'A role change request is already pending';
  end if;
  insert into public.relationship_role_change_requests(
    relationship_id,requested_by,requested_initiator_role,requested_invitee_role
  ) values (rel.id,auth.uid(),next_initiator_role,next_invitee_role)
  returning id into new_request_id;
  return new_request_id;
end;
$function$;


-- Do not create relationship notifications after durable access revocation.
-- Safe decline/cancel remains available, but must not reopen contact through
-- a notification side effect.
CREATE OR REPLACE FUNCTION public.notify_role_change_request()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  recipient uuid;
begin
  if tg_op='INSERT' and new.status='pending' then
    select case when new.requested_by=r.initiator_id then r.invitee_id else r.initiator_id end
      into recipient
    from public.relationships r where r.id=new.relationship_id;
    if public.can_access_relationship_content(new.relationship_id) then
      perform public.enqueue_notification(
        recipient,new.requested_by,new.relationship_id,null,'role_change',
        'Rolleforslag afventer dig',
        'Den anden part foreslår en ny rollefordeling. Intet ændres, før du godkender.',
        'dynamic','relationship_role_change_requests',new.id,'role-change:'||new.id::text
      );
    end if;
  elsif tg_op='UPDATE' and old.status='pending' and new.status in ('approved','declined') then
    if public.can_access_relationship_content(new.relationship_id) then
      perform public.enqueue_notification(
        new.requested_by,new.responded_by,new.relationship_id,null,'role_change_response',
        case when new.status='approved' then 'Rolleforslaget er godkendt' else 'Rolleforslaget er afslået' end,
        case when new.status='approved'
          then 'Den anden part har godkendt den nye rollefordeling.'
          else 'Den anden part har afslået rolleforslaget. Den nuværende rollefordeling er uændret.' end,
        'dynamic','relationship_role_change_requests',new.id,
        'role-change-response:'||new.id::text||':'||new.status
      );
    end if;
  end if;
  return new;
end;
$function$;
