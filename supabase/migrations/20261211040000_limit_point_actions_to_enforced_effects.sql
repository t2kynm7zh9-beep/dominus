-- Only expose and execute point actions that have real server-side effects.
-- The remaining catalogue concepts stay on the roadmap until their delivery flows exist.
create or replace function public.apply_relationship_point_action(
  target_relationship_id uuid,target_action_type text,target_action_code text,
  target_reason text,target_duration_minutes integer,target_action_config jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  settings jsonb;
  ps jsonb;
  top_id uuid;
  bottom_id uuid;
  action_id uuid;
  action_end timestamptz;
  config_limit integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_action_type is null or target_action_type not in ('punishment','reward') or target_action_code is null
     or target_reason is null or char_length(btrim(target_reason)) not between 3 and 500
     or target_duration_minutes is null or target_duration_minutes not between 1 and 10080
     or target_action_config is null or jsonb_typeof(target_action_config)<>'object' then
    raise exception 'Invalid point action, reason or expiry';
  end if;
  if not (
    (target_action_type='punishment' and target_action_code in ('skammekrog','lower_message_limit','hide_online','lock_gallery'))
    or (target_action_type='reward' and target_action_code='extra_messages')
  ) then
    raise exception 'This point action is not implemented yet';
  end if;
  if target_action_code='skammekrog' and (target_action_type<>'punishment' or target_duration_minutes>1440) then
    raise exception 'Skammekrog must be a punishment and cannot exceed 24 hours';
  end if;
  if target_action_code='lower_message_limit' then
    config_limit:=nullif(target_action_config->>'limit','')::integer;
    if target_action_type<>'punishment' or config_limit is null or config_limit not between 1 and 3 then raise exception 'A lower message limit must be between one and three'; end if;
  elsif target_action_code='extra_messages' then
    config_limit:=nullif(target_action_config->>'count','')::integer;
    if target_action_type<>'reward' or config_limit is null or config_limit not between 1 and 3 then raise exception 'Extra messages must be between one and three'; end if;
  end if;
  select * into rel from public.relationships r where r.id=target_relationship_id for update;
  if not found or rel.status<>'active' or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then raise exception 'An active, age-verified relationship is required'; end if;
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  else raise exception 'A defined Top/Sub relationship is required'; end if;
  if auth.uid()<>top_id then raise exception 'Only Top may apply point actions'; end if;
  if (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) not in ('sub','slave') then
    raise exception 'The action recipient must hold the Sub/Slave role';
  end if;
  settings:=public.current_relationship_control_settings(target_relationship_id);
  ps:=settings->'points';
  if coalesce((ps->>'enabled')::boolean,false) is not true then raise exception 'The accepted ruleset has not enabled the point system'; end if;
  if target_action_type='punishment' and not (ps->'punishments' ? target_action_code) then raise exception 'This punishment is not in the accepted catalogue'; end if;
  if target_action_type='reward' and not (ps->'rewards' ? target_action_code) then raise exception 'This reward is not in the accepted catalogue'; end if;
  action_end:=clock_timestamp()+make_interval(mins=>target_duration_minutes);
  insert into public.relationship_point_actions(relationship_id,created_by,subject_id,action_type,action_code,reason,action_config,expires_at)
  values(target_relationship_id,auth.uid(),bottom_id,target_action_type,target_action_code,btrim(target_reason),target_action_config,action_end)
  returning id into action_id;
  if target_action_code='skammekrog' then
    update public.relationships set submissive_silenced_until=greatest(coalesce(submissive_silenced_until,action_end),action_end)
    where id=target_relationship_id;
  end if;
  return action_id;
end;
$$;
revoke all on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) from public,anon;
grant execute on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) to authenticated;
