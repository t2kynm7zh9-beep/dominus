-- Undecided participants have equal exploratory task rights.
-- A task can be proposed in either direction only while both relationship roles
-- remain undefined. Fixed relationships retain the Dominant -> Sub/Slave model.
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
    if not (
      (creator_role='dominant' and assignee_role in ('sub','slave'))
      or (creator_role='undefined' and assignee_role='undefined')
    ) then
      raise exception 'Tasks require a Dominant-to-Sub/Slave pairing or a mutually undecided relationship';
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
    if not (
      (creator_role='dominant' and assignee_role in ('sub','slave'))
      or (creator_role='undefined' and assignee_role='undefined')
    ) then
      raise exception 'The current relationship roles no longer permit this task';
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
