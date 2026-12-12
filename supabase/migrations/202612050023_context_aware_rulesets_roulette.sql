-- Context-aware rulesets and Roulette: Remote vs in-person.
-- Top-only physical sessions are visible only to the Dominant who created them.
-- A top-only spin requires a previously accepted in-person ruleset that the
-- recipient agreed could be hidden after acceptance. Shared Roulette remains usable
-- without a ruleset; both participants still accept each revealed activity.

alter table public.relationship_rulesets
  add column if not exists mode text not null default 'remote'
    check (mode in ('remote','in_person')),
  add column if not exists concrete_rules jsonb not null default '{}'::jsonb,
  add column if not exists hide_after_acceptance boolean not null default false;

alter table public.relationship_rulesets
  add constraint relationship_rulesets_concrete_rules_shape check (
    concrete_rules = '{}'::jsonb
    or (
      jsonb_typeof(concrete_rules) = 'object'
      and concrete_rules ?& array['greeting','form_of_address','posture','checkin','task_scope']
      and (concrete_rules - array['greeting','form_of_address','posture','checkin','task_scope']::text[]) = '{}'::jsonb
      and jsonb_typeof(concrete_rules->'greeting') = 'string'
      and jsonb_typeof(concrete_rules->'form_of_address') = 'string'
      and jsonb_typeof(concrete_rules->'posture') = 'string'
      and jsonb_typeof(concrete_rules->'checkin') = 'string'
      and jsonb_typeof(concrete_rules->'task_scope') = 'string'
      and char_length(btrim(concrete_rules->>'greeting')) between 1 and 120
      and char_length(btrim(concrete_rules->>'form_of_address')) between 1 and 120
      and char_length(btrim(concrete_rules->>'posture')) between 1 and 120
      and char_length(btrim(concrete_rules->>'checkin')) between 1 and 120
      and char_length(btrim(concrete_rules->>'task_scope')) between 1 and 120
    )
  ),
  add constraint relationship_rulesets_hide_only_physical check (
    not hide_after_acceptance or mode = 'in_person'
  );

create or replace function public.guard_relationship_ruleset_context()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.mode not in ('remote','in_person')
       or (new.hide_after_acceptance and new.mode <> 'in_person')
       or (new.concrete_rules <> '{}'::jsonb and (
         jsonb_typeof(new.concrete_rules) <> 'object'
         or not (new.concrete_rules ?& array['greeting','form_of_address','posture','checkin','task_scope'])
         or (new.concrete_rules - array['greeting','form_of_address','posture','checkin','task_scope']::text[]) <> '{}'::jsonb
         or jsonb_typeof(new.concrete_rules->'greeting') <> 'string'
         or jsonb_typeof(new.concrete_rules->'form_of_address') <> 'string'
         or jsonb_typeof(new.concrete_rules->'posture') <> 'string'
         or jsonb_typeof(new.concrete_rules->'checkin') <> 'string'
         or jsonb_typeof(new.concrete_rules->'task_scope') <> 'string'
         or char_length(btrim(new.concrete_rules->>'greeting')) not between 1 and 120
         or char_length(btrim(new.concrete_rules->>'form_of_address')) not between 1 and 120
         or char_length(btrim(new.concrete_rules->>'posture')) not between 1 and 120
         or char_length(btrim(new.concrete_rules->>'checkin')) not between 1 and 120
         or char_length(btrim(new.concrete_rules->>'task_scope')) not between 1 and 120
       )) then
      raise exception 'Invalid ruleset mode or concrete rules';
    end if;
    return new;
  end if;

  if new.mode is distinct from old.mode
     or new.concrete_rules is distinct from old.concrete_rules then
    if auth.uid() <> old.created_by or old.status not in ('draft','changes_requested') then
      raise exception 'Only the author may edit context and concrete rules before resubmission';
    end if;
  end if;

  if new.hide_after_acceptance is distinct from old.hide_after_acceptance then
    if auth.uid() <> old.created_by
       or old.status not in ('draft','changes_requested')
       or old.mode <> 'in_person'
       or new.mode <> 'in_person' then
      raise exception 'Only the author may change physical post-acceptance visibility';
    end if;
  end if;

  return new;
end;
$$;

create trigger relationship_rulesets_context_guard
before insert or update on public.relationship_rulesets
for each row execute function public.guard_relationship_ruleset_context();

grant update (mode, concrete_rules, hide_after_acceptance) on public.relationship_rulesets to authenticated;

