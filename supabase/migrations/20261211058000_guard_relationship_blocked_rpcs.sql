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
before insert or update on public.relationship_tasks
for each row execute function public.guard_relationship_blocked_write();

drop trigger if exists relationship_schedule_block_access_guard on public.relationship_schedule_items;
create trigger relationship_schedule_block_access_guard
before insert or update on public.relationship_schedule_items
for each row execute function public.guard_relationship_blocked_write();

drop trigger if exists roulette_sessions_block_access_guard on public.roulette_sessions;
create trigger roulette_sessions_block_access_guard
before insert or update on public.roulette_sessions
for each row execute function public.guard_relationship_blocked_write();

drop trigger if exists roulette_ready_block_access_guard on public.roulette_ready;
create trigger roulette_ready_block_access_guard
before insert or update on public.roulette_ready
for each row execute function public.guard_relationship_blocked_write();

drop trigger if exists roulette_responses_block_access_guard on public.roulette_responses;
create trigger roulette_responses_block_access_guard
before insert or update on public.roulette_responses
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
    raise exception 'An active relationship is required';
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
  if length(coalesce($3,''))>500 then raise exception 'Response note is too long'; end if;
  select * into item from public.relationship_schedule_items where id=target_item_id for update;
  if not found or item.status<>'pending' or item.created_by=auth.uid() then raise exception 'Only the other participant can respond to a pending proposal'; end if;
  select * into rel from public.relationships where id=item.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(item.relationship_id) then
    raise exception 'An active relationship is required';
  end if;
  next_status:=case decision when 'accept' then 'accepted' else 'declined' end;
  update public.relationship_schedule_items set status=next_status,response_note=nullif(btrim(coalesce($3,'')),''),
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
     or not public.can_access_relationship_content(item.relationship_id) then raise exception 'An active relationship is required'; end if;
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
     or not public.can_access_relationship_content(item.relationship_id) then raise exception 'An active relationship is required'; end if;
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


