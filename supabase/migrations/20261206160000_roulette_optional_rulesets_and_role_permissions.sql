-- Roulette is an independent spontaneous activity feature; DYNAMIC rulesets are optional.
-- Only the Dominant/top or undefined relation role may create Roulette rounds.
-- Submissive participants can still mark ready, accept/decline and stop activities.

drop trigger if exists roulette_sessions_ruleset_guard on public.roulette_sessions;
drop function if exists public.bind_roulette_ruleset();
alter table public.roulette_sessions drop column if exists ruleset_id;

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
  caller_relation_role text;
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
  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  if caller_relation_role not in ('dominant','undefined') then
    raise exception 'Only the Dominant or an undefined role may start Roulette';
  end if;
  insert into public.roulette_sessions(relationship_id,created_by,category,interaction_mode,display_mode)
  values(target_relationship_id,auth.uid(),target_category,target_mode,'shared')
  returning id into new_session_id;
  return new_session_id;
end;
$$;
revoke all on function public.create_roulette_session(uuid,text,text) from public,anon;
grant execute on function public.create_roulette_session(uuid,text,text) to authenticated;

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
  caller_relation_role text;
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
  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  if caller_relation_role <> 'dominant' then
    raise exception 'Only the Dominant may start private top-only Roulette';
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
  caller_relation_role text;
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
     then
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
  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  if caller_relation_role <> 'dominant' then
    raise exception 'Only the Dominant may confirm private top-only Roulette';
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

comment on table public.roulette_sessions is
  'Spontaneous Roulette rounds within a relationship. DYNAMIC rulesets are optional and do not gate Roulette.';
