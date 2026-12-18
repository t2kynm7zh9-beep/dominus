-- Tighten schedule actions after pause/revocation and re-check age at acceptance.
create or replace function public.respond_relationship_schedule_item(
  target_item_id uuid, decision text, response_note text default null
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
  if length(coalesce(response_note,''))>500 then
    raise exception 'Response note is too long';
  end if;

  select * into item from public.relationship_schedule_items
  where id=target_item_id for update;
  if not found or item.status<>'pending' or item.created_by=auth.uid() then
    raise exception 'Only the other participant can respond to a pending proposal';
  end if;

  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;

  if decision='accept' then
    if rel.status<>'active'
       or not public.can_access_relationship_content(item.relationship_id)
       or not public.is_age_verified(rel.initiator_id)
       or not public.is_age_verified(rel.invitee_id) then
      raise exception 'Both verified adults must remain in an active relationship';
    end if;
    next_status := 'accepted';
  else
    next_status := 'declined';
  end if;

  update public.relationship_schedule_items
  set status=next_status,
      response_note=nullif(btrim(coalesce($3,'')),''),
      responded_by=auth.uid(),
      responded_at=now()
  where id=item.id;
  return next_status;
end;
$$;

create or replace function public.cancel_relationship_schedule_item(target_item_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
  content_access boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items
  where id=target_item_id for update;
  if not found or item.status not in ('pending','accepted') then
    raise exception 'This schedule item can no longer be cancelled';
  end if;

  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Only a relationship participant can cancel this item';
  end if;

  content_access := public.can_access_relationship_content(item.relationship_id);
  if rel.status<>'active' and content_access then
    raise exception 'An active relationship is required';
  end if;

  update public.relationship_schedule_items
  set status='cancelled',cancelled_by=auth.uid(),cancelled_at=now()
  where id=item.id;
  return 'cancelled';
end;
$$;

create or replace function public.complete_relationship_schedule_item(target_item_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  item public.relationship_schedule_items;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items
  where id=target_item_id for update;
  if not found or item.status<>'accepted' or item.recurrence<>'none'
     or item.start_at>now() then
    raise exception 'Only an accepted one-time item that has started can be completed';
  end if;

  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(item.relationship_id)
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;

  update public.relationship_schedule_items set status='completed' where id=item.id;
  return 'completed';
end;
$$;

revoke all on function public.respond_relationship_schedule_item(uuid,text,text) from public,anon;
revoke all on function public.cancel_relationship_schedule_item(uuid) from public,anon;
revoke all on function public.complete_relationship_schedule_item(uuid) from public,anon;
grant execute on function public.respond_relationship_schedule_item(uuid,text,text) to authenticated;
grant execute on function public.cancel_relationship_schedule_item(uuid) to authenticated;
grant execute on function public.complete_relationship_schedule_item(uuid) to authenticated;
