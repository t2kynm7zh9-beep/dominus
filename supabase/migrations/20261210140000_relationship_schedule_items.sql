-- Shared calendar proposals and recurring relationship routines.
create table if not exists public.relationship_schedule_items (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  created_by uuid not null references auth.users(id) on delete cascade,
  item_kind text not null check (item_kind in ('appointment','routine')),
  title text not null check (length(btrim(title)) between 3 and 100),
  details text not null check (length(btrim(details)) between 3 and 1200),
  start_at timestamptz not null,
  end_at timestamptz,
  recurrence text not null default 'none' check (recurrence in ('none','daily','weekly','monthly')),
  recurrence_until timestamptz,
  status text not null default 'pending'
    check (status in ('pending','accepted','declined','cancelled','completed')),
  response_note text,
  responded_by uuid references auth.users(id) on delete set null,
  responded_at timestamptz,
  cancelled_by uuid references auth.users(id) on delete set null,
  cancelled_at timestamptz,
  created_at timestamptz not null default now(),
  constraint relationship_schedule_time_order check (end_at is null or end_at>start_at),
  constraint relationship_schedule_recurrence_window check (
    (recurrence='none' and recurrence_until is null)
    or (recurrence<>'none' and recurrence_until is not null and recurrence_until>=start_at)
  ),
  constraint relationship_schedule_routine_repeats check (
    item_kind<>'routine' or recurrence<>'none'
  ),
  constraint relationship_schedule_response_note_length check (response_note is null or length(response_note)<=500)
);

create index if not exists relationship_schedule_items_room_start_idx
  on public.relationship_schedule_items(relationship_id,start_at asc);
create index if not exists relationship_schedule_items_room_created_idx
  on public.relationship_schedule_items(relationship_id,created_at desc);

alter table public.relationship_schedule_items enable row level security;
drop policy if exists relationship_schedule_items_participant_read
  on public.relationship_schedule_items;
create policy relationship_schedule_items_participant_read
  on public.relationship_schedule_items
  for select to authenticated
  using (exists (
    select 1 from public.relationships r
    where r.id=relationship_id
      and (select auth.uid()) in (r.initiator_id,r.invitee_id)
  ));
revoke all on public.relationship_schedule_items from public,anon,authenticated;
grant select on public.relationship_schedule_items to authenticated;

create or replace function public.propose_relationship_schedule_item(
  target_relationship_id uuid,
  chosen_kind text,
  chosen_title text,
  chosen_details text,
  chosen_start_at timestamptz,
  chosen_end_at timestamptz default null,
  chosen_recurrence text default 'none',
  chosen_recurrence_until timestamptz default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
  item_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if chosen_kind is null or chosen_kind not in ('appointment','routine')
     or chosen_recurrence is null or chosen_recurrence not in ('none','daily','weekly','monthly') then
    raise exception 'Invalid schedule item type';
  end if;
  if length(btrim(coalesce(chosen_title,''))) not between 3 and 100
     or length(btrim(coalesce(chosen_details,''))) not between 3 and 1200
     or chosen_start_at is null then
    raise exception 'A title, details and start time are required';
  end if;
  if chosen_end_at is not null and chosen_end_at<=chosen_start_at then
    raise exception 'The end time must be after the start time';
  end if;
  if chosen_kind='routine' and chosen_recurrence='none' then
    raise exception 'A routine must have a repeat frequency';
  end if;
  if chosen_recurrence='none' and chosen_recurrence_until is not null then
    raise exception 'A one-time appointment cannot have a recurrence end date';
  end if;
  if chosen_recurrence<>'none' and (
    chosen_recurrence_until is null
    or chosen_recurrence_until<chosen_start_at
    or chosen_recurrence_until>chosen_start_at+interval '1 year'
  ) then
    raise exception 'A recurring routine needs an end date within one year';
  end if;
  insert into public.relationship_schedule_items(
    relationship_id,created_by,item_kind,title,details,start_at,end_at,recurrence,recurrence_until
  ) values (
    rel.id,auth.uid(),chosen_kind,btrim(chosen_title),btrim(chosen_details),
    chosen_start_at,chosen_end_at,chosen_recurrence,chosen_recurrence_until
  ) returning id into item_id;
  return item_id;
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
  if decision is null or decision not in ('accept','decline') then raise exception 'Unsupported schedule response'; end if;
  if length(coalesce(response_note,''))>500 then raise exception 'Response note is too long'; end if;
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
    set status=next_status,response_note=nullif(btrim(coalesce(response_note,'')),''),
        responded_by=auth.uid(),responded_at=now()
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
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into item from public.relationship_schedule_items
    where id=target_item_id for update;
  if not found or item.status not in ('pending','accepted') then
    raise exception 'This schedule item can no longer be cancelled';
  end if;
  select * into rel from public.relationships
    where id=item.relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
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
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Only a relationship participant can complete this item';
  end if;
  update public.relationship_schedule_items set status='completed' where id=item.id;
  return 'completed';
end;
$$;

revoke all on function public.propose_relationship_schedule_item(uuid,text,text,text,timestamptz,timestamptz,text,timestamptz) from public,anon;
revoke all on function public.respond_relationship_schedule_item(uuid,text,text) from public,anon;
revoke all on function public.cancel_relationship_schedule_item(uuid) from public,anon;
revoke all on function public.complete_relationship_schedule_item(uuid) from public,anon;
grant execute on function public.propose_relationship_schedule_item(uuid,text,text,text,timestamptz,timestamptz,text,timestamptz) to authenticated;
grant execute on function public.respond_relationship_schedule_item(uuid,text,text) to authenticated;
grant execute on function public.cancel_relationship_schedule_item(uuid) to authenticated;
grant execute on function public.complete_relationship_schedule_item(uuid) to authenticated;

alter publication supabase_realtime add table public.relationship_schedule_items;
