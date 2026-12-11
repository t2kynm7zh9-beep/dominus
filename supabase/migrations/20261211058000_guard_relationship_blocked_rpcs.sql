-- Close SECURITY DEFINER and direct-write gaps left by RLS.
-- The helper is deliberately checked inside RPCs, not only in client policies.

create or replace function public.guard_relationship_blocked_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_relationship_id uuid;
begin
  if tg_table_name in ('relationship_tasks','relationship_schedule_items','roulette_sessions') then
    target_relationship_id := case when tg_op='DELETE' then old.relationship_id else new.relationship_id end;
  elsif tg_table_name in ('roulette_ready','roulette_responses') then
    select s.relationship_id into target_relationship_id
    from public.roulette_sessions s
    where s.id = case when tg_op='DELETE' then old.session_id else new.session_id end;
  end if;

  if target_relationship_id is null
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'Relationship access is unavailable';
  end if;

  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;
revoke all on function public.guard_relationship_blocked_write() from public, anon, authenticated;

drop trigger if exists relationship_tasks_block_access_guard on public.relationship_tasks;
create trigger relationship_tasks_block_access_guard
before insert or update or delete on public.relationship_tasks
for each row execute function public.guard_relationship_blocked_write();

drop trigger if exists relationship_schedule_block_access_guard on public.relationship_schedule_items;
create trigger relationship_schedule_block_access_guard
before insert or update or delete on public.relationship_schedule_items
for each row execute function public.guard_relationship_blocked_write();

drop trigger if exists roulette_sessions_block_access_guard on public.roulette_sessions;
create trigger roulette_sessions_block_access_guard
before insert or update or delete on public.roulette_sessions
for each row execute function public.guard_relationship_blocked_write();

drop trigger if exists roulette_ready_block_access_guard on public.roulette_ready;
create trigger roulette_ready_block_access_guard
before insert or update or delete on public.roulette_ready
for each row execute function public.guard_relationship_blocked_write();

drop trigger if exists roulette_responses_block_access_guard on public.roulette_responses;
create trigger roulette_responses_block_access_guard
before insert or update or delete on public.roulette_responses
for each row execute function public.guard_relationship_blocked_write();

-- Schedule SECURITY DEFINER RPCs: retain their existing validation and add a
-- durable access check after resolving the relationship/item.
create or replace function public.propose_relationship_schedule_item(
  target_relationship_id uuid, chosen_kind text, chosen_title text,
  chosen_details text, chosen_start_at timestamptz,
  chosen_end_at timestamptz default null, chosen_recurrence text default 'none',
  chosen_recurrence_until timestamptz default null
) returns uuid language plpgsql security definer set search_path = '' as $$
declare rel public.relationships; item_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships where id=target_relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'An accessible active relationship is required';
  end if;
  if chosen_kind is null or chosen_kind not in ('appointment','routine')
     or chosen_recurrence is null or chosen_recurrence not in ('none','daily','weekly','monthly') then
    raise exception 'Invalid schedule item type';
  end if;
  if length(btrim(coalesce(chosen_title,''))) not between 3 and 100
     or length(btrim(coalesce(chosen_details,''))) not between 3 and 1200
     or chosen_start_at is null then raise exception 'A title, details and start time are required'; end if;
  if chosen_end_at is not null and chosen_end_at<=chosen_start_at then raise exception 'The end time must be after the start time'; end if;
  if chosen_kind='routine' and chosen_recurrence='none' then raise exception 'A routine must have a repeat frequency'; end if;
  if chosen_recurrence='none' and chosen_recurrence_until is not null then raise exception 'A one-time appointment cannot have a recurrence end date'; end if;
  if chosen_recurrence<>'none' and (chosen_recurrence_until is null or chosen_recurrence_until<chosen_start_at
     or chosen_recurrence_until>chosen_start_at+interval '1 year') then
    raise exception 'A recurring routine needs an end date within one year';
  end if;
  insert into public.relationship_schedule_items(relationship_id,created_by,item_kind,title,details,start_at,end_at,recurrence,recurrence_until)
  values(rel.id,auth.uid(),chosen_kind,btrim(chosen_title),btrim(chosen_details),chosen_start_at,chosen_end_at,chosen_recurrence,chosen_recurrence_until)
  returning id into item_id;
  return item_id;
