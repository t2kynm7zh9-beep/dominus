-- DOMINUS: consent-led point system and permission-to-ask chat mode.
-- Settings are part of a ruleset proposal and become effective only after
-- the assigned Sub/Slave explicitly accepts that ruleset.

alter table public.relationship_rulesets
  add column if not exists control_settings jsonb not null default '{
    "points":{"enabled":false,"reset_period":"never","timezone":"Europe/Copenhagen","punishment_threshold":-10,"reward_threshold":100,"punishments":["skammekrog","write_list","extra_roulette","lower_message_limit","hide_online","lock_gallery","apology_letter","recovery_task"],"rewards":["extra_messages","gallery_access_offer","special_task"]},
    "ask_permission":{"enabled":false,"request_expiry_hours":24,"cooldown_minutes":60}
  }'::jsonb;

alter table public.relationships
  add column if not exists submissive_silence_remaining_seconds integer;

create or replace function public.guard_relationship_control_settings()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  points jsonb;
  ask_mode jsonb;
begin
  if tg_op='UPDATE' and new.control_settings is not distinct from old.control_settings then
    return new;
  end if;

  if tg_op='INSERT' and new.control_settings='{
    "points":{"enabled":false,"reset_period":"never","timezone":"Europe/Copenhagen","punishment_threshold":-10,"reward_threshold":100,"punishments":["skammekrog","write_list","extra_roulette","lower_message_limit","hide_online","lock_gallery","apology_letter","recovery_task"],"rewards":["extra_messages","gallery_access_offer","special_task"]},
    "ask_permission":{"enabled":false,"request_expiry_hours":24,"cooldown_minutes":60}
  }'::jsonb then
    return new;
  end if;

  if new.control_settings is null or jsonb_typeof(new.control_settings) is distinct from 'object'
     or not (new.control_settings ?& array['points','ask_permission'])
     or (new.control_settings - array['points','ask_permission']::text[])<>'{}'::jsonb then
    raise exception 'Invalid relationship control settings';
  end if;
  points:=new.control_settings->'points';
  ask_mode:=new.control_settings->'ask_permission';
  if jsonb_typeof(points) is distinct from 'object'
     or jsonb_typeof(ask_mode) is distinct from 'object'
     or jsonb_typeof(points->'enabled') is distinct from 'boolean'
     or jsonb_typeof(ask_mode->'enabled') is distinct from 'boolean'
     or points->>'reset_period' is null
     or points->>'reset_period' not in ('never','day','week','month','year')
     or points->>'timezone' is null
     or not exists(select 1 from pg_timezone_names z where z.name=points->>'timezone')
     or jsonb_typeof(points->'punishment_threshold') is distinct from 'number'
     or (points->>'punishment_threshold')::numeric<>trunc((points->>'punishment_threshold')::numeric)
     or (points->>'punishment_threshold')::numeric not between -10000 and -1
     or jsonb_typeof(points->'reward_threshold') is distinct from 'number'
     or (points->>'reward_threshold')::numeric<>trunc((points->>'reward_threshold')::numeric)
     or (points->>'reward_threshold')::numeric not between 1 and 10000
     or jsonb_typeof(points->'punishments') is distinct from 'array'
     or jsonb_typeof(points->'rewards') is distinct from 'array'
     or jsonb_typeof(ask_mode->'request_expiry_hours') is distinct from 'number'
     or (ask_mode->>'request_expiry_hours')::numeric<>trunc((ask_mode->>'request_expiry_hours')::numeric)
     or (ask_mode->>'request_expiry_hours')::numeric not between 1 and 72
     or jsonb_typeof(ask_mode->'cooldown_minutes') is distinct from 'number'
     or (ask_mode->>'cooldown_minutes')::numeric<>trunc((ask_mode->>'cooldown_minutes')::numeric)
     or (ask_mode->>'cooldown_minutes')::numeric not between 15 and 1440 then
    raise exception 'Invalid point thresholds, reset settings, timezone, catalogue or ask-mode limits';
  end if;
  if exists (
    select 1 from jsonb_array_elements_text(points->'punishments') v
    where v not in ('skammekrog','write_list','extra_roulette','lower_message_limit','hide_online','lock_gallery','apology_letter','recovery_task')
  ) or exists (
    select 1 from jsonb_array_elements_text(points->'rewards') v
    where v not in ('extra_messages','gallery_access_offer','special_task')
  ) then
    raise exception 'Unsupported point catalogue item';
  end if;

  select * into rel from public.relationships r where r.id=new.relationship_id;
  if not found or rel.status<>'active'
     or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id)
     or new.created_by is distinct from auth.uid()
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant'
        and rel.invitee_id=new.assigned_to and rel.invitee_relation_role in ('sub','slave'))
       or
       (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant'
        and rel.initiator_id=new.assigned_to and rel.initiator_relation_role in ('sub','slave'))
     ) then
    raise exception 'Only the assigned Top may configure relationship controls for a Sub/Slave';
  end if;
  if tg_op='UPDATE' and old.status not in ('draft','changes_requested') then
    raise exception 'Control settings can only be changed in a draft ruleset';
  end if;
  return new;
