-- Guard remaining relationship-control SECURITY DEFINER RPCs with durable
-- relationship access revocation. A block must stop settings mutations too.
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
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id)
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
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id)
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
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not public.can_access_relationship_content(target_relationship_id)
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

revoke all on function public.set_submissive_chat_silence(uuid,integer) from public, anon;
grant execute on function public.set_submissive_chat_silence(uuid,integer) to authenticated;
revoke all on function public.update_submissive_chat_controls(uuid,smallint) from public, anon;
grant execute on function public.update_submissive_chat_controls(uuid,smallint) to authenticated;
revoke all on function public.update_relationship_display_names(uuid,text,text) from public, anon;
grant execute on function public.update_relationship_display_names(uuid,text,text) to authenticated;
