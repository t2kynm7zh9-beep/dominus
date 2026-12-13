-- Dominant-led Roulette: the Dominant can spin without the submissive
-- being online or marking readiness. The result is revealed to both participants;
-- the Dominant's explicit approval is recorded separately from the Slave's decision.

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
  chosen public.roulette_activity_pool%rowtype;
  new_session_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise')
     or target_mode not in ('remote','in_person') then
    raise exception 'Invalid Roulette category or context';
  end if;

  select * into rel
  from public.relationships r
  where r.id = target_relationship_id
  for update;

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
    raise exception 'Only the Dominant may spin a Dominant-led Roulette round';
  end if;

  select * into chosen
  from public.roulette_activity_pool p
  where p.category = target_category
    and p.active = true
    and p.mode in (target_mode,'hybrid')
  order by random()
  limit 1;

  if not found then
    raise exception 'No Roulette activities available for this category and context';
  end if;

  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,
    duration_minutes,intensity,mode,completion_criteria,revealed_at,resolved_at,
    interaction_mode,display_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,
    chosen.title,chosen.description,chosen.duration_minutes,chosen.intensity,
    chosen.mode,chosen.completion_criteria,now(),null,target_mode,'shared'
  )
  returning id into new_session_id;

  return new_session_id;
end;
$$;

revoke all on function public.create_dominant_roulette_session(uuid,text,text) from public,anon;
grant execute on function public.create_dominant_roulette_session(uuid,text,text) to authenticated;

comment on function public.create_dominant_roulette_session(uuid,text,text) is
  'Lets the Dominant spin without the other participant being online. Reveals the result to both participants; the Dominant must explicitly approve it and the assignee may independently accept or decline.';