-- Explicitly guard all callable Roulette read/action RPCs against durable block revocation.
create or replace function public.mark_roulette_ready(target_session_id uuid)
returns table(session_status text, activity_title text, activity_description text, activity_duration integer, activity_intensity text, activity_mode text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  ready_count integer;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id = target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_access_relationship_content(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  select * into relationship_row from public.relationships r
  where r.id = session_row.relationship_id for update;
  if not found or relationship_row.status <> 'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  if session_row.status <> 'waiting' then
    return query select session_row.status,
      case when session_row.status in ('revealed','accepted','declined') then session_row.title else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.description else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.duration_minutes else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.intensity else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.mode else null end;
    return;
  end if;
  insert into public.roulette_ready(session_id,user_id)
  values(target_session_id,auth.uid()) on conflict do nothing;
  select count(*) into ready_count from public.roulette_ready rr where rr.session_id = target_session_id;
  if ready_count = 2 then
    select * into chosen from public.roulette_activity_pool p
    where p.category = session_row.category and p.active = true
    order by random() limit 1;
    if not found then raise exception 'No active roulette activities in this category'; end if;
    update public.roulette_sessions s set
      status='revealed',activity_id=chosen.id,title=chosen.title,description=chosen.description,
      duration_minutes=chosen.duration_minutes,intensity=chosen.intensity,mode=chosen.mode,
      revealed_at=now()
    where s.id=target_session_id returning * into session_row;
  end if;
  return query select session_row.status,
    case when session_row.status='revealed' then session_row.title else null end,
    case when session_row.status='revealed' then session_row.description else null end,
    case when session_row.status='revealed' then session_row.duration_minutes else null end,
    case when session_row.status='revealed' then session_row.intensity else null end,
    case when session_row.status='revealed' then session_row.mode else null end;
end;
$$;

create or replace function public.respond_roulette(target_session_id uuid, target_decision text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  accepted_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid response'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_access_relationship_content(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if session_row.status <> 'revealed' then raise exception 'Roulette result is not awaiting a response'; end if;
  if target_decision = 'accepted' then
    select * into relationship_row from public.relationships r
    where r.id = session_row.relationship_id for update;
    if not found or relationship_row.status <> 'active'
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id) then
      raise exception 'Both verified adults must remain in an active relationship';
    end if;
  end if;
  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision);
  if target_decision='declined' then
    update public.roulette_sessions set status='declined',resolved_at=now() where id=target_session_id;
    return 'declined';
  end if;
  select count(*) into accepted_count from public.roulette_responses rr
  where rr.session_id=target_session_id and rr.decision='accepted';
  if accepted_count=2 then
    update public.roulette_sessions set status='accepted',resolved_at=now() where id=target_session_id;
    return 'accepted';
  end if;
  return 'awaiting_other';
end;
$$;

create or replace function public.cancel_roulette_session(target_session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_access_relationship_content(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if session_row.status not in ('waiting','revealed') then return false; end if;
  update public.roulette_sessions set status='cancelled',resolved_at=now() where id=target_session_id;
  return true;
end;
$$;

create or replace function public.create_dominant_roulette_session(
  target_relationship_id uuid,
  target_category text,
  target_mode text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  caller_relation_role text;
  other_relation_role text;
  undecided boolean;
  chosen public.roulette_activity_pool%rowtype;
  new_session_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise')
     or target_mode not in ('remote','in_person') then
    raise exception 'Invalid Roulette category or context';
  end if;

  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;

  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  if not exists (
    select 1 from public.chat_conversations c
    where c.relationship_id=target_relationship_id
      and c.status='active'
      and auth.uid() in (c.requester_id,c.recipient_id)
  ) then
    raise exception 'Open the active relationship chat before using Roulette';
  end if;

  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  other_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.invitee_relation_role,'undefined')
    else coalesce(rel.initiator_relation_role,'undefined') end;
  undecided := coalesce(rel.initiator_relation_role,'undefined') = 'undefined'
    and coalesce(rel.invitee_relation_role,'undefined') = 'undefined';

  if not (undecided or (caller_relation_role = 'dominant'
      and other_relation_role in ('sub','slave'))) then
    raise exception 'Roulette is available to both participants while undecided, or to the assigned Top';
  end if;

  select * into chosen from public.roulette_activity_pool p
  where p.category = target_category and p.active = true
    and p.mode in (target_mode,'hybrid')
  order by random() limit 1;
  if not found then
    raise exception 'No Roulette activities available for this category and context';
  end if;

  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,
    duration_minutes,intensity,mode,completion_criteria,revealed_at,resolved_at,
    interaction_mode,display_mode,delivery_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,
    chosen.title,chosen.description,chosen.duration_minutes,chosen.intensity,
    chosen.mode,chosen.completion_criteria,now(),null,target_mode,'shared','local'
  ) returning id into new_session_id;

  return new_session_id;
end;
$$;


-- Gallery sharing is relationship content: block revocation must survive unblock.
create or replace function public.can_view_private_gallery(p_owner_id uuid,p_relationship_id uuid)
returns boolean language plpgsql stable security definer set search_path = ''
as $$
declare rel public.relationships; viewer uuid := (select auth.uid()); owner_role text; viewer_role text;
begin
  if viewer is null then return false; end if;
  if viewer=p_owner_id then return true; end if;
  if not public.can_access_relationship_content(p_relationship_id) then return false; end if;
  if p_relationship_id is null then return false; end if;
  if not public.is_age_verified(viewer) or not public.is_age_verified(p_owner_id) then return false; end if;
  if exists (select 1 from public.blocks b where
    (b.blocker_id=viewer and b.blocked_id=p_owner_id)
    or (b.blocker_id=p_owner_id and b.blocked_id=viewer)) then return false; end if;
  select * into rel from public.relationships r
   where r.id=p_relationship_id and r.status='active'
     and viewer in (r.initiator_id,r.invitee_id)
     and p_owner_id in (r.initiator_id,r.invitee_id);
  if not found then return false; end if;
  owner_role := case when p_owner_id=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  viewer_role := case when viewer=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  if owner_role in ('sub','slave') and viewer_role in ('dominant','undefined') then
    return coalesce((select gp.enabled from public.relationship_gallery_permissions gp
      where gp.relationship_id=rel.id and gp.owner_id=p_owner_id and gp.viewer_id=viewer),true);
  end if;
  return exists (
    select 1 from public.relationship_gallery_permissions gp
    where gp.relationship_id=rel.id and gp.owner_id=p_owner_id
      and gp.viewer_id=viewer and gp.enabled=true
  );
end;
$$;

create or replace function public.set_relationship_gallery_access(p_relationship_id uuid,p_enabled boolean)
returns boolean language plpgsql security definer set search_path = ''
as $$
declare rel public.relationships; other_user uuid; my_role text;
begin
  if (select auth.uid()) is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships r
   where r.id=p_relationship_id and r.status='active'
     and (select auth.uid()) in (r.initiator_id,r.invitee_id)
     and public.can_access_relationship_content(p_relationship_id) for update;
  if not found then raise exception 'Active relationship required'; end if;
  other_user := case when (select auth.uid())=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  my_role := case when (select auth.uid())=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  if my_role not in ('dominant','undefined','sub','slave') then
    raise exception 'A valid relationship role is required';
  end if;
  insert into public.relationship_gallery_permissions(relationship_id,owner_id,viewer_id,enabled,updated_at)
  values(p_relationship_id,(select auth.uid()),other_user,p_enabled,now())
  on conflict (relationship_id,owner_id,viewer_id) do update
    set enabled=excluded.enabled,updated_at=now();
  return true;
end;
$$;


-- Final Roulette definitions retain all existing role/delivery/privacy constraints;
-- can_manage_roulette_relationship additionally denies durable block revocations.
create or replace function public.can_manage_roulette_relationship(target_relationship_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.relationships r
    where r.id=target_relationship_id
      and public.can_access_relationship_content(target_relationship_id)
      and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and (
        (coalesce(r.initiator_relation_role,'undefined')='undefined'
          and coalesce(r.invitee_relation_role,'undefined')='undefined')
        or (r.initiator_id=auth.uid()
          and coalesce(r.initiator_relation_role,'undefined')='dominant'
          and coalesce(r.invitee_relation_role,'undefined') in ('sub','slave'))
        or (r.invitee_id=auth.uid()
          and coalesce(r.invitee_relation_role,'undefined')='dominant'
          and coalesce(r.initiator_relation_role,'undefined') in ('sub','slave'))
      )
  );
$$;

create or replace function public.get_my_roulette_state(target_session_id uuid)
returns table(is_ready boolean,my_decision text)
language plpgsql
security definer
set search_path = ''
as $$
declare s public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id for share;
  if not found or not public.is_relationship_participant(s.relationship_id)
     or (s.delivery_mode='local' and s.created_by<>auth.uid())
     or (s.display_mode='top_only' and s.created_by<>auth.uid())
     or not public.can_manage_roulette_relationship(s.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  return query select
    exists(select 1 from public.roulette_ready rr where rr.session_id=target_session_id and rr.user_id=auth.uid()),
    (select rp.decision from public.roulette_responses rp where rp.session_id=target_session_id and rp.user_id=auth.uid());
end;
$$;

create or replace function public.cancel_roulette_session(target_session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare s public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or not public.is_relationship_participant(s.relationship_id)
     or (s.delivery_mode='local' and s.created_by<>auth.uid())
     or (s.display_mode='top_only' and s.created_by<>auth.uid())
     or not public.can_manage_roulette_relationship(s.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if s.status not in ('waiting','revealed') then return false; end if;
  update public.roulette_sessions set status='cancelled',resolved_at=now() where id=target_session_id;
  return true;
end;
$$;

create or replace function public.mark_roulette_ready(target_session_id uuid)
returns table(session_status text,activity_title text,activity_description text,activity_duration integer,activity_intensity text,activity_mode text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  ready_count integer;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or session_row.display_mode<>'shared' or session_row.delivery_mode<>'chat'
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
  end if;
  select * into relationship_row from public.relationships r
  where r.id=session_row.relationship_id for update;
  if not found or relationship_row.status<>'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  if session_row.status<>'waiting' then
    return query select session_row.status,
      case when session_row.status in ('revealed','accepted','declined') then session_row.title else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.description else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.duration_minutes else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.intensity else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.mode else null end;
    return;
  end if;
  insert into public.roulette_ready(session_id,user_id)
  values(target_session_id,auth.uid()) on conflict do nothing;
  select count(*) into ready_count from public.roulette_ready rr where rr.session_id=target_session_id;
  if ready_count=2 then
    select * into chosen from public.roulette_activity_pool p
    where p.category=session_row.category and p.active=true
      and p.mode in (session_row.interaction_mode,'hybrid')
    order by random() limit 1;
    if not found then raise exception 'No active Roulette activities for this category and context'; end if;
    update public.roulette_sessions s set
      status='revealed',activity_id=chosen.id,title=chosen.title,description=chosen.description,
      duration_minutes=chosen.duration_minutes,intensity=chosen.intensity,mode=chosen.mode,
      completion_criteria=chosen.completion_criteria,revealed_at=now()
    where s.id=target_session_id returning * into session_row;
  end if;
  return query select session_row.status,
    case when session_row.status='revealed' then session_row.title else null end,
    case when session_row.status='revealed' then session_row.description else null end,
    case when session_row.status='revealed' then session_row.duration_minutes else null end,
    case when session_row.status='revealed' then session_row.intensity else null end,
    case when session_row.status='revealed' then session_row.mode else null end;
end;
$$;

create or replace function public.respond_roulette(target_session_id uuid,target_decision text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  accepted_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid response'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or session_row.display_mode<>'shared'
     or session_row.delivery_mode<>'chat'
     or not public.is_relationship_participant(session_row.relationship_id)
     or not public.can_manage_roulette_relationship(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
  end if;
  if session_row.status<>'revealed' then raise exception 'Roulette result is not awaiting a response'; end if;
  select * into relationship_row from public.relationships r
  where r.id=session_row.relationship_id for update;
  if not found or relationship_row.status<>'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision);
  if target_decision='declined' then
    update public.roulette_sessions set status='declined',resolved_at=now() where id=target_session_id;
    return 'declined';
  end if;
  select count(*) into accepted_count from public.roulette_responses rr
  where rr.session_id=target_session_id and rr.decision='accepted';
  if accepted_count=2 then
    update public.roulette_sessions set status='accepted',resolved_at=now() where id=target_session_id;
    return 'accepted';
  end if;
  return 'awaiting_other';
end;
$$;

create or replace function public.create_dominant_roulette_session(
  target_relationship_id uuid,
  target_category text,
  target_mode text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  caller_relation_role text;
  other_relation_role text;
  undecided boolean;
  chosen public.roulette_activity_pool%rowtype;
  new_session_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise')
     or target_mode not in ('remote','in_person') then
    raise exception 'Invalid Roulette category or context';
  end if;

  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;

  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  if not exists (
    select 1 from public.chat_conversations c
    where c.relationship_id=target_relationship_id
      and c.status='active'
      and auth.uid() in (c.requester_id,c.recipient_id)
  ) then
    raise exception 'Open the active relationship chat before using Roulette';
  end if;

  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  other_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.invitee_relation_role,'undefined')
    else coalesce(rel.initiator_relation_role,'undefined') end;
  undecided := coalesce(rel.initiator_relation_role,'undefined') = 'undefined'
    and coalesce(rel.invitee_relation_role,'undefined') = 'undefined';

  if not (undecided or (caller_relation_role = 'dominant'
      and other_relation_role in ('sub','slave'))) then
    raise exception 'Roulette is available to both participants while undecided, or to the assigned Top';
  end if;

  select * into chosen from public.roulette_activity_pool p
  where p.category = target_category and p.active = true
    and p.mode in (target_mode,'hybrid')
  order by random() limit 1;
  if not found then
    raise exception 'No Roulette activities available for this category and context';
  end if;

  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,
    duration_minutes,intensity,mode,completion_criteria,revealed_at,resolved_at,
    interaction_mode,display_mode,delivery_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,
    chosen.title,chosen.description,chosen.duration_minutes,chosen.intensity,
    chosen.mode,chosen.completion_criteria,now(),null,target_mode,'shared','local'
  ) returning id into new_session_id;

  return new_session_id;
end;
$$;


-- Keep point-action gallery locks intact while applying durable block revocation.
create or replace function public.can_view_private_gallery(p_owner_id uuid,p_relationship_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  viewer uuid:=(select auth.uid());
  owner_role text;
  viewer_role text;
begin
  if viewer is null then return false; end if;
  if viewer=p_owner_id then return true; end if;
  if not public.can_access_relationship_content(p_relationship_id) then return false; end if;
  if p_relationship_id is null or not public.is_age_verified(viewer) or not public.is_age_verified(p_owner_id) then return false; end if;
  if exists(select 1 from public.blocks b where (b.blocker_id=viewer and b.blocked_id=p_owner_id) or (b.blocker_id=p_owner_id and b.blocked_id=viewer)) then return false; end if;
  select * into rel from public.relationships r where r.id=p_relationship_id and r.status='active'
    and viewer in (r.initiator_id,r.invitee_id) and p_owner_id in (r.initiator_id,r.invitee_id);
  if not found then return false; end if;
  if public.has_active_relationship_point_action(rel.id,p_owner_id,'lock_gallery') then return false; end if;
  owner_role:=case when p_owner_id=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  viewer_role:=case when viewer=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  if owner_role in ('sub','slave') and viewer_role in ('dominant','undefined') then
    return coalesce((select gp.enabled from public.relationship_gallery_permissions gp where gp.relationship_id=rel.id and gp.owner_id=p_owner_id and gp.viewer_id=viewer),true);
  end if;
  return exists(select 1 from public.relationship_gallery_permissions gp where gp.relationship_id=rel.id and gp.owner_id=p_owner_id and gp.viewer_id=viewer and gp.enabled=true);
end;
$$;


-- Additional SECURITY DEFINER Roulette RPCs must share the same block gate.
create or replace function public.approve_roulette_local_task(target_session_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  caller_role text;
  other_role text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.created_by <> auth.uid() or s.status <> 'revealed'
     or s.delivery_mode <> 'local' or s.task_sent_at is not null
     or s.interaction_mode <> 'in_person' or s.display_mode<>'shared' then
    raise exception 'Only the creator can approve an unsent local physical task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status <> 'active'
     or not public.can_access_relationship_content(s.relationship_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  caller_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  other_role := case when auth.uid()=r.initiator_id
    then coalesce(r.invitee_relation_role,'undefined')
    else coalesce(r.initiator_relation_role,'undefined') end;

  if not (
    (coalesce(r.initiator_relation_role,'undefined')='undefined'
      and coalesce(r.invitee_relation_role,'undefined')='undefined')
    or (caller_role='dominant' and other_role in ('sub','slave'))
  ) then
    raise exception 'Only an equal undecided participant or the assigned Top may approve this task';
  end if;

  update public.roulette_sessions
  set local_approved_at=coalesce(local_approved_at,now())
  where id=target_session_id
  returning local_approved_at into s.local_approved_at;
  return s.local_approved_at;
end;
$$;

create or replace function public.approve_roulette_and_send_task(target_session_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  c public.chat_conversations%rowtype;
  caller_role text;
  other_role text;
  message_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.status <> 'revealed' or s.created_by <> auth.uid()
     or s.task_sent_at is not null or s.delivery_mode not in ('local','chat') or s.display_mode<>'shared' then
    raise exception 'Only the creator can explicitly send an unsent revealed task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status <> 'active'
     or auth.uid() not in (r.initiator_id,r.invitee_id)
     or not public.can_access_relationship_content(s.relationship_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  caller_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  other_role := case when auth.uid()=r.initiator_id
    then coalesce(r.invitee_relation_role,'undefined')
    else coalesce(r.initiator_relation_role,'undefined') end;

  if not (
    (coalesce(r.initiator_relation_role,'undefined')='undefined'
      and coalesce(r.invitee_relation_role,'undefined')='undefined')
    or (caller_role='dominant' and other_role in ('sub','slave'))
  ) then
    raise exception 'Only an equal undecided participant or the assigned Top may send this task';
  end if;

  select * into c from public.chat_conversations
  where relationship_id=s.relationship_id and status='active'
    and (requester_id=auth.uid() or recipient_id=auth.uid())
  order by created_at desc limit 1 for update;
  if not found then raise exception 'An active chat must be opened before sending a Roulette task'; end if;

  insert into public.chat_messages(conversation_id,sender_id,body,roulette_session_id)
  values (
    c.id,auth.uid(),
    'Roulette-opgave: ' || coalesce(s.title,'Aktivitet') || E'\n\n' ||
    coalesce(s.description,'') || E'\n\n' ||
    'Afslutningskriterium: ' || coalesce(s.completion_criteria,'Følg den aftalte opgave.') ||
    E'\n\n' || 'Varighed: ' || coalesce(s.duration_minutes::text,'Ikke angivet') || ' minutter.' ||
    case when nullif(s.task_options->>'clothing','') is not null
      then E'\nPåklædning: ' || (s.task_options->>'clothing') else '' end ||
    case when nullif(s.task_options->>'equipment','') is not null
      then E'\nRemedier: ' || (s.task_options->>'equipment') else '' end ||
    case when nullif(s.task_options->>'timeframe','') is not null
      then E'\nTidshorisont: ' || (s.task_options->>'timeframe') else '' end,
    s.id
  ) returning id into message_id;

  update public.roulette_sessions
  set delivery_mode='chat',dominant_approved_at=now(),task_sent_at=now()
  where id=target_session_id;

  return message_id;
end;
$$;

create or replace function public.update_dominant_roulette_options(
  target_session_id uuid,
  target_options jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  caller_role text;
  other_role text;
  normalized jsonb;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if coalesce(jsonb_typeof(target_options),'') <> 'object'
     or (target_options - array['clothing','equipment','timeframe']) <> '{}'::jsonb
     or coalesce(length(target_options->>'clothing'),0)>200
     or coalesce(length(target_options->>'equipment'),0)>200
     or coalesce(length(target_options->>'timeframe'),0)>40 then
    raise exception 'Invalid Roulette options';
  end if;

  normalized := jsonb_strip_nulls(jsonb_build_object(
    'clothing',nullif(btrim(target_options->>'clothing'),''),
    'equipment',nullif(btrim(target_options->>'equipment'),''),
    'timeframe',nullif(btrim(target_options->>'timeframe'),'')
  ));

  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.created_by<>auth.uid() or s.status<>'revealed'
     or s.task_sent_at is not null or s.delivery_mode not in ('local','chat') or s.display_mode<>'shared' then
    raise exception 'Only the creator may adjust an unsent Roulette task';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status<>'active'
     or not public.can_access_relationship_content(s.relationship_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;

  caller_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  other_role := case when auth.uid()=r.initiator_id
    then coalesce(r.invitee_relation_role,'undefined')
    else coalesce(r.initiator_relation_role,'undefined') end;

  if not (
    (coalesce(r.initiator_relation_role,'undefined')='undefined'
      and coalesce(r.invitee_relation_role,'undefined')='undefined')
    or (caller_role='dominant' and other_role in ('sub','slave'))
  ) then
    raise exception 'Only an equal undecided participant or the assigned Top may adjust this task';
  end if;

  update public.roulette_sessions set task_options=normalized where id=target_session_id;
  return normalized;
end;
$$;

create or replace function public.get_my_pending_roulette_tasks(target_relationship_id uuid)
returns table(
  id uuid,title text,description text,completion_criteria text,
  duration_minutes integer,interaction_mode text,task_options jsonb,created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not public.is_relationship_participant(target_relationship_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'Relationship participant required';
  end if;
  return;
end;
$$;

create or replace function public.respond_to_dominant_roulette_task(
  target_session_id uuid,
  target_decision text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.roulette_sessions%rowtype;
  r public.relationships%rowtype;
  recipient_role text;
  creator_role text;
  undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid task response'; end if;

  select * into s from public.roulette_sessions where id=target_session_id for update;
  if not found or s.status<>'revealed' or s.delivery_mode<>'chat'
     or s.task_sent_at is null or s.created_by=auth.uid() then
    raise exception 'No delivered task is awaiting your response';
  end if;

  select * into r from public.relationships where id=s.relationship_id for update;
  if not found or r.status<>'active'
     or auth.uid() not in (r.initiator_id,r.invitee_id)
     or not public.can_access_relationship_content(s.relationship_id)
     or not public.is_age_verified(r.initiator_id)
     or not public.is_age_verified(r.invitee_id) then
    raise exception 'The relationship is no longer active';
  end if;

  undecided := coalesce(r.initiator_relation_role,'undefined')='undefined'
    and coalesce(r.invitee_relation_role,'undefined')='undefined';
  recipient_role := case when auth.uid()=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;
  creator_role := case when s.created_by=r.initiator_id
    then coalesce(r.initiator_relation_role,'undefined')
    else coalesce(r.invitee_relation_role,'undefined') end;

  if not (
    (undecided)
    or (creator_role='dominant' and recipient_role in ('sub','slave'))
  ) then
    raise exception 'Only the task recipient may respond';
  end if;

  update public.roulette_sessions set status=target_decision,resolved_at=now()
  where id=target_session_id;

  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision)
  on conflict (session_id,user_id) do update
    set decision=excluded.decision,responded_at=now();

  return target_decision;
end;
$$;