end;
$$;
drop trigger if exists relationship_rulesets_control_settings_guard on public.relationship_rulesets;
create trigger relationship_rulesets_control_settings_guard
before insert or update of control_settings on public.relationship_rulesets
for each row execute function public.guard_relationship_control_settings();
revoke all on function public.guard_relationship_control_settings() from public,anon,authenticated;
grant update (control_settings) on public.relationship_rulesets to authenticated;

create or replace function public.current_relationship_control_settings(target_relationship_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not public.is_relationship_participant(target_relationship_id) then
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
$$;
revoke all on function public.current_relationship_control_settings(uuid) from public,anon;
grant execute on function public.current_relationship_control_settings(uuid) to authenticated;

create or replace function public.get_relationship_control_settings(target_relationship_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not public.is_relationship_participant(target_relationship_id) then
    raise exception 'Relationship participant access required';
  end if;
  return public.current_relationship_control_settings(target_relationship_id);
end;
$$;
revoke all on function public.get_relationship_control_settings(uuid) from public,anon;
grant execute on function public.get_relationship_control_settings(uuid) to authenticated;

create table if not exists public.relationship_control_pause_periods (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  paused_at timestamptz not null,
  resumed_at timestamptz,
  constraint relationship_control_pause_order check (resumed_at is null or resumed_at>=paused_at)
);
create unique index if not exists relationship_control_one_open_pause
  on public.relationship_control_pause_periods(relationship_id) where resumed_at is null;
alter table public.relationship_control_pause_periods enable row level security;
create policy relationship_control_pause_read on public.relationship_control_pause_periods
  for select to authenticated using (public.is_relationship_participant(relationship_id));
revoke all on public.relationship_control_pause_periods from public,anon,authenticated;
grant select on public.relationship_control_pause_periods to authenticated;

create or replace function public.relationship_points_period_key(target_relationship_id uuid, at_time timestamptz default clock_timestamp())
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  settings jsonb;
  reset_kind text;
  zone text;
  paused_total interval;
  effective_time timestamptz;
  local_time timestamp;
begin
  settings:=public.current_relationship_control_settings(target_relationship_id)->'points';
  reset_kind:=settings->>'reset_period';
  if reset_kind='never' then return 'all-time'; end if;
  zone:=settings->>'timezone';
  select coalesce(sum(least(coalesce(p.resumed_at,at_time),at_time)-p.paused_at),interval '0')
    into paused_total
  from public.relationship_control_pause_periods p
  where p.relationship_id=target_relationship_id and p.paused_at<at_time;
  effective_time:=at_time-coalesce(paused_total,interval '0');
  local_time:=effective_time at time zone zone;
  return case reset_kind
    when 'day' then to_char(local_time,'YYYY-MM-DD')
    when 'week' then to_char(date_trunc('week',local_time),'YYYY-MM-DD')
    when 'month' then to_char(local_time,'YYYY-MM')
    when 'year' then to_char(local_time,'YYYY')
    else 'all-time'
  end;
end;
$$;
revoke all on function public.relationship_points_period_key(uuid,timestamptz) from public,anon,authenticated;

create table if not exists public.relationship_point_entries (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  actor_id uuid not null references auth.users(id) on delete cascade,
  subject_id uuid not null references auth.users(id) on delete cascade,
  delta integer not null check (delta between -100 and 100 and delta<>0),
  reason text not null check (char_length(btrim(reason)) between 3 and 500),
  period_key text not null,
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists relationship_point_entries_period_idx
  on public.relationship_point_entries(relationship_id,period_key,created_at desc);
alter table public.relationship_point_entries enable row level security;
create policy relationship_point_entries_read on public.relationship_point_entries
  for select to authenticated using (public.is_relationship_participant(relationship_id));
revoke all on public.relationship_point_entries from public,anon,authenticated;
grant select on public.relationship_point_entries to authenticated;

create or replace function public.guard_relationship_point_entry_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op='UPDATE' then raise exception 'Point history is append-only; corrections require a new entry'; end if;
  if tg_op='DELETE' and pg_trigger_depth()<=1 then
    raise exception 'Point history is append-only';
  end if;
  return old;
end;
$$;
drop trigger if exists relationship_point_entries_immutable on public.relationship_point_entries;
create trigger relationship_point_entries_immutable
before update or delete on public.relationship_point_entries
for each row execute function public.guard_relationship_point_entry_immutable();
revoke all on function public.guard_relationship_point_entry_immutable() from public,anon,authenticated;

create table if not exists public.relationship_point_threshold_events (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  period_key text not null,
  threshold_kind text not null check (threshold_kind in ('punishment','reward')),
  threshold_value integer not null,
  resulting_balance integer not null,
  created_at timestamptz not null default clock_timestamp(),
  unique(relationship_id,period_key,threshold_kind)
);
alter table public.relationship_point_threshold_events enable row level security;
create policy relationship_point_threshold_events_read on public.relationship_point_threshold_events
  for select to authenticated using (public.is_relationship_participant(relationship_id));
revoke all on public.relationship_point_threshold_events from public,anon,authenticated;
grant select on public.relationship_point_threshold_events to authenticated;

create table if not exists public.relationship_point_actions (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  created_by uuid not null references auth.users(id) on delete cascade,
  subject_id uuid not null references auth.users(id) on delete cascade,
  action_type text not null check (action_type in ('punishment','reward')),
  action_code text not null,
  reason text not null check (char_length(btrim(reason)) between 3 and 500),
  action_config jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz,
  paused_at timestamptz,
  remaining_seconds integer,
  revoked_at timestamptz,
  constraint relationship_point_action_pause_state check (
    (paused_at is null and remaining_seconds is null)
    or (paused_at is not null and remaining_seconds is not null and remaining_seconds>=0)
  )
);
create index if not exists relationship_point_actions_active_idx
  on public.relationship_point_actions(relationship_id,subject_id,action_code,expires_at)
  where revoked_at is null;
alter table public.relationship_point_actions enable row level security;
create policy relationship_point_actions_read on public.relationship_point_actions
  for select to authenticated using (public.is_relationship_participant(relationship_id));
revoke all on public.relationship_point_actions from public,anon,authenticated;
grant select on public.relationship_point_actions to authenticated;

create or replace function public.has_active_relationship_point_action(target_relationship_id uuid,target_subject_id uuid,target_action_code text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists(
    select 1 from public.relationship_point_actions a
    where a.relationship_id=target_relationship_id and a.subject_id=target_subject_id
      and a.action_code=target_action_code and a.revoked_at is null
      and a.paused_at is null and a.expires_at>clock_timestamp()
  );
$$;
revoke all on function public.has_active_relationship_point_action(uuid,uuid,text) from public,anon,authenticated;

create or replace function public.get_relationship_points_state(target_relationship_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
  if not found then raise exception 'Relationship participant access required'; end if;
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
$$;
revoke all on function public.get_relationship_points_state(uuid) from public,anon;
grant execute on function public.get_relationship_points_state(uuid) to authenticated;

create or replace function public.add_relationship_points(target_relationship_id uuid,target_delta integer,target_reason text)
returns jsonb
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
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  else raise exception 'A defined Top/Sub relationship is required'; end if;
  if auth.uid()<>top_id then raise exception 'Only Top may award or deduct points'; end if;
  if (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) not in ('sub','slave') then
    raise exception 'The point recipient must hold the Sub/Slave role';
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
$$;
revoke all on function public.add_relationship_points(uuid,integer,text) from public,anon;
grant execute on function public.add_relationship_points(uuid,integer,text) to authenticated;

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

create or replace function public.revoke_relationship_point_action(target_action_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  action_row public.relationship_point_actions%rowtype;
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into action_row from public.relationship_point_actions a where a.id=target_action_id for update;
  if not found or action_row.action_type<>'punishment' or action_row.revoked_at is not null then
    raise exception 'An active punishment was not found';
  end if;
  select * into rel from public.relationships r where r.id=action_row.relationship_id for update;
  if not found or rel.status<>'active'
     or not ((rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
          or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')) then
    raise exception 'Only Top may revoke a punishment in an active relationship';
  end if;
  update public.relationship_point_actions set revoked_at=clock_timestamp() where id=target_action_id;
  if action_row.action_code='skammekrog' and rel.submissive_silenced_until=action_row.expires_at then
    update public.relationships set submissive_silenced_until=null where id=rel.id;
  end if;
  return true;
end;
$$;
revoke all on function public.revoke_relationship_point_action(uuid) from public,anon;
grant execute on function public.revoke_relationship_point_action(uuid) to authenticated;

create or replace function public.record_relationship_control_pause()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  remaining integer;
begin
  if old.status='active' and new.status='paused' then
    insert into public.relationship_control_pause_periods(relationship_id,paused_at)
    values(new.id,clock_timestamp());
    remaining:=case when old.submissive_silenced_until>clock_timestamp()
      then greatest(0,ceil(extract(epoch from old.submissive_silenced_until-clock_timestamp()))::integer) else null end;
    update public.relationships
      set submissive_silence_remaining_seconds=remaining,
          submissive_silenced_until=null
    where id=new.id;
    update public.relationship_point_actions
      set paused_at=clock_timestamp(),
          remaining_seconds=greatest(0,ceil(extract(epoch from expires_at-clock_timestamp()))::integer),
          expires_at=null
    where relationship_id=new.id and revoked_at is null and paused_at is null
      and expires_at>clock_timestamp();
  elsif old.status='paused' and new.status='active' then
    update public.relationship_control_pause_periods
      set resumed_at=clock_timestamp()
    where relationship_id=new.id and resumed_at is null;
    update public.relationships
      set submissive_silenced_until=case
        when submissive_silence_remaining_seconds is not null
          then clock_timestamp()+make_interval(secs=>submissive_silence_remaining_seconds)
        else null end,
        submissive_silence_remaining_seconds=null
    where id=new.id;
    update public.relationship_point_actions
      set expires_at=clock_timestamp()+make_interval(secs=>remaining_seconds),
          paused_at=null,remaining_seconds=null
    where relationship_id=new.id and revoked_at is null and paused_at is not null;
  elsif new.status='ended' and old.status in ('active','paused') then
    if old.status='paused' then
      update public.relationship_control_pause_periods
        set resumed_at=clock_timestamp()
      where relationship_id=new.id and resumed_at is null;
    end if;
    update public.relationship_point_actions set revoked_at=clock_timestamp()
      where relationship_id=new.id and revoked_at is null;
    update public.relationships
      set submissive_silenced_until=null,submissive_silence_remaining_seconds=null
    where id=new.id;
  end if;
  return new;
end;
$$;
drop trigger if exists record_relationship_control_pause on public.relationships;
create trigger record_relationship_control_pause
after update of status on public.relationships
for each row execute function public.record_relationship_control_pause();
revoke all on function public.record_relationship_control_pause() from public,anon,authenticated;

-- Either participant may always pause. Resume remains governed by the existing
-- Top-controlled rule; either participant may always end the relationship.
create or replace function public.guard_relationship_state()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op='INSERT' then
    if new.initiator_id<>auth.uid() or new.status<>'pending'
       or new.accepted_at is not null or new.ended_at is not null then
      raise exception 'Relationship invitations must be created by the initiator in pending state';
    end if;
    return new;
  end if;
  if new.id is distinct from old.id or new.initiator_id is distinct from old.initiator_id
     or new.invitee_id is distinct from old.invitee_id or new.created_at is distinct from old.created_at then
    raise exception 'Relationship identity is immutable';
  end if;
  if new.initiator_relation_role is distinct from old.initiator_relation_role
     or new.invitee_relation_role is distinct from old.invitee_relation_role then
    if old.status='active' and new.status='active' then
      if not exists(select 1 from public.relationship_role_change_requests q
        where q.relationship_id=old.id and q.status='approved' and q.responded_by=auth.uid()
          and q.requested_by<>auth.uid() and q.applied_at is null
          and q.requested_initiator_role=new.initiator_relation_role
          and q.requested_invitee_role=new.invitee_relation_role) then
        raise exception 'A role change requires explicit approval by the other participant';
      end if;
    elsif old.status<>'pending' or new.status not in ('active','counter_proposed') or auth.uid()<>old.invitee_id then
      raise exception 'Only the invitee may set the final role pairing while accepting';
    end if;
  end if;
  if new.status=old.status then
    if new.accepted_at is distinct from old.accepted_at or new.ended_at is distinct from old.ended_at then
      raise exception 'Relationship timestamps are system-managed';
    end if;
    if (new.initiator_relation_role is distinct from old.initiator_relation_role
        or new.invitee_relation_role is distinct from old.invitee_relation_role) and old.status<>'active' then
      raise exception 'Relationship roles cannot change without an explicit response';
    end if;
    return new;
  end if;
  if old.status='pending' and new.status='active' then
    if auth.uid()<>old.invitee_id then raise exception 'Only the invitee can accept a relationship invitation'; end if;
    new.accepted_at:=now(); new.ended_at:=null;
  elsif old.status='pending' and new.status='counter_proposed' then
    if auth.uid()<>old.invitee_id then raise exception 'Only the invitee can counter a relationship invitation'; end if;
    new.accepted_at:=null; new.ended_at:=null;
  elsif old.status='counter_proposed' and new.status='active' then
    if auth.uid()<>old.initiator_id then raise exception 'Only the original proposer can accept a counterproposal'; end if;
    new.accepted_at:=now(); new.ended_at:=null;
  elsif old.status='pending' and new.status='declined' then
    if auth.uid()<>old.invitee_id then raise exception 'Only the invitee can decline a relationship invitation'; end if;
    new.accepted_at:=null; new.ended_at:=now();
  elsif old.status='counter_proposed' and new.status='declined' then
    if auth.uid() not in (old.initiator_id,old.invitee_id) then raise exception 'Only a relationship participant can decline a counterproposal'; end if;
    new.accepted_at:=null; new.ended_at:=now();
  elsif old.status='pending' and new.status='cancelled' then
    if auth.uid()<>old.initiator_id then raise exception 'Only the initiator can cancel a pending relationship invitation'; end if;
    new.accepted_at:=null; new.ended_at:=now();
  elsif old.status='active' and new.status='paused' then
    if auth.uid() not in (old.initiator_id,old.invitee_id) then raise exception 'Only a relationship participant can pause it'; end if;
  elsif old.status='active' and new.status='ended' then
    if auth.uid() not in (old.initiator_id,old.invitee_id) then raise exception 'Only a relationship participant can end it'; end if;
    new.ended_at:=now();
  elsif old.status='paused' and new.status='active' then
    if auth.uid() not in (old.initiator_id,old.invitee_id) then raise exception 'Only a relationship participant can resume it'; end if;
    if not ((auth.uid()=old.initiator_id and old.initiator_relation_role='dominant')
      or (auth.uid()=old.invitee_id and old.invitee_relation_role='dominant')
      or (coalesce(old.initiator_relation_role,'undefined')='undefined'
        and coalesce(old.invitee_relation_role,'undefined')='undefined' and auth.uid() in (old.initiator_id,old.invitee_id))) then
      raise exception 'Only the assigned Top or a participant in an undecided relationship may resume it';
    end if;
    new.ended_at:=null;
  elsif old.status='paused' and new.status='ended' then
    if auth.uid() not in (old.initiator_id,old.invitee_id) then raise exception 'Only a relationship participant can end it'; end if;
    new.ended_at:=now();
  else
    raise exception 'Invalid relationship state transition';
  end if;
  return new;
end;
$$;
revoke all on function public.guard_relationship_state() from public,anon,authenticated;

-- Tighten the existing chat controls: only the assigned Top can configure them.
create or replace function public.update_submissive_chat_controls(
  target_relationship_id uuid,
  target_message_limit smallint
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
$$;

create or replace function public.set_submissive_chat_silence(
  target_relationship_id uuid,
  target_duration_minutes integer
)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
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
$$;

create table if not exists public.relationship_ask_requests (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  conversation_id uuid not null references public.chat_conversations(id) on delete cascade,
  requester_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','allowed','declined','expired','consumed','cancelled')),
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null,
  responded_by uuid references auth.users(id) on delete set null,
  responded_at timestamptz,
  response_note text check (response_note is null or char_length(btrim(response_note))<=240),
  grant_type text check (grant_type is null or grant_type in ('single_message','time_window')),
  grant_expires_at timestamptz,
  messages_remaining smallint,
  constraint relationship_ask_request_grant_state check (
    (status='allowed' and grant_type is not null and grant_expires_at is not null
      and ((grant_type='single_message' and messages_remaining is not distinct from 1)
        or (grant_type='time_window' and messages_remaining is null)))
    or (status not in ('allowed','consumed') and grant_type is null and grant_expires_at is null and messages_remaining is null)
    or (status='consumed' and grant_type='single_message' and grant_expires_at is not null and messages_remaining is not distinct from 0)
  )
);
create unique index if not exists relationship_ask_one_pending
  on public.relationship_ask_requests(relationship_id) where status='pending';
create index if not exists relationship_ask_requester_history
  on public.relationship_ask_requests(relationship_id,requester_id,created_at desc);
alter table public.relationship_ask_requests enable row level security;
drop policy if exists relationship_ask_requests_read on public.relationship_ask_requests;
create policy relationship_ask_requests_read on public.relationship_ask_requests
  for select to authenticated using (public.is_relationship_participant(relationship_id));
drop policy if exists relationship_ask_requests_update on public.relationship_ask_requests;
create policy relationship_ask_requests_update on public.relationship_ask_requests
  for update to authenticated using (public.is_relationship_participant(relationship_id))
  with check (public.is_relationship_participant(relationship_id));
revoke all on public.relationship_ask_requests from public,anon,authenticated;
grant select,update on public.relationship_ask_requests to authenticated;

create or replace function public.guard_relationship_ask_request()
returns trigger
language plpgsql
set search_path = ''
as $$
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
    if not found or rel.status<>'active' then raise exception 'An active relationship is required'; end if;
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
$$;
drop trigger if exists relationship_ask_request_guard on public.relationship_ask_requests;
create trigger relationship_ask_request_guard
before insert or update on public.relationship_ask_requests
for each row execute function public.guard_relationship_ask_request();
revoke all on function public.guard_relationship_ask_request() from public,anon,authenticated;

create or replace function public.request_permission_to_ask(target_conversation_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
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
  if not found or rel.status<>'active' or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then raise exception 'The relationship must be active and age-verified'; end if;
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
$$;
revoke all on function public.request_permission_to_ask(uuid) from public,anon;
grant execute on function public.request_permission_to_ask(uuid) to authenticated;

create or replace function public.respond_permission_to_ask(
  target_request_id uuid,target_decision text,target_grant_type text default null,
  target_grant_minutes integer default null,target_response_note text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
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
  if not found or rel.status<>'active' then raise exception 'An active relationship is required'; end if;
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
$$;
revoke all on function public.respond_permission_to_ask(uuid,text,text,integer,text) from public,anon;
grant execute on function public.respond_permission_to_ask(uuid,text,text,integer,text) to authenticated;

create or replace function public.guard_chat_message_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  relationship_row public.relationships%rowtype;
  other_user_id uuid;
  my_relationship_role text;
  dominant_user_id uuid;
  message_limit integer;
  base_message_limit integer;
  extra_messages integer:=0;
  lowered_limit integer;
  silence_until timestamptz;
  last_dominant_message_at timestamptz;
  submissive_messages_since_reply integer;
  settings jsonb;
  ask_grant public.relationship_ask_requests%rowtype;
begin
  if new.sender_id is distinct from auth.uid() then raise exception 'Messages must be sent by the authenticated participant'; end if;
  select * into conversation_row from public.chat_conversations c where c.id=new.conversation_id for update;
  if not found or conversation_row.status<>'active'
     or auth.uid() not in (conversation_row.requester_id,conversation_row.recipient_id) then
    raise exception 'An active chat conversation is required';
  end if;
  select * into relationship_row from public.relationships r
    where r.id=conversation_row.relationship_id and auth.uid() in (r.initiator_id,r.invitee_id)
      and conversation_row.requester_id in (r.initiator_id,r.invitee_id)
      and conversation_row.recipient_id in (r.initiator_id,r.invitee_id)
    for update;
  if not found or relationship_row.status<>'active' then
    raise exception 'The relationship must be active to send messages';
  end if;
  other_user_id:=case when auth.uid()=conversation_row.requester_id then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then raise exception 'Chat eligibility or consent changed'; end if;
  my_relationship_role:=case when auth.uid()=relationship_row.initiator_id then relationship_row.initiator_relation_role else relationship_row.invitee_relation_role end;

  if my_relationship_role in ('sub','slave') then
    silence_until:=relationship_row.submissive_silenced_until;
    if silence_until is not null and silence_until>clock_timestamp() then
      raise exception 'Chat is paused until %',silence_until;
    end if;

    settings:=public.current_relationship_control_settings(relationship_row.id);
    if coalesce((settings#>>'{ask_permission,enabled}')::boolean,false) then
      select * into ask_grant from public.relationship_ask_requests q
        where q.relationship_id=relationship_row.id and q.requester_id=auth.uid()
          and q.status='allowed' and q.grant_expires_at>clock_timestamp()
          and (q.grant_type='time_window' or q.messages_remaining>0)
        order by q.responded_at desc limit 1 for update;
      if not found then
        raise exception 'Anmod om tilladelse til at spørge, før du sender fri tekst';
      end if;
      if ask_grant.grant_type='single_message' then
        update public.relationship_ask_requests set status='consumed',messages_remaining=0 where id=ask_grant.id;
      end if;
    end if;

    base_message_limit:=relationship_row.submissive_message_limit;
    select coalesce(sum((a.action_config->>'count')::integer),0)::integer into extra_messages
      from public.relationship_point_actions a
      where a.relationship_id=relationship_row.id and a.subject_id=auth.uid()
        and a.action_code='extra_messages' and a.revoked_at is null
        and a.paused_at is null and a.expires_at>clock_timestamp();
    select min((a.action_config->>'limit')::integer) into lowered_limit
      from public.relationship_point_actions a
      where a.relationship_id=relationship_row.id and a.subject_id=auth.uid()
        and a.action_code='lower_message_limit' and a.revoked_at is null
        and a.paused_at is null and a.expires_at>clock_timestamp();
    message_limit:=case when base_message_limit is null then null else base_message_limit+extra_messages end;
    if lowered_limit is not null then message_limit:=least(coalesce(message_limit,lowered_limit),lowered_limit); end if;
    if message_limit is not null then
      dominant_user_id:=case when relationship_row.initiator_relation_role='dominant' then relationship_row.initiator_id else relationship_row.invitee_id end;
      select max(m.created_at) into last_dominant_message_at from public.chat_messages m
        where m.conversation_id=conversation_row.id and m.sender_id=dominant_user_id;
      select count(*)::integer into submissive_messages_since_reply from public.chat_messages m
        where m.conversation_id=conversation_row.id and m.sender_id=auth.uid()
          and (last_dominant_message_at is null or m.created_at>last_dominant_message_at);
      if submissive_messages_since_reply>=message_limit then
        raise exception 'You have reached the consecutive message limit. Wait for the Dominant to reply.';
      end if;
    end if;
  end if;
  new.created_at:=clock_timestamp();
  return new;
end;
$$;
revoke all on function public.guard_chat_message_insert() from public,anon,authenticated;

-- Existing owner-controlled gallery access remains revocable by its owner.
-- A Top-applied lock is an additional relationship-scoped read restriction.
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
revoke all on function public.can_view_private_gallery(uuid,uuid) from public,anon;
grant execute on function public.can_view_private_gallery(uuid,uuid) to authenticated;

create or replace function public.get_online_status(p_user_ids uuid[])
returns table(user_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  with requested as(
    select distinct requested_id as id from unnest(coalesce(p_user_ids,array[]::uuid[])) as requested_id
    where requested_id is not null limit 100
  )
  select target.id
  from requested target
  join public.user_presence presence on presence.user_id=target.id and presence.last_heartbeat_at>now()-interval '90 seconds'
  where auth.uid() is not null and public.is_age_verified(auth.uid()) and target.id<>auth.uid()
    and public.is_age_verified(target.id) and public.has_active_profile_consent(target.id)
    and not exists(select 1 from public.blocks b where (b.blocker_id=auth.uid() and b.blocked_id=target.id) or (b.blocker_id=target.id and b.blocked_id=auth.uid()))
    and exists(
      select 1 from public.relationships r
      join public.relationship_presence_preferences pref on pref.relationship_id=r.id and pref.visible_user_id=target.id and pref.enabled=true
      where r.status='active'
        and ((r.initiator_id=auth.uid() and r.invitee_id=target.id) or (r.initiator_id=target.id and r.invitee_id=auth.uid()))
        and ((r.initiator_id=target.id and r.initiator_relation_role in ('dominant','undefined')) or (r.invitee_id=target.id and r.invitee_relation_role in ('dominant','undefined')))
        and not (
          public.has_active_relationship_point_action(r.id,auth.uid(),'hide_online')
          and (
            (r.initiator_id=auth.uid() and r.initiator_relation_role in ('sub','slave')
              and r.invitee_id=target.id and r.invitee_relation_role='dominant')
            or
            (r.invitee_id=auth.uid() and r.invitee_relation_role in ('sub','slave')
              and r.initiator_id=target.id and r.initiator_relation_role='dominant')
          )
        )
    );
$$;
revoke all on function public.get_online_status(uuid[]) from public,anon;
grant execute on function public.get_online_status(uuid[]) to authenticated;

-- Extend the notification allow-list for point thresholds and ask requests.
alter table public.notifications drop constraint if exists notifications_event_type_check;
alter table public.notifications add constraint notifications_event_type_check check (event_type in (
  'connect_interest','connect_request','connect_counterproposal','connect_response',
  'role_change','role_change_response','ruleset_request','ruleset_request_response','ruleset_proposal','ruleset_change_request','ruleset_response',
  'roulette_task','roulette_task_response','safety_signal',
  'permission_request','permission_response','schedule_proposal','schedule_response',
  'points_threshold','ask_permission_request','ask_permission_response'
));
create or replace function public.enqueue_notification(
  target_recipient_id uuid,target_actor_id uuid,target_relationship_id uuid,target_conversation_id uuid,
  target_event_type text,target_title text,target_body text,target_tab text,
  target_source_table text,target_source_id uuid,target_event_key text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if target_recipient_id is null or target_recipient_id=target_actor_id
     or target_event_type not in (
       'connect_interest','connect_request','connect_counterproposal','connect_response',
       'role_change','role_change_response','ruleset_request','ruleset_request_response','ruleset_proposal','ruleset_change_request','ruleset_response',
       'roulette_task','roulette_task_response','safety_signal',
       'permission_request','permission_response','schedule_proposal','schedule_response',
       'points_threshold','ask_permission_request','ask_permission_response'
     )
     or target_tab not in ('connect','dynamic') or target_event_key is null then return; end if;
  insert into public.notifications(recipient_id,actor_id,relationship_id,conversation_id,event_type,title,body,target_tab,source_table,source_id,event_key)
  values(target_recipient_id,target_actor_id,target_relationship_id,target_conversation_id,target_event_type,target_title,target_body,target_tab,target_source_table,target_source_id,target_event_key)
  on conflict(event_key) do nothing;
end;
$$;
revoke all on function public.enqueue_notification(uuid,uuid,uuid,uuid,text,text,text,text,text,uuid,text) from public,anon,authenticated;

-- Keep both participants' control panels live without granting write access.
alter publication supabase_realtime add table
  public.relationship_point_entries,
  public.relationship_point_threshold_events,
  public.relationship_point_actions,
  public.relationship_ask_requests;

comment on column public.relationship_rulesets.control_settings is
  'Point system and permission-to-ask settings. Only the assigned Top can edit a draft; settings apply only after the assigned Sub/Slave accepts the ruleset.';

 
-- A fixed help request is a separate safety action, not a chat message. It is
-- therefore available even when ordinary text is locked by Skammekrog or ask mode.
create or replace function public.request_chat_help(target_conversation_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  conv public.chat_conversations%rowtype;
  rel public.relationships%rowtype;
  recipient uuid;
  recent_help timestamptz;
  event_key_value text;
  notification_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into conv from public.chat_conversations c
    where c.id=target_conversation_id and c.status='active'
      and auth.uid() in (c.requester_id,c.recipient_id)
    for update;
  if not found then raise exception 'An active relationship chat is required'; end if;
  select * into rel from public.relationships r
    where r.id=conv.relationship_id and r.status in ('active','paused')
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and conv.requester_id in (r.initiator_id,r.invitee_id)
      and conv.recipient_id in (r.initiator_id,r.invitee_id)
    for update;
  if not found then raise exception 'The relationship is not available for a help request'; end if;
  recipient:=case when auth.uid()=conv.requester_id then conv.recipient_id else conv.requester_id end;
  if exists(select 1 from public.blocks b where
    (b.blocker_id=auth.uid() and b.blocked_id=recipient)
    or (b.blocker_id=recipient and b.blocked_id=auth.uid())) then
    raise exception 'The relationship is blocked';
  end if;
  select max(n.created_at) into recent_help
    from public.notifications n
    where n.relationship_id=rel.id and n.actor_id=auth.uid()
      and n.recipient_id=recipient and n.event_type='safety_signal'
      and n.created_at>clock_timestamp()-interval '5 minutes';
  if recent_help is not null then raise exception 'Please wait before sending another help request'; end if;
  event_key_value:='chat-help:'||gen_random_uuid()::text;
  perform public.enqueue_notification(
    recipient,auth.uid(),rel.id,conv.id,'safety_signal',
    'Jeg har brug for hjælp',
    'Din relation beder om hjælp. Kontakt personen og afklar, hvad der er brug for.',
    'connect','chat_conversations',conv.id,event_key_value
  );
  select n.id into notification_id from public.notifications n where n.event_key=event_key_value;
  return notification_id;
end;
$$;
revoke all on function public.request_chat_help(uuid) from public,anon;
grant execute on function public.request_chat_help(uuid) to authenticated;
comment on function public.request_chat_help(uuid) is
  'Creates a rate-limited safety notification without inserting a chat message or bypassing chat restrictions.';
