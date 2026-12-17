-- Preserve non-affirmative schedule exits after a durable block.
-- Decline/cancel are terminal safety choices; acceptance and completion remain
-- unavailable once relationship content access has been revoked.

create or replace function public.guard_relationship_blocked_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_relationship_id uuid;
  safe_roulette_termination boolean := false;
  safe_schedule_exit boolean := false;
begin
  if tg_table_name in ('relationship_tasks','relationship_schedule_items','roulette_sessions') then
    target_relationship_id := case when tg_op='DELETE' then old.relationship_id else new.relationship_id end;
  elsif tg_table_name in ('roulette_ready','roulette_responses') then
    select s.relationship_id into target_relationship_id
    from public.roulette_sessions s
    where s.id = case when tg_op='DELETE' then old.session_id else new.session_id end;
  end if;

  if target_relationship_id is null then
    raise exception 'Relationship access is unavailable';
  end if;

  if not public.can_access_relationship_content(target_relationship_id) then
    if tg_table_name = 'roulette_sessions' and tg_op = 'UPDATE' then
      safe_roulette_termination :=
        old.status in ('waiting','revealed','accepted')
        and new.status = case when old.status='accepted' then 'stopped' else 'cancelled' end
        and new.resolved_at is not null
        and (to_jsonb(new) - 'status' - 'resolved_at')
            = (to_jsonb(old) - 'status' - 'resolved_at');
    elsif tg_table_name = 'relationship_schedule_items' and tg_op = 'UPDATE' then
      safe_schedule_exit :=
        (
          old.status = 'pending'
          and new.status = 'declined'
          and auth.uid() is not null
          and new.responded_by = auth.uid()
          and new.responded_at is not null
          and (to_jsonb(new) - 'status' - 'response_note' - 'responded_by' - 'responded_at')
              = (to_jsonb(old) - 'status' - 'response_note' - 'responded_by' - 'responded_at')
        )
        or
        (
          old.status in ('pending','accepted')
          and new.status = 'cancelled'
          and auth.uid() is not null
          and new.cancelled_by = auth.uid()
          and new.cancelled_at is not null
          and (to_jsonb(new) - 'status' - 'cancelled_by' - 'cancelled_at')
              = (to_jsonb(old) - 'status' - 'cancelled_by' - 'cancelled_at')
        );
    end if;

    if not safe_roulette_termination and not safe_schedule_exit then
      raise exception 'Relationship access is unavailable';
    end if;
  end if;

  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;

-- Declining is a refusal, not renewed participation. Keep it available to the
-- invited participant after a block or relationship revocation.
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
       or not public.can_access_relationship_content(item.relationship_id) then
      raise exception 'An active relationship is required';
    end if;
    next_status := 'accepted';
  else
    next_status := 'declined';
  end if;

  update public.relationship_schedule_items
  set status=next_status,
      response_note=nullif(btrim(coalesce(response_note,'')),''),
      responded_by=auth.uid(),
      responded_at=now()
  where id=item.id;
  return next_status;
end;
$$;

-- Cancellation is always a terminal, non-affirmative exit for a participant.
-- It remains available after block/revocation; completion does not.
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

  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;

  update public.relationship_schedule_items
  set status='cancelled',cancelled_by=auth.uid(),cancelled_at=now()
  where id=item.id;
  return 'cancelled';
end;
$$;

revoke all on function public.guard_relationship_blocked_write() from public, anon, authenticated;
revoke all on function public.respond_relationship_schedule_item(uuid,text,text) from public, anon;
revoke all on function public.cancel_relationship_schedule_item(uuid) from public, anon;
grant execute on function public.respond_relationship_schedule_item(uuid,text,text) to authenticated;
grant execute on function public.cancel_relationship_schedule_item(uuid) to authenticated;
