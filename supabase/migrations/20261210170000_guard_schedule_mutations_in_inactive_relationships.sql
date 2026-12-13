-- Keep schedule mutations unavailable while a relationship is paused or ended.
-- Historical schedule entries remain readable to both participants.
create or replace function public.cancel_relationship_schedule_item(target_item_id uuid)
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
  if not found or item.status not in ('pending','accepted') then
    raise exception 'This schedule item can no longer be cancelled';
  end if;
  select * into rel from public.relationships
    where id=item.relationship_id for update;
  if not found or rel.status<>'active' then
    raise exception 'An active relationship is required';
  end if;
  if auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Only a relationship participant can cancel this item';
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
  select * into rel from public.relationships
    where id=item.relationship_id for update;
  if not found or rel.status<>'active' then
    raise exception 'An active relationship is required';
  end if;
  if auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Only a relationship participant can complete this item';
  end if;
  update public.relationship_schedule_items set status='completed' where id=item.id;
  return 'completed';
end;
$$;

revoke all on function public.cancel_relationship_schedule_item(uuid) from public,anon;
revoke all on function public.complete_relationship_schedule_item(uuid) from public,anon;
grant execute on function public.cancel_relationship_schedule_item(uuid) to authenticated;
grant execute on function public.complete_relationship_schedule_item(uuid) to authenticated;
