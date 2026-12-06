-- Enforce the roles agreed for this specific relationship.
-- Profile roles are discovery preferences and must never override relationship consent.

create or replace function public.guard_relationship_ruleset()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  creator_role text;
  recipient_role text;
begin
  if tg_op = 'INSERT' then
    if new.created_by <> auth.uid() or new.status <> 'draft'
       or new.proposed_at is not null or new.accepted_at is not null or new.responded_at is not null then
      raise exception 'A ruleset draft must be created by its author';
    end if;
    select * into rel from public.relationships r
    where r.id=new.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.assigned_to in (r.initiator_id,r.invitee_id)
      and new.assigned_to<>auth.uid();
    if not found then raise exception 'Rulesets require an active relationship and the other participant'; end if;
    if rel.initiator_id=new.created_by then
      creator_role:=rel.initiator_relation_role; recipient_role:=rel.invitee_relation_role;
    else
      creator_role:=rel.invitee_relation_role; recipient_role:=rel.initiator_relation_role;
    end if;
    if creator_role is distinct from 'dominant' or recipient_role is null or recipient_role not in ('sub','slave') then
      raise exception 'A ruleset can only be proposed by the relationship Dominant to its Sub or Slave';
    end if;
    return new;
  end if;
  if new.id<>old.id or new.relationship_id<>old.relationship_id or new.version<>old.version
     or new.created_by<>old.created_by or new.assigned_to<>old.assigned_to or new.created_at<>old.created_at then
    raise exception 'Ruleset identity is immutable';
  end if;
  if (new.title is distinct from old.title or new.answers is distinct from old.answers or new.document is distinct from old.document)
     and (auth.uid()<>old.created_by or old.status not in ('draft','changes_requested')) then
    raise exception 'Only the author may edit a draft or requested changes';
  end if;
  if new.status=old.status then
    if new.proposed_at is distinct from old.proposed_at or new.accepted_at is distinct from old.accepted_at
       or new.responded_at is distinct from old.responded_at then
      raise exception 'Ruleset timestamps are system-managed';
    end if;
    new.updated_at:=now(); return new;
  end if;
  if old.status='draft' and new.status in ('proposed','withdrawn') then
    if auth.uid()<>old.created_by then raise exception 'Only the author may submit or withdraw a ruleset'; end if;
    if new.status='proposed' then new.proposed_at:=now(); end if;
  elsif old.status='proposed' and new.status in ('accepted','declined','changes_requested') then
    if auth.uid()<>old.assigned_to then raise exception 'Only the recipient may respond to a proposed ruleset'; end if;
    if new.status='accepted' then
      select * into rel from public.relationships r where r.id=old.relationship_id for update;
      if not found or rel.status<>'active'
         or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then
        raise exception 'Rulesets can only be accepted in an active, age-verified relationship';
      end if;
      new.accepted_at:=now();
    else new.responded_at:=now(); end if;
  elsif old.status='proposed' and new.status='withdrawn' then
    if auth.uid()<>old.created_by then raise exception 'Only the author may withdraw a proposed ruleset'; end if;
    new.proposed_at:=null;
  elsif old.status='changes_requested' and new.status in ('proposed','withdrawn') then
    if auth.uid()<>old.created_by then raise exception 'Only the author may revise or withdraw a ruleset'; end if;
    if new.status='proposed' then new.proposed_at:=now(); new.responded_at:=null; end if;
  else raise exception 'Invalid ruleset state transition';
  end if;
  new.updated_at:=now(); return new;
end;
$$;

create or replace function public.guard_relationship_ruleset_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  requester_role text;
  recipient_role text;