drop policy if exists "participants read relationship rulesets" on public.relationship_rulesets;
create policy "participants read visible relationship rulesets"
on public.relationship_rulesets for select to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and (
    status <> 'accepted'
    or not hide_after_acceptance
    or created_by = auth.uid()
  )
);

alter table public.roulette_sessions
  add column if not exists interaction_mode text not null default 'remote'
    check (interaction_mode in ('remote','in_person')),
  add column if not exists display_mode text not null default 'shared'
    check (display_mode in ('shared','top_only'));

alter table public.roulette_sessions
  add column if not exists top_only_confirmed_by uuid references auth.users(id),
  add column if not exists top_only_confirmed_at timestamptz,
  add constraint roulette_top_only_confirmation_pair check (
    (top_only_confirmed_by is null and top_only_confirmed_at is null)
    or (display_mode = 'top_only' and top_only_confirmed_by = created_by and top_only_confirmed_at is not null)
  );

alter table public.roulette_sessions
  add constraint roulette_top_only_is_physical check (
    display_mode <> 'top_only' or interaction_mode = 'in_person'
  );

drop policy if exists "participants read their roulette sessions" on public.roulette_sessions;
create policy "participants read shared or own private roulette sessions"
on public.roulette_sessions for select to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and (display_mode = 'shared' or created_by = auth.uid())
);

revoke all on function public.create_roulette_session(uuid,text) from public,anon,authenticated;
drop function if exists public.create_roulette_session(uuid,text);

create or replace function public.create_roulette_session(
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
  new_session_id uuid;
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise')
     or target_mode not in ('remote','in_person') then
    raise exception 'Invalid Roulette category or context';
  end if;
  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  insert into public.roulette_sessions(relationship_id,created_by,category,interaction_mode,display_mode)
  values(target_relationship_id,auth.uid(),target_category,target_mode,'shared')
  returning id into new_session_id;
  return new_session_id;
end;
$$;

revoke all on function public.create_roulette_session(uuid,text,text) from public,anon,authenticated;
grant execute on function public.create_roulette_session(uuid,text,text) to authenticated;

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
     or session_row.display_mode <> 'shared' then
    raise exception 'Shared Roulette session not found';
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

create or replace function public.create_top_only_roulette_session(
  target_relationship_id uuid,
  target_category text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  new_session_id uuid;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise') then
    raise exception 'Invalid Roulette category';
  end if;
  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'dominant'
  ) then
    raise exception 'Only the Dominant may start a top-only physical round';
  end if;
  if not exists (
    select 1 from public.relationship_rulesets rs
    where rs.relationship_id = target_relationship_id
      and rs.mode = 'in_person' and rs.status = 'accepted'
      and rs.hide_after_acceptance = true
      and rs.concrete_rules <> '{}'::jsonb
      and rs.created_by = auth.uid()
      and rs.version = (
        select max(rs_latest.version) from public.relationship_rulesets rs_latest
        where rs_latest.relationship_id = rs.relationship_id
          and rs_latest.mode = 'in_person'
          and rs_latest.status = 'accepted'
      )
  ) then
    raise exception 'An accepted physical ruleset with top-only display must be in place';
  end if;
  select * into chosen from public.roulette_activity_pool p
  where p.category = target_category and p.active = true
    and p.mode in ('in_person','hybrid')
  order by random() limit 1;
  if not found then raise exception 'No physical Roulette activities in this category'; end if;
  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,
    duration_minutes,intensity,mode,completion_criteria,revealed_at,resolved_at,
    interaction_mode,display_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,chosen.title,
    chosen.description,chosen.duration_minutes,chosen.intensity,chosen.mode,
    chosen.completion_criteria,now(),null,'in_person','top_only'
  ) returning id into new_session_id;
  return new_session_id;
end;
$$;

revoke all on function public.create_top_only_roulette_session(uuid,text) from public,anon;
grant execute on function public.create_top_only_roulette_session(uuid,text) to authenticated;


