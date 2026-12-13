-- Guard points state and mutations with the same durable block revocation
-- used by other relationship content. SECURITY DEFINER bypasses table RLS,
-- so these RPCs must enforce the access gate themselves.

CREATE OR REPLACE FUNCTION public.add_relationship_points(target_relationship_id uuid, target_delta integer, target_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships%rowtype;
  settings jsonb;
  ps jsonb;
  top_id uuid;
  bottom_id uuid;
  period text;
  before_balance integer;
  after_balance integer;
  entry_id uuid;
  threshold_id uuid;
  negative_threshold integer;
  positive_threshold integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_delta is null or target_delta=0 or target_delta not between -100 and 100
     or target_reason is null or char_length(btrim(target_reason)) not between 3 and 500 then
    raise exception 'A non-zero point change and a reason of 3-500 characters are required';
  end if;
  select * into rel from public.relationships r where r.id=target_relationship_id for update;
  if not found or rel.status<>'active' or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then raise exception 'An active, age-verified relationship is required'; end if;
  if not public.can_access_relationship_content(target_relationship_id) then raise exception 'Relationship access is unavailable'; end if;
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  elsif coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined' then
    top_id:=auth.uid();
    bottom_id:=case when auth.uid()=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  else raise exception 'A defined Top/Sub relationship or two Ubestemt participants is required'; end if;
  if auth.uid()<>top_id then raise exception 'Only Top may award or deduct points'; end if;
  if not (
    (coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined')
    or (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) in ('sub','slave')
  ) then
    raise exception 'The point recipient must be Sub/Slave unless both participants are Ubestemt';
  end if;
  settings:=public.current_relationship_control_settings(target_relationship_id);
  ps:=settings->'points';
  if coalesce((ps->>'enabled')::boolean,false) is not true then raise exception 'The accepted ruleset has not enabled the point system'; end if;
  period:=public.relationship_points_period_key(target_relationship_id);
  select coalesce(sum(e.delta),0)::integer into before_balance
    from public.relationship_point_entries e where e.relationship_id=target_relationship_id and e.period_key=period;
  insert into public.relationship_point_entries(relationship_id,actor_id,subject_id,delta,reason,period_key)
  values(target_relationship_id,auth.uid(),bottom_id,target_delta,btrim(target_reason),period)
  returning id into entry_id;
  after_balance:=before_balance+target_delta;
  negative_threshold:=(ps->>'punishment_threshold')::integer;
  positive_threshold:=(ps->>'reward_threshold')::integer;

  if before_balance>negative_threshold and after_balance<=negative_threshold then
    insert into public.relationship_point_threshold_events(relationship_id,period_key,threshold_kind,threshold_value,resulting_balance)
    values(target_relationship_id,period,'punishment',negative_threshold,after_balance)
    on conflict(relationship_id,period_key,threshold_kind) do nothing
    returning id into threshold_id;
    if threshold_id is not null then
      perform public.enqueue_notification(top_id,bottom_id,target_relationship_id,null,'points_threshold',
        'Pointgrænse nået','Straffetærsklen er nået. Vælg eventuelt en konsekvens fra det accepterede katalog.','dynamic',
        'relationship_point_threshold_events',threshold_id,'points-threshold:'||threshold_id::text||':top');
      perform public.enqueue_notification(bottom_id,auth.uid(),target_relationship_id,null,'points_threshold',
        'Status på jeres pointsystem','En aftalt pointgrænse er nået. Top tager stilling til næste skridt.','dynamic',
        'relationship_point_threshold_events',threshold_id,'points-threshold:'||threshold_id::text||':bottom');
    end if;
  end if;
  if before_balance<positive_threshold and after_balance>=positive_threshold then
    threshold_id:=null;
    insert into public.relationship_point_threshold_events(relationship_id,period_key,threshold_kind,threshold_value,resulting_balance)
    values(target_relationship_id,period,'reward',positive_threshold,after_balance)
    on conflict(relationship_id,period_key,threshold_kind) do nothing
    returning id into threshold_id;
    if threshold_id is not null then
      perform public.enqueue_notification(top_id,auth.uid(),target_relationship_id,null,'points_threshold',
        'Belønningstærskel nået','Belønningstærsklen er nået. Vælg eventuelt en belønning fra det accepterede katalog.','dynamic',
        'relationship_point_threshold_events',threshold_id,'points-threshold:'||threshold_id::text||':top');
      perform public.enqueue_notification(bottom_id,auth.uid(),target_relationship_id,null,'points_threshold',
        'Status på jeres pointsystem','En aftalt pointgrænse er nået. Top tager stilling til næste skridt.','dynamic',
        'relationship_point_threshold_events',threshold_id,'points-threshold:'||threshold_id::text||':bottom');
    end if;
  end if;
  return jsonb_build_object('entry_id',entry_id,'balance',after_balance,'period_key',period);
end;
$function$;

CREATE OR REPLACE FUNCTION public.apply_relationship_point_action(target_relationship_id uuid, target_action_type text, target_action_code text, target_reason text, target_duration_minutes integer, target_action_config jsonb DEFAULT '{}'::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  if not public.can_access_relationship_content(target_relationship_id) then raise exception 'Relationship access is unavailable'; end if;
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  elsif coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined' then
    top_id:=auth.uid();
    bottom_id:=case when auth.uid()=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  else raise exception 'A defined Top/Sub relationship or two Ubestemt participants is required'; end if;
  if auth.uid()<>top_id then raise exception 'Only Top may apply point actions'; end if;
  if not (
    (coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined')
    or (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) in ('sub','slave')
  ) then
    raise exception 'The action recipient must be Sub/Slave unless both participants are Ubestemt';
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
$function$;

CREATE OR REPLACE FUNCTION public.get_relationship_points_state(target_relationship_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rel public.relationships%rowtype;
  settings jsonb;
  points_settings jsonb;
  period text;
  balance integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships r
   where r.id=target_relationship_id and auth.uid() in (r.initiator_id,r.invitee_id);
  if not found or not public.can_access_relationship_content(target_relationship_id) then raise exception 'Relationship access is unavailable'; end if;
  settings:=public.current_relationship_control_settings(target_relationship_id);
  points_settings:=settings->'points';
  period:=public.relationship_points_period_key(target_relationship_id);
  select coalesce(sum(e.delta),0)::integer into balance
    from public.relationship_point_entries e
    where e.relationship_id=target_relationship_id and e.period_key=period;
  return jsonb_build_object(
    'enabled',coalesce((points_settings->>'enabled')::boolean,false),
    'period_key',period,'balance',balance,
    'punishment_threshold',(points_settings->>'punishment_threshold')::integer,
    'reward_threshold',(points_settings->>'reward_threshold')::integer,
    'reset_period',points_settings->>'reset_period',
    'timezone',points_settings->>'timezone',
    'status_line',jsonb_build_object(
      'punishment_remaining',greatest(0,balance-(points_settings->>'punishment_threshold')::integer),
      'reward_remaining',greatest(0,(points_settings->>'reward_threshold')::integer-balance)
    )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.revoke_relationship_point_action(target_action_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  action_row public.relationship_point_actions%rowtype;
  rel public.relationships%rowtype;
  remaining_silence_until timestamptz;
  both_undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into action_row from public.relationship_point_actions a
    where a.id=target_action_id for update;
  if not found or action_row.action_type<>'punishment' or action_row.revoked_at is not null then
    raise exception 'An active punishment was not found';
  end if;
  select * into rel from public.relationships r
    where r.id=action_row.relationship_id for update;
  both_undecided:=coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined';
  if not found or rel.status<>'active' then
    raise exception 'Only Top, or the creator in an Ubestemt relationship, may revoke a punishment';
  end if;
  if not public.can_access_relationship_content(action_row.relationship_id) then
    raise exception 'Relationship access is unavailable';
  end if;
  if not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (both_undecided and action_row.created_by=auth.uid())
     ) then
    raise exception 'Only Top, or the creator in an Ubestemt relationship, may revoke a punishment';
  end if;
  update public.relationship_point_actions set revoked_at=clock_timestamp()
    where id=target_action_id;
  if action_row.action_code='skammekrog' then
    select max(a.expires_at) into remaining_silence_until
    from public.relationship_point_actions a
    where a.relationship_id=action_row.relationship_id
      and a.subject_id=action_row.subject_id
      and a.action_code='skammekrog'
      and a.action_type='punishment'
      and a.revoked_at is null
      and a.paused_at is null
      and a.expires_at>clock_timestamp();
    update public.relationships
      set submissive_silenced_until=remaining_silence_until
      where id=action_row.relationship_id;
  end if;
  return true;
end;
$function$;

revoke all on function public.get_relationship_points_state(uuid) from public, anon;
grant execute on function public.get_relationship_points_state(uuid) to authenticated;
revoke all on function public.add_relationship_points(uuid,integer,text) from public, anon;
grant execute on function public.add_relationship_points(uuid,integer,text) to authenticated;
revoke all on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) from public, anon;
grant execute on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) to authenticated;
revoke all on function public.revoke_relationship_point_action(uuid) from public, anon;
grant execute on function public.revoke_relationship_point_action(uuid) to authenticated;

-- Direct SELECT policies must enforce the same durable revocation as the RPCs.
-- Otherwise participant-only RLS would still expose point history after a block.
drop policy if exists relationship_point_entries_read on public.relationship_point_entries;
create policy relationship_point_entries_read on public.relationship_point_entries
  for select to authenticated
  using (public.can_access_relationship_content(relationship_id));

drop policy if exists relationship_point_threshold_events_read on public.relationship_point_threshold_events;
create policy relationship_point_threshold_events_read on public.relationship_point_threshold_events
  for select to authenticated
  using (public.can_access_relationship_content(relationship_id));

drop policy if exists relationship_point_actions_read on public.relationship_point_actions;
create policy relationship_point_actions_read on public.relationship_point_actions
  for select to authenticated
  using (public.can_access_relationship_content(relationship_id));

drop policy if exists relationship_control_pause_read on public.relationship_control_pause_periods;
create policy relationship_control_pause_read on public.relationship_control_pause_periods
  for select to authenticated
  using (public.can_access_relationship_content(relationship_id));