begin
  if tg_op='INSERT' then
    if new.requested_by<>auth.uid() or new.status<>'pending' or new.responded_at is not null then
      raise exception 'Ruleset requests must be created by the requesting participant';
    end if;
    select * into rel from public.relationships r where r.id=new.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id) and new.requested_from in (r.initiator_id,r.invitee_id)
      and new.requested_from<>auth.uid();
    if not found then raise exception 'An active relationship is required'; end if;
    if rel.initiator_id=new.requested_by then
      requester_role:=rel.initiator_relation_role; recipient_role:=rel.invitee_relation_role;
    else requester_role:=rel.invitee_relation_role; recipient_role:=rel.initiator_relation_role; end if;
    if requester_role is null or requester_role not in ('sub','slave') or recipient_role is distinct from 'dominant' then
      raise exception 'Only the relationship Sub or Slave can request a ruleset from its Dominant';
    end if;
    return new;
  end if;
  if new.id<>old.id or new.relationship_id<>old.relationship_id or new.requested_by<>old.requested_by
     or new.requested_from<>old.requested_from or new.mode<>old.mode or new.created_at<>old.created_at then
    raise exception 'Ruleset request identity is immutable';
  end if;
  if new.status=old.status then
    if new.responded_at is distinct from old.responded_at then raise exception 'Ruleset request timestamps are system-managed'; end if;
    return new;
  end if;
  if old.status='pending' and new.status in ('accepted','declined') then
    if auth.uid()<>old.requested_from then raise exception 'Only the relationship Dominant can respond to a ruleset request'; end if;
    if new.status='accepted' then
      select * into rel from public.relationships r where r.id=old.relationship_id for update;
      if not found or rel.status<>'active' or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then
        raise exception 'An active relationship with current age assurance for both participants is required';
      end if;
      if rel.initiator_id=old.requested_by then
        requester_role:=rel.initiator_relation_role; recipient_role:=rel.invitee_relation_role;
      else requester_role:=rel.invitee_relation_role; recipient_role:=rel.initiator_relation_role; end if;
      if requester_role is null or requester_role not in ('sub','slave') or recipient_role is distinct from 'dominant' then
        raise exception 'The agreed relationship roles no longer permit this request';
      end if;
    end if;
    new.responded_at:=now();
  elsif old.status='pending' and new.status='cancelled' then
    if auth.uid()<>old.requested_by then raise exception 'Only the requester can cancel a ruleset request'; end if;
    new.responded_at:=now();
  else raise exception 'Invalid ruleset request state transition';
  end if;
  return new;
end;
$$;

revoke all on function public.guard_relationship_ruleset() from public, anon, authenticated;
revoke all on function public.guard_relationship_ruleset_request() from public, anon, authenticated;


-- Top-only physical Roulette must use the roles accepted for this relationship,
-- not the participants' global profile preferences.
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
  my_relation_role text;
  new_session_id uuid;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise') then
    raise exception 'Invalid Roulette category';
  end if;
  select * into rel from public.relationships r where r.id=target_relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  my_relation_role:=case when rel.initiator_id=auth.uid() then rel.initiator_relation_role else rel.invitee_relation_role end;
  if my_relation_role is distinct from 'dominant' then
    raise exception 'Only the relationship Dominant may start a top-only physical round';
  end if;
  if not exists (
    select 1 from public.relationship_rulesets rs
    where rs.relationship_id=target_relationship_id and rs.mode='in_person' and rs.status='accepted'
      and rs.hide_after_acceptance=true and rs.concrete_rules <> '{}'::jsonb and rs.created_by=auth.uid()
      and rs.version=(select max(latest.version) from public.relationship_rulesets latest
        where latest.relationship_id=rs.relationship_id and latest.mode='in_person')
  ) then raise exception 'An accepted physical ruleset with top-only display must be in place'; end if;
  select * into chosen from public.roulette_activity_pool p
  where p.category=target_category and p.active=true and p.mode in ('in_person','hybrid')
  order by random() limit 1;
  if not found then raise exception 'No physical Roulette activities in this category'; end if;
  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,duration_minutes,intensity,mode,
    completion_criteria,revealed_at,resolved_at,interaction_mode,display_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,chosen.title,chosen.description,
    chosen.duration_minutes,chosen.intensity,chosen.mode,chosen.completion_criteria,now(),null,'in_person','top_only'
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
  my_relation_role text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid decision'; end if;
  select * into session_row from public.roulette_sessions s where s.id=target_session_id for update;
  if not found or session_row.created_by<>auth.uid() or session_row.display_mode<>'top_only'
     or session_row.interaction_mode<>'in_person' or session_row.status<>'revealed' then
    raise exception 'Private physical Roulette result not found';
  end if;
  select * into rel from public.relationships r where r.id=session_row.relationship_id for update;
  if not found or rel.status<>'active' or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or not public.is_age_verified(rel.initiator_id) or not public.is_age_verified(rel.invitee_id) then
    raise exception 'An active, age-verified relationship is required';
  end if;
  my_relation_role:=case when rel.initiator_id=auth.uid() then rel.initiator_relation_role else rel.invitee_relation_role end;
  if my_relation_role is distinct from 'dominant' then
    raise exception 'Only the relationship Dominant may confirm a top-only physical result';
  end if;
  if not exists (
    select 1 from public.relationship_rulesets rs
    where rs.relationship_id=session_row.relationship_id and rs.mode='in_person' and rs.status='accepted'
      and rs.hide_after_acceptance=true and rs.concrete_rules <> '{}'::jsonb and rs.created_by=auth.uid()
      and rs.version=(select max(latest.version) from public.relationship_rulesets latest
        where latest.relationship_id=rs.relationship_id and latest.mode='in_person')
  ) then raise exception 'The accepted physical ruleset no longer permits top-only display'; end if;
  update public.roulette_sessions set status=target_decision,
    resolved_at=case when target_decision='declined' then now() else null end,
    top_only_confirmed_by=case when target_decision='accepted' then auth.uid() else null end,
    top_only_confirmed_at=case when target_decision='accepted' then now() else null end
  where id=target_session_id;
  return target_decision;