create or replace function public.confirm_top_only_roulette_session(
  target_session_id uuid,
  target_decision text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then
    raise exception 'Invalid decision';
  end if;
  select * into session_row from public.roulette_sessions s
  where s.id = target_session_id for update;
  if not found or session_row.created_by <> auth.uid()
     or session_row.display_mode <> 'top_only'
     or session_row.interaction_mode <> 'in_person'
     or session_row.status <> 'revealed'
     or not exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='dominant') then
    raise exception 'Private physical Roulette result not found';
  end if;
  select * into rel from public.relationships r
  where r.id=session_row.relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;
  if not exists (
    select 1 from public.relationship_rulesets rs
    where rs.relationship_id=session_row.relationship_id
      and rs.mode='in_person' and rs.status='accepted'
      and rs.hide_after_acceptance=true and rs.concrete_rules <> '{}'::jsonb and rs.created_by=auth.uid()
      and rs.version = (
        select max(rs_latest.version) from public.relationship_rulesets rs_latest
        where rs_latest.relationship_id = rs.relationship_id
          and rs_latest.mode = 'in_person'
          and rs_latest.status = 'accepted'
      )
  ) then
    raise exception 'The accepted physical ruleset no longer permits top-only display';
  end if;
  update public.roulette_sessions
  set status=target_decision,
      resolved_at=case when target_decision='declined' then now() else null end,
      top_only_confirmed_by=case when target_decision='accepted' then auth.uid() else null end,
      top_only_confirmed_at=case when target_decision='accepted' then now() else null end
  where id=target_session_id;
  return target_decision;
end;
$$;

revoke all on function public.confirm_top_only_roulette_session(uuid,text) from public,anon;
grant execute on function public.confirm_top_only_roulette_session(uuid,text) to authenticated;

-- Keep top-only sessions outside the shared two-person response/cancel RPCs.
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
  if not found or session_row.display_mode <> 'shared'
     or not public.is_relationship_participant(session_row.relationship_id) then
    raise exception 'Shared Roulette session not found';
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
     or (session_row.display_mode='top_only' and session_row.created_by<>auth.uid()) then
    raise exception 'Roulette session not found';
  end if;
  if session_row.status not in ('waiting','revealed') then return false; end if;
  update public.roulette_sessions set status='cancelled',resolved_at=now() where id=target_session_id;
  return true;
end;
$$;

create or replace function public.get_my_roulette_state(target_session_id uuid)
returns table(is_ready boolean, my_decision text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for share;
  if not found or not public.is_relationship_participant(session_row.relationship_id)
     or (session_row.display_mode='top_only' and session_row.created_by<>auth.uid()) then
    raise exception 'Roulette session not found';
  end if;
  return query select
    exists(select 1 from public.roulette_ready rr where rr.session_id=target_session_id and rr.user_id=auth.uid()),
    (select rp.decision from public.roulette_responses rp where rp.session_id=target_session_id and rp.user_id=auth.uid());
end;
$$;

revoke all on function public.respond_roulette(uuid,text) from public,anon;
revoke all on function public.cancel_roulette_session(uuid) from public,anon;
revoke all on function public.get_my_roulette_state(uuid) from public,anon;
grant execute on function public.respond_roulette(uuid,text) to authenticated;
grant execute on function public.cancel_roulette_session(uuid) to authenticated;
grant execute on function public.get_my_roulette_state(uuid) to authenticated;

create or replace function public.stop_roulette_session(target_session_id uuid)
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
  where s.id = target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if session_row.status <> 'accepted' then
    raise exception 'Only an accepted activity can be stopped';
  end if;
  update public.roulette_sessions set status='stopped',resolved_at=now()
  where id=target_session_id;
  return true;
end;
$$;

revoke all on function public.stop_roulette_session(uuid) from public,anon;
grant execute on function public.stop_roulette_session(uuid) to authenticated;

comment on column public.roulette_sessions.interaction_mode is
  'Context selected by the user: remote or in_person. The activity pool is filtered to this context or hybrid.';
comment on column public.roulette_sessions.display_mode is
  'shared requires the normal two-person ready/accept flow; top_only is a private physical session visible only to its Dominant creator.';


-- Let the non-viewing participant stop a private physical activity without
-- revealing its identifier or contents to that participant.
create or replace function public.stop_active_top_only_roulette_session(target_relationship_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not public.is_relationship_participant(target_relationship_id) then
    raise exception 'Active relationship not found';
  end if;
  select * into session_row
  from public.roulette_sessions s
  where s.relationship_id = target_relationship_id
    and s.display_mode = 'top_only'
    and s.status = 'accepted'
  order by s.created_at desc
  limit 1
  for update;
  if not found then return false; end if;
  update public.roulette_sessions
  set status = 'stopped', resolved_at = now()
  where id = session_row.id;
  return true;
end;
$$;

revoke all on function public.stop_active_top_only_roulette_session(uuid) from public,anon;
grant execute on function public.stop_active_top_only_roulette_session(uuid) to authenticated;
