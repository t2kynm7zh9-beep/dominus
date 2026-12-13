-- Apply durable block revocation to permission and ask workflows.
-- These SECURITY DEFINER RPCs bypass RLS and must enforce relationship access.
-- Ask-request state is mutated only through RPCs, never by direct client UPDATE.

CREATE OR REPLACE FUNCTION public.guard_relationship_ask_request()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  rel public.relationships%rowtype;
  top_id uuid;
begin
  if tg_op='INSERT' then
    if new.requester_id is distinct from auth.uid() or new.status<>'pending'
       or new.responded_by is not null or new.responded_at is not null
       or new.grant_type is not null or new.grant_expires_at is not null then
      raise exception 'Ask requests must be created by the requesting participant';
    end if;
    return new;
  end if;
  if new.id is distinct from old.id or new.relationship_id is distinct from old.relationship_id
     or new.conversation_id is distinct from old.conversation_id
     or new.requester_id is distinct from old.requester_id
     or new.created_at is distinct from old.created_at or new.expires_at is distinct from old.expires_at then
    raise exception 'Ask request identity is immutable';
  end if;
  if old.status='pending' and new.status in ('allowed','declined') then
    select * into rel from public.relationships where id=old.relationship_id;
    if not found or rel.status<>'active'
       or not public.can_access_relationship_content(rel.id) then
      raise exception 'An active relationship is required';
    end if;
    top_id:=case when rel.initiator_relation_role='dominant' then rel.initiator_id else rel.invitee_id end;
    if auth.uid() is distinct from top_id or new.responded_by is distinct from top_id or new.responded_at is null then
      raise exception 'Only Top may respond to an ask request';
    end if;
    if new.status='allowed' then
      if new.grant_type is null or new.grant_type not in ('single_message','time_window')
         or new.grant_expires_at is null
         or new.grant_expires_at<=clock_timestamp()
         or new.grant_expires_at>clock_timestamp()+interval '24 hours'
         or (new.grant_type='single_message' and new.messages_remaining is distinct from 1)
         or (new.grant_type='time_window' and new.messages_remaining is not null) then
        raise exception 'Ask permission must be one message or a maximum 24-hour time window';
      end if;
    elsif new.grant_type is not null or new.grant_expires_at is not null or new.messages_remaining is not null then
      raise exception 'A declined request cannot contain a message grant';
    end if;
  elsif old.status='pending' and new.status='expired' then
    if old.expires_at>clock_timestamp() then raise exception 'Ask request has not expired'; end if;
    if new.grant_type is not null or new.grant_expires_at is not null or new.messages_remaining is not null
       or new.responded_by is not null or new.responded_at is not null then
      raise exception 'Expired requests cannot contain a grant';
    end if;
  elsif old.status='pending' and new.status='cancelled' then
    if auth.uid() is distinct from old.requester_id then raise exception 'Only the requester may cancel their request'; end if;
    if new.responded_by is not null or new.responded_at is not null
       or new.grant_type is not null or new.grant_expires_at is not null or new.messages_remaining is not null then
      raise exception 'Cancelled requests cannot contain a response or grant';
    end if;
  elsif old.status='allowed' and new.status='consumed' then
    if auth.uid() is distinct from old.requester_id or old.grant_type<>'single_message'
       or new.messages_remaining<>0 or new.grant_type is distinct from old.grant_type
       or new.grant_expires_at is distinct from old.grant_expires_at
       or new.responded_by is distinct from old.responded_by
       or new.responded_at is distinct from old.responded_at
       or new.response_note is distinct from old.response_note then
      raise exception 'Only the requester may consume a single-message permission';
    end if;
  elsif old.status='allowed' and new.status='expired' then
    if old.grant_expires_at>clock_timestamp() then raise exception 'Ask permission has not expired'; end if;
    if new.grant_type is not null or new.grant_expires_at is not null or new.messages_remaining is not null
       or new.responded_by is distinct from old.responded_by or new.responded_at is distinct from old.responded_at
       or new.response_note is distinct from old.response_note then
      raise exception 'Expired permissions cannot retain a grant';
    end if;
  else
    raise exception 'Invalid ask request state transition';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_permission_to_ask(target_conversation_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  conv public.chat_conversations%rowtype;
  rel public.relationships%rowtype;
  settings jsonb;
  ask_mode jsonb;
  top_id uuid;
  my_role text;
  latest_request timestamptz;
  recent_count integer;
  request_id uuid;
  display_name text;
  dominant_id uuid;
  last_dominant_message timestamptz;
  sent_since_reply integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into conv from public.chat_conversations c where c.id=target_conversation_id for update;
  if not found or conv.status<>'active' or auth.uid() not in (conv.requester_id,conv.recipient_id) then
    raise exception 'An active relationship chat is required';
  end if;
  select * into rel from public.relationships r where r.id=conv.relationship_id for update;
  if not found or rel.status<>'active' or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id)
     or not public.can_access_relationship_content(rel.id) then raise exception 'The relationship must be active and age-verified'; end if;
  my_role:=case when auth.uid()=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end;
  if my_role not in ('sub','slave') then raise exception 'Only the Sub/Slave participant can request permission to ask'; end if;
  if rel.submissive_silenced_until is not null and rel.submissive_silenced_until>clock_timestamp() then
    raise exception 'A chat restriction is active';
  end if;
  settings:=public.current_relationship_control_settings(rel.id);
  ask_mode:=settings->'ask_permission';
  if coalesce((ask_mode->>'enabled')::boolean,false) is not true then
    raise exception 'Permission-to-ask mode is not enabled by the accepted ruleset';
  end if;
  dominant_id:=case when rel.initiator_relation_role='dominant' then rel.initiator_id else rel.invitee_id end;
  select max(m.created_at) into last_dominant_message from public.chat_messages m
    where m.conversation_id=conv.id and m.sender_id=dominant_id;
  select count(*)::integer into sent_since_reply from public.chat_messages m
    where m.conversation_id=conv.id and m.sender_id=auth.uid()
      and (last_dominant_message is null or m.created_at>last_dominant_message);
  if rel.submissive_message_limit is not null and sent_since_reply>=rel.submissive_message_limit then
    raise exception 'The consecutive message limit is active';
  end if;
  update public.relationship_ask_requests set status='expired'
    where relationship_id=rel.id and status='pending' and expires_at<=clock_timestamp();
  update public.relationship_ask_requests
    set status='expired',grant_type=null,grant_expires_at=null,messages_remaining=null
    where relationship_id=rel.id and requester_id=auth.uid()
      and status='allowed' and grant_expires_at<=clock_timestamp();
  if exists(select 1 from public.relationship_ask_requests q where q.relationship_id=rel.id and q.status='pending') then
    raise exception 'An ask request is already pending';
  end if;
  if exists(select 1 from public.relationship_ask_requests q where q.relationship_id=rel.id
      and q.requester_id=auth.uid() and q.status='allowed' and q.grant_expires_at>clock_timestamp()) then
    raise exception 'An ask permission is already active';
  end if;
  select max(created_at),count(*) filter(where created_at>clock_timestamp()-interval '24 hours')::integer
    into latest_request,recent_count
    from public.relationship_ask_requests
    where relationship_id=rel.id and requester_id=auth.uid();
  if recent_count>=3 then raise exception 'The daily ask-request limit has been reached'; end if;
  if latest_request is not null and latest_request>clock_timestamp()-make_interval(mins=>(ask_mode->>'cooldown_minutes')::integer) then
    raise exception 'Please wait before sending another ask request';
  end if;
  insert into public.relationship_ask_requests(relationship_id,conversation_id,requester_id,expires_at)
  values(rel.id,conv.id,auth.uid(),clock_timestamp()+make_interval(hours=>(ask_mode->>'request_expiry_hours')::integer))
  returning id into request_id;
  select p.display_name into display_name from public.profiles p where p.id=auth.uid();
  top_id:=dominant_id;
  perform public.enqueue_notification(top_id,auth.uid(),rel.id,conv.id,'ask_permission_request',
    'Anmodning om at spørge',
    coalesce(nullif(display_name,''),'Din relation')||' ønsker tilladelse til at spørge om noget.',
    'connect','relationship_ask_requests',request_id,'ask-permission-request:'||request_id::text);
  return request_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_relationship_permission(target_relationship_id uuid, request_category text, request_title text, request_details text, requested_for timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships;
  my_role text;
  other_role text;
  request_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id) then
    raise exception 'An active relationship is required';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  if coalesce(my_role,'undefined') not in ('sub','slave') or coalesce(other_role,'undefined')<>'dominant' then
    raise exception 'Only the Sub/Slave can submit a permission request';
  end if;
  if request_category not in ('activity','schedule','purchase','communication','other') then
    raise exception 'Invalid permission request category';
  end if;
  if length(btrim(coalesce(request_title,''))) not between 3 and 100
     or length(btrim(coalesce(request_details,''))) not between 3 and 1200 then
    raise exception 'A title and details are required';
  end if;
  insert into public.relationship_permission_requests(
    relationship_id,requested_by,request_category,title,details,requested_for
  ) values (
    rel.id,auth.uid(),request_category,btrim(request_title),btrim(request_details),requested_for
  ) returning id into request_id;
  return request_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.respond_permission_to_ask(target_request_id uuid, target_decision text, target_grant_type text DEFAULT NULL::text, target_grant_minutes integer DEFAULT NULL::integer, target_response_note text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  q public.relationship_ask_requests%rowtype;
  rel public.relationships%rowtype;
  ask_mode jsonb;
  top_id uuid;
  bottom_name text;
  next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision is null or target_decision not in ('allow','decline')
     or (target_response_note is not null and char_length(btrim(target_response_note))>240) then
    raise exception 'Invalid ask response';
  end if;
  select * into q from public.relationship_ask_requests where id=target_request_id for update;
  if not found or q.status<>'pending' then raise exception 'Pending ask request not found'; end if;
  select * into rel from public.relationships where id=q.relationship_id for update;
  if not found or rel.status<>'active' or not public.can_access_relationship_content(rel.id) then raise exception 'An active relationship is required'; end if;
  top_id:=case when rel.initiator_relation_role='dominant' then rel.initiator_id else rel.invitee_id end;
  if auth.uid()<>top_id then raise exception 'Only Top may respond to an ask request'; end if;
  if q.expires_at<=clock_timestamp() then
    update public.relationship_ask_requests set status='expired' where id=q.id;
    return 'expired';
  end if;
  ask_mode:=public.current_relationship_control_settings(rel.id)->'ask_permission';
  if coalesce((ask_mode->>'enabled')::boolean,false) is not true then
    raise exception 'Permission-to-ask mode is no longer enabled';
  end if;
  if target_decision='allow' then
    if target_grant_type is null or target_grant_type not in ('single_message','time_window')
       or target_grant_minutes is null or target_grant_minutes not between 1 and 1440 then
      raise exception 'Choose one message or a time window of 1-1440 minutes';
    end if;
    next_status:='allowed';
    update public.relationship_ask_requests
      set status=next_status,responded_by=auth.uid(),responded_at=clock_timestamp(),
          response_note=nullif(btrim(target_response_note),''),
          grant_type=target_grant_type,
          grant_expires_at=clock_timestamp()+make_interval(mins=>case when target_grant_type='single_message' then 1440 else target_grant_minutes end),
          messages_remaining=case when target_grant_type='single_message' then 1 else null end
      where id=q.id;
  else
    next_status:='declined';
    update public.relationship_ask_requests
      set status=next_status,responded_by=auth.uid(),responded_at=clock_timestamp(),
          response_note=nullif(btrim(target_response_note),'')
      where id=q.id;
  end if;
  select p.display_name into bottom_name from public.profiles p where p.id=q.requester_id;
  perform public.enqueue_notification(q.requester_id,auth.uid(),rel.id,q.conversation_id,'ask_permission_response',
    case when next_status='allowed' then 'Tilladelse til at spørge' else 'Anmodning afslået' end,
    case when next_status='allowed'
      then case when target_grant_type='single_message' then 'Top har givet tilladelse til én besked.'
                else 'Top har åbnet et tidsvindue, hvor du kan sende beskeder.' end
      else coalesce(nullif(btrim(target_response_note),''),'Top har valgt: Ikke nu.') end,
    'connect','relationship_ask_requests',q.id,'ask-permission-response:'||q.id::text);
  return next_status;
end;
$function$;

CREATE OR REPLACE FUNCTION public.respond_relationship_permission(target_request_id uuid, decision text, response_note text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  if length(coalesce($3,''))>500
     or (decision='clarification' and length(btrim(coalesce($3,'')))<3) then
    raise exception 'A short clarification note is required';
  end if;

  select * into req from public.relationship_permission_requests
    where id=target_request_id;
  if not found then raise exception 'Permission request is no longer pending'; end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or req.requested_by not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(rel.id) then
    raise exception 'An active relationship is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'pending' or req.relationship_id<>rel.id then
    raise exception 'Permission request is no longer pending';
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
    set status=next_status,response_note=nullif(btrim(coalesce($3,'')), ''),
        responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  return next_status;
end;
$function$;

CREATE OR REPLACE FUNCTION public.revise_relationship_permission_request(target_request_id uuid, follow_up text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  req public.relationship_permission_requests;
  rel public.relationships;
  my_role text;
  other_role text;
  both_undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if length(btrim(coalesce($2,''))) not between 3 and 1200 then
    raise exception 'A follow-up explanation is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id;
  if not found then raise exception 'This request is not awaiting your clarification'; end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.can_access_relationship_content(rel.id) then
    raise exception 'An active relationship is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'clarification_requested'
     or req.requested_by<>auth.uid() or req.relationship_id<>rel.id then
    raise exception 'This request is not awaiting your clarification';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  both_undecided:=coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined';
  if not (
    (coalesce(my_role,'undefined') in ('sub','slave') and coalesce(other_role,'undefined')='dominant')
    or both_undecided
  ) then
    raise exception 'Only the assigned Sub/Slave or a participant in an undecided relationship can clarify this request';
  end if;
  update public.relationship_permission_requests
    set requester_follow_up=btrim($2),followed_up_at=now(),status='pending'
    where id=req.id;
  return 'pending';
end;
$function$;

drop policy if exists relationship_permission_requests_participant_read
  on public.relationship_permission_requests;
create policy relationship_permission_requests_participant_read
  on public.relationship_permission_requests
  for select to authenticated
  using (public.can_access_relationship_content(relationship_id));

drop policy if exists relationship_ask_requests_read
  on public.relationship_ask_requests;
create policy relationship_ask_requests_read
  on public.relationship_ask_requests
  for select to authenticated
  using (public.can_access_relationship_content(relationship_id));

drop policy if exists relationship_ask_requests_update
  on public.relationship_ask_requests;
create policy relationship_ask_requests_update
  on public.relationship_ask_requests
  for update to authenticated
  using (public.can_access_relationship_content(relationship_id))
  with check (public.can_access_relationship_content(relationship_id));

grant select, update on public.relationship_ask_requests to authenticated;

revoke all on function public.request_relationship_permission(uuid,text,text,text,timestamptz) from public, anon;
grant execute on function public.request_relationship_permission(uuid,text,text,text,timestamptz) to authenticated;
revoke all on function public.respond_relationship_permission(uuid,text,text) from public, anon;
grant execute on function public.respond_relationship_permission(uuid,text,text) to authenticated;
revoke all on function public.revise_relationship_permission_request(uuid,text) from public, anon;
grant execute on function public.revise_relationship_permission_request(uuid,text) to authenticated;
revoke all on function public.request_permission_to_ask(uuid) from public, anon;
grant execute on function public.request_permission_to_ask(uuid) to authenticated;
revoke all on function public.respond_permission_to_ask(uuid,text,text,integer,text) from public, anon;
grant execute on function public.respond_permission_to_ask(uuid,text,text,integer,text) to authenticated;
