-- Apply durable block revocation to remaining relationship control RPCs.
-- SECURITY DEFINER bypasses table RLS; each public RPC must enforce this gate.
create or replace function public.set_relationship_gallery_access(
  p_relationship_id uuid,
  p_enabled boolean
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
  other_user uuid;
  my_role text;
begin
  if (select auth.uid()) is null then
    raise exception 'Authentication required';
  end if;

  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and r.status='active'
    and (select auth.uid()) in (r.initiator_id,r.invitee_id)
    and public.can_access_relationship_content(p_relationship_id)
  for update;

  if not found then raise exception 'Active relationship required'; end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Verified adult participants required';
  end if;
  if exists (
    select 1 from public.blocks b
    where (b.blocker_id=rel.initiator_id and b.blocked_id=rel.invitee_id)
       or (b.blocker_id=rel.invitee_id and b.blocked_id=rel.initiator_id)
  ) then raise exception 'Blocked relationship'; end if;

  other_user := case when (select auth.uid())=rel.initiator_id
    then rel.invitee_id else rel.initiator_id end;
  my_role := case when (select auth.uid())=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;

  if my_role not in ('dominant','undefined') then
    raise exception 'Only the governing or undecided participant can manage their own gallery access';
  end if;

  insert into public.relationship_gallery_permissions(
    relationship_id,owner_id,viewer_id,enabled,updated_at
  ) values (
    p_relationship_id,(select auth.uid()),other_user,p_enabled,now()
  )
  on conflict (relationship_id,owner_id,viewer_id) do update
    set enabled=excluded.enabled,updated_at=now();

  return true;
end;
$$;;

CREATE OR REPLACE FUNCTION public.current_relationship_control_settings(target_relationship_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or not public.is_relationship_participant(target_relationship_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'Relationship participant access required';
  end if;
  return coalesce((
    select rs.control_settings
    from public.relationship_rulesets rs
    where rs.relationship_id=target_relationship_id
      and rs.mode='remote' and rs.status='accepted'
    order by rs.version desc,rs.accepted_at desc
    limit 1
  ),'{
    "points":{"enabled":false,"reset_period":"never","timezone":"Europe/Copenhagen","punishment_threshold":-10,"reward_threshold":100,"punishments":["skammekrog","write_list","extra_roulette","lower_message_limit","hide_online","lock_gallery","apology_letter","recovery_task"],"rewards":["extra_messages","gallery_access_offer","special_task"]},
    "ask_permission":{"enabled":false,"request_expiry_hours":24,"cooldown_minutes":60}
  }'::jsonb);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_roulette_task_states(target_conversation_id uuid, target_session_ids uuid[])
 RETURNS TABLE(id uuid, status text, task_sent_at timestamp with time zone, relationship_id uuid)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  conversation_row public.chat_conversations%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_session_ids is null or cardinality(target_session_ids)>50 then
    raise exception 'Invalid task list';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.id=target_conversation_id
    and c.status='active'
    and auth.uid() in (c.requester_id,c.recipient_id)
  for share;

  if not found or not public.can_access_relationship_content(conversation_row.relationship_id) then raise exception 'An active participant chat is required'; end if;

  if not exists(
    select 1 from public.relationships r
    where r.id=conversation_row.relationship_id
      and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and public.can_chat_with(
        case when auth.uid()=conversation_row.requester_id
          then conversation_row.recipient_id else conversation_row.requester_id end
      )
  ) then
    raise exception 'An active, eligible relationship is required';
  end if;

  return query
  select s.id,s.status,s.task_sent_at,s.relationship_id
  from public.roulette_sessions s
  where s.relationship_id=conversation_row.relationship_id
    and s.id=any(target_session_ids)
    and s.task_sent_at is not null
    and exists(
      select 1 from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.roulette_session_id=s.id
    );
end;
$function$;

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
  if chosen_my_role not in ('dominant','sub','slave','undefined') then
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

CREATE OR REPLACE FUNCTION public.respond_relationship_role_change(target_request_id uuid, response text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  target_relationship_id uuid;
  req public.relationship_role_change_requests;
  rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if response is null or response not in ('approve','decline','cancel') then
    raise exception 'Unsupported response';
  end if;

  -- Read the parent identifier without taking the request lock. All writers
  -- then lock the relationship first, followed by the request row.
  select relationship_id into target_relationship_id
  from public.relationship_role_change_requests
  where id=target_request_id;
  if not found then raise exception 'Role change request is no longer pending'; end if;

  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or (response<>'cancel' and not public.can_access_relationship_content(target_relationship_id)) then
    raise exception 'An active relationship is required';
  end if;

  select * into req from public.relationship_role_change_requests
    where id=target_request_id
      and relationship_id=rel.id
    for update;
  if not found or req.status <> 'pending' then
    raise exception 'Role change request is no longer pending';
  end if;

  if response='cancel' then
    if auth.uid()<>req.requested_by then raise exception 'Only the requester can cancel'; end if;
    update public.relationship_role_change_requests
      set status='cancelled',responded_by=auth.uid(),responded_at=now()
      where id=req.id;
    return 'cancelled';
  end if;
  if auth.uid()=req.requested_by then
    raise exception 'The other participant must respond';
  end if;
  if response='decline' then
    update public.relationship_role_change_requests
      set status='declined',responded_by=auth.uid(),responded_at=now()
      where id=req.id;
    return 'declined';
  end if;

  update public.relationship_role_change_requests
    set status='approved',responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  update public.relationships
    set initiator_relation_role=req.requested_initiator_role,
        invitee_relation_role=req.requested_invitee_role
    where id=rel.id;

  -- Open permission requests belong to the previous role pairing.
  update public.relationship_permission_requests
    set status='superseded',
        responded_at=now(),
        response_note='Lukket automatisk, fordi rollefordelingen blev ændret.'
    where relationship_id=rel.id
      and status in ('pending','clarification_requested');

  update public.relationship_role_change_requests
    set applied_at=now()
    where id=req.id;
  return 'approved';
end;
$function$;

CREATE OR REPLACE FUNCTION public.respond_relationship_ruleset(target_ruleset_id uuid, target_response text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  ruleset_row public.relationship_rulesets%rowtype;
  relationship_row public.relationships%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if target_response is null
     or target_response not in ('accepted','declined','changes_requested') then
    raise exception 'Invalid ruleset response';
  end if;

  select * into ruleset_row
  from public.relationship_rulesets rs
  where rs.id = target_ruleset_id
    and rs.assigned_to = auth.uid()
    and rs.status = 'proposed'
  for update;

  if not found then
    raise exception 'Proposed ruleset not found';
  end if;

  if target_response = 'accepted' then
    select * into relationship_row
    from public.relationships r
    where r.id = ruleset_row.relationship_id
    for update;

    if not found
       or relationship_row.status <> 'active'
       or auth.uid() not in (relationship_row.initiator_id, relationship_row.invitee_id)
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id)
       or not public.can_access_relationship_content(relationship_row.id) then
      raise exception 'An active relationship with current age assurance for both participants is required';
    end if;
  end if;

  update public.relationship_rulesets
  set status = target_response
  where id = target_ruleset_id;

  return target_response;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_relationship_online_visibility(p_relationship_id uuid, p_enabled boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rel public.relationships%rowtype; my_role text;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 select * into rel from public.relationships r where r.id=p_relationship_id and r.status='active'
 and auth.uid() in (r.initiator_id,r.invitee_id)
 and public.can_access_relationship_content(p_relationship_id);
 if not found then raise exception 'Active relationship required'; end if;
 my_role:=case when rel.initiator_id=auth.uid() then rel.initiator_relation_role else rel.invitee_relation_role end;
 if my_role not in ('dominant','undefined') then raise exception 'Only a Dominant or Undefined participant may control their own online visibility'; end if;
 if not public.is_age_verified(auth.uid()) or not public.has_active_profile_consent(auth.uid()) then raise exception 'Active profile consent and age verification required'; end if;
 if p_enabled then
  insert into public.relationship_presence_preferences(relationship_id,visible_user_id,enabled,updated_at)
  values(p_relationship_id,auth.uid(),true,now())
  on conflict(relationship_id,visible_user_id) do update set enabled=true,updated_at=now();
 else
  delete from public.relationship_presence_preferences where relationship_id=p_relationship_id and visible_user_id=auth.uid();
 end if;
 return true;
end; $function$;

CREATE OR REPLACE FUNCTION public.set_submissive_chat_silence(target_relationship_id uuid, target_duration_minutes integer)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships%rowtype;
  silence_end timestamptz;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_duration_minutes is null or target_duration_minutes not between 0 and 1440 then
    raise exception 'Silence duration must be between zero and 1440 minutes';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or not public.can_access_relationship_content(target_relationship_id)
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (rel.initiator_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
       or (rel.invitee_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may set chat silence';
  end if;

  silence_end:=case when target_duration_minutes=0 then null
    else clock_timestamp()+make_interval(mins=>target_duration_minutes) end;
  update public.relationships
  set submissive_silenced_until=silence_end
  where id=target_relationship_id;

  return silence_end;
end;
$function$;

CREATE OR REPLACE FUNCTION public.update_relationship_display_names(target_relationship_id uuid, target_dominant_name text, target_submissive_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships%rowtype;
  dominant_name text;
  submissive_name text;
  conversation_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  dominant_name:=nullif(btrim(target_dominant_name),'');
  submissive_name:=nullif(btrim(target_submissive_name),'');
  if dominant_name is null or submissive_name is null
     or char_length(dominant_name)>32 or char_length(submissive_name)>32 then
    raise exception 'Both display names must contain 1 to 32 characters';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status not in ('active','paused')
     or not public.can_access_relationship_content(target_relationship_id)
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (
         auth.uid() in (rel.initiator_id,rel.invitee_id)
         and coalesce(rel.initiator_relation_role,'undefined')='undefined'
         and coalesce(rel.invitee_relation_role,'undefined')='undefined'
       )
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may change its display names';
  end if;

  update public.relationships
  set dominant_display_name=dominant_name,
      submissive_display_name=submissive_name
  where id=target_relationship_id
  returning * into rel;

  select id into conversation_id from public.chat_conversations
  where relationship_id=target_relationship_id and status='active'
  order by created_at desc limit 1;

  if conversation_id is not null and rel.status='active' then
    insert into public.chat_messages(conversation_id,sender_id,body)
    values(
      conversation_id,
      auth.uid(),
      case
        when coalesce(rel.initiator_relation_role,'undefined')='undefined'
         and coalesce(rel.invitee_relation_role,'undefined')='undefined'
        then 'Visningsnavne til jeres eventuelle Top/Sub-roller er ændret: Top vises som "'||dominant_name||'", og Sub/Slave vises som "'||submissive_name||'".'
        else 'Visningsnavne ændret: Du vises fremover som "'||dominant_name||'", og din Sub/Slave vises som "'||submissive_name||'".'
      end
    );
  end if;

  return jsonb_build_object(
    'dominant_display_name',rel.dominant_display_name,
    'submissive_display_name',rel.submissive_display_name
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.update_submissive_chat_controls(target_relationship_id uuid, target_message_limit smallint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_message_limit is not null and target_message_limit not between 1 and 3 then
    raise exception 'Message limit must be unlimited or between one and three';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or not public.can_access_relationship_content(target_relationship_id)
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (rel.initiator_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
       or (rel.invitee_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may set chat controls';
  end if;

  update public.relationships
  set submissive_message_limit=target_message_limit
  where id=target_relationship_id
  returning * into rel;

  return jsonb_build_object(
    'submissive_message_limit',rel.submissive_message_limit,
    'submissive_silenced_until',rel.submissive_silenced_until
  );
end;
$function$;

revoke all on function public.set_relationship_gallery_access(uuid,boolean) from public,anon;
grant execute on function public.set_relationship_gallery_access(uuid,boolean) to authenticated;
revoke all on function public.set_relationship_online_visibility(uuid,boolean) from public,anon;
grant execute on function public.set_relationship_online_visibility(uuid,boolean) to authenticated;
revoke all on function public.request_relationship_role_change(uuid,text) from public,anon;
grant execute on function public.request_relationship_role_change(uuid,text) to authenticated;
revoke all on function public.respond_relationship_role_change(uuid,text) from public,anon;
grant execute on function public.respond_relationship_role_change(uuid,text) to authenticated;
revoke all on function public.respond_relationship_ruleset(uuid,text) from public,anon;
grant execute on function public.respond_relationship_ruleset(uuid,text) to authenticated;
revoke all on function public.set_submissive_chat_silence(uuid,integer) from public,anon;
grant execute on function public.set_submissive_chat_silence(uuid,integer) to authenticated;
revoke all on function public.update_submissive_chat_controls(uuid,smallint) from public,anon;
grant execute on function public.update_submissive_chat_controls(uuid,smallint) to authenticated;
revoke all on function public.update_relationship_display_names(uuid,text,text) from public,anon;
grant execute on function public.update_relationship_display_names(uuid,text,text) to authenticated;
revoke all on function public.current_relationship_control_settings(uuid) from public,anon;
grant execute on function public.current_relationship_control_settings(uuid) to authenticated;
revoke all on function public.get_my_roulette_task_states(uuid,uuid[]) from public,anon;
grant execute on function public.get_my_roulette_task_states(uuid,uuid[]) to authenticated;
