-- Keep top-only physical Roulette bound to the latest accepted ruleset,
-- not merely the latest draft or proposed version.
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