end; $$;

create or replace function public.respond_relationship_schedule_item(target_item_id uuid, decision text, response_note text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare item public.relationship_schedule_items; rel public.relationships; next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('accept','decline') then raise exception 'Unsupported schedule response'; end if;
  if length(coalesce(response_note,''))>500 then raise exception 'Response note is too long'; end if;
  select * into item from public.relationship_schedule_items where id=target_item_id for update;
  if not found or item.status<>'pending' or item.created_by=auth.uid() then raise exception 'Only the other participant can respond to a pending proposal'; end if;
  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(item.relationship_id) then
    raise exception 'An accessible active relationship is required';
  end if;
  next_status:=case decision when 'accept' then 'accepted' else 'declined' end;
  update public.relationship_schedule_items set status=next_status,response_note=nullif(btrim(coalesce(response_note,'')),''),
    responded_by=auth.uid(),responded_at=now() where id=item.id;
  return next_status;
end; $$;

create or replace function public.cancel_relationship_schedule_item(target_item_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare item public.relationship_schedule_items; rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items where id=target_item_id for update;
  if not found or item.status not in ('pending','accepted') then raise exception 'This schedule item can no longer be cancelled'; end if;
  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(item.relationship_id) then raise exception 'An accessible active relationship is required'; end if;
  update public.relationship_schedule_items set status='cancelled',cancelled_by=auth.uid(),cancelled_at=now() where id=item.id;
  return 'cancelled';
end; $$;

create or replace function public.complete_relationship_schedule_item(target_item_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare item public.relationship_schedule_items; rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items where id=target_item_id for update;
  if not found or item.status<>'accepted' or item.recurrence<>'none' or item.start_at>now()
    then raise exception 'Only an accepted one-time item that has started can be completed'; end if;
  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(item.relationship_id) then raise exception 'An accessible active relationship is required'; end if;
  update public.relationship_schedule_items set status='completed' where id=item.id;
  return 'completed';
end; $$;

-- Roulette private-state getter must not disclose readiness or decisions after block.
create or replace function public.get_my_roulette_state(target_session_id uuid)
returns table(is_ready boolean, my_decision text)
language plpgsql security definer set search_path = '' as $$
declare target_relationship_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select s.relationship_id into target_relationship_id from public.roulette_sessions s
    where s.id=target_session_id;
  if target_relationship_id is null or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  return query select
    exists(select 1 from public.roulette_ready rr where rr.session_id=target_session_id and rr.user_id=auth.uid()),
    (select rp.decision from public.roulette_responses rp where rp.session_id=target_session_id and rp.user_id=auth.uid());
end; $$;

revoke all on function public.propose_relationship_schedule_item(uuid,text,text,text,timestamptz,timestamptz,text,timestamptz) from public,anon;
revoke all on function public.respond_relationship_schedule_item(uuid,text,text) from public,anon;
revoke all on function public.cancel_relationship_schedule_item(uuid) from public,anon;
revoke all on function public.complete_relationship_schedule_item(uuid) from public,anon;
revoke all on function public.get_my_roulette_state(uuid) from public,anon;
grant execute on function public.propose_relationship_schedule_item(uuid,text,text,text,timestamptz,timestamptz,text,timestamptz) to authenticated;
grant execute on function public.respond_relationship_schedule_item(uuid,text,text) to authenticated;
grant execute on function public.cancel_relationship_schedule_item(uuid) to authenticated;
grant execute on function public.complete_relationship_schedule_item(uuid) to authenticated;
grant execute on function public.get_my_roulette_state(uuid) to authenticated;