end;
$$;
revoke all on function public.confirm_top_only_roulette_session(uuid,text) from public,anon;
grant execute on function public.confirm_top_only_roulette_session(uuid,text) to authenticated;


-- Task creation and completion follow the accepted role pairing in this relationship.
create or replace function public.guard_relationship_task_state()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  creator_role text;
  assignee_role text;
begin
  if tg_op='INSERT' then
    if new.created_by<>auth.uid() or new.status<>'proposed'
       or new.accepted_at is not null or new.completed_at is not null
       or new.cancelled_at is not null or new.response_note is not null then
      raise exception 'Tasks must be created by the sender in proposed state';
    end if;
    select * into rel from public.relationships r
    where r.id=new.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.assigned_to in (r.initiator_id,r.invitee_id)
      and new.assigned_to<>auth.uid();
    if not found then raise exception 'Tasks require an active relationship and the other participant as assignee'; end if;
    if rel.initiator_id=new.created_by then
      creator_role:=rel.initiator_relation_role; assignee_role:=rel.invitee_relation_role;
    else creator_role:=rel.invitee_relation_role; assignee_role:=rel.initiator_relation_role; end if;
    if creator_role is distinct from 'dominant' or assignee_role is null or assignee_role not in ('sub','slave') then
      raise exception 'Only the relationship Dominant can assign a task to its Sub or Slave';
    end if;
    return new;
  end if;
  if new.id<>old.id or new.relationship_id<>old.relationship_id or new.created_by<>old.created_by
     or new.assigned_to<>old.assigned_to or new.title<>old.title
     or new.description is distinct from old.description or new.due_at is distinct from old.due_at
     or new.mode<>old.mode or new.intensity<>old.intensity or new.created_at<>old.created_at then
    raise exception 'Task content is immutable after creation';
  end if;
  if new.response_note is distinct from old.response_note and auth.uid()<>old.assigned_to then
    raise exception 'Only the assignee may add a response note';
  end if;
  if new.status in ('accepted','completed') then
    select * into rel from public.relationships r where r.id=old.relationship_id;
    if not found or rel.status<>'active' then
      raise exception 'Tasks can only be accepted or completed in an active relationship';
    end if;
    if rel.initiator_id=old.created_by then
      creator_role:=rel.initiator_relation_role; assignee_role:=rel.invitee_relation_role;
    else creator_role:=rel.invitee_relation_role; assignee_role:=rel.initiator_relation_role; end if;
    if creator_role is distinct from 'dominant' or assignee_role is null or assignee_role not in ('sub','slave') then
      raise exception 'The accepted relationship roles no longer permit this task';
    end if;
  end if;
  if new.status=old.status then
    if new.accepted_at is distinct from old.accepted_at or new.completed_at is distinct from old.completed_at
       or new.cancelled_at is distinct from old.cancelled_at then
      raise exception 'Task timestamps are system-managed';
    end if;
    return new;
  end if;
  if old.status='proposed' and new.status in ('accepted','declined') then
    if auth.uid()<>old.assigned_to then raise exception 'Only the assignee can accept or decline a task'; end if;
    if new.status='accepted' then new.accepted_at:=now(); end if;
  elsif old.status='proposed' and new.status='cancelled' then
    if auth.uid()<>old.created_by then raise exception 'Only the sender can cancel a proposed task'; end if;
    new.cancelled_at:=now();
  elsif old.status='accepted' and new.status='completed' then
    if auth.uid()<>old.assigned_to then raise exception 'Only the assignee can mark a task completed'; end if;
    new.completed_at:=now();
  elsif old.status='accepted' and new.status='cancelled' then
    if auth.uid() not in (old.created_by,old.assigned_to) then raise exception 'Only a task participant can cancel an accepted task'; end if;
    new.cancelled_at:=now();
  else raise exception 'Invalid task state transition';
  end if;
  return new;
end;
$$;
