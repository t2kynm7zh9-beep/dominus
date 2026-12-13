-- Revalidate ruleset authority when roles change after a draft or proposal was created.
-- A participant who authored while both were Ubestemt must not retain Top-only
-- authoring/approval powers after becoming the assigned Sub/Slave.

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
  both_undecided boolean;
  content_changed boolean := false;
  must_validate_authority boolean := false;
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
      and new.assigned_to<>auth.uid()
    for update;
    if not found then raise exception 'Rulesets require an active relationship and the other participant'; end if;
    if rel.initiator_id=new.created_by then
      creator_role:=rel.initiator_relation_role; recipient_role:=rel.invitee_relation_role;
    else
      creator_role:=rel.invitee_relation_role; recipient_role:=rel.initiator_relation_role;
    end if;
    both_undecided := coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined';
    if not (
      (creator_role='dominant' and recipient_role in ('sub','slave'))
      or both_undecided
    ) then
      raise exception 'A ruleset can only be proposed by the assigned Top or by a participant in an undecided relationship';
    end if;
    return new;
  end if;

  if new.id is distinct from old.id
     or new.relationship_id is distinct from old.relationship_id
     or new.version is distinct from old.version
     or new.created_by is distinct from old.created_by
     or new.assigned_to is distinct from old.assigned_to
     or new.mode is distinct from old.mode
     or new.created_at is distinct from old.created_at then
    raise exception 'Ruleset identity is immutable';
  end if;

  content_changed :=
       new.title is distinct from old.title
       or new.answers is distinct from old.answers
       or new.questionnaire_answers is distinct from old.questionnaire_answers
       or new.structured_rules is distinct from old.structured_rules
       or new.concrete_rules is distinct from old.concrete_rules
       or new.document is distinct from old.document
       or new.hide_after_acceptance is distinct from old.hide_after_acceptance;

  if content_changed then
    if auth.uid() <> old.created_by or old.status not in ('draft','changes_requested') then
      raise exception 'Only the author may edit a draft or requested changes';
    end if;
    must_validate_authority := true;
  end if;

  if old.status in ('draft','changes_requested') and new.status='proposed' then
    if auth.uid()<>old.created_by then
      raise exception 'Only the author may submit or withdraw a ruleset';
    end if;
    must_validate_authority := true;
  end if;

  if old.status='proposed' and new.status in ('accepted','changes_requested') then
    if auth.uid()<>old.assigned_to then
      raise exception 'Only the recipient may respond to a proposed ruleset';
    end if;
    must_validate_authority := true;
  end if;

  if must_validate_authority then
    select * into rel from public.relationships r
    where r.id=old.relationship_id
    for update;
    if not found or rel.status<>'active'
       or not public.is_age_verified(rel.initiator_id)
       or not public.is_age_verified(rel.invitee_id) then
      if old.status='proposed' and new.status='accepted' then
        raise exception 'Rulesets can only be accepted in an active, age-verified relationship';
      end if;
      raise exception 'Rulesets require an active, age-verified relationship';
    end if;

    if rel.initiator_id=old.created_by then
      creator_role:=rel.initiator_relation_role;
      recipient_role:=rel.invitee_relation_role;
    else
      creator_role:=rel.invitee_relation_role;
      recipient_role:=rel.initiator_relation_role;
    end if;
    both_undecided := coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined';

    if not (
      both_undecided
      or (creator_role='dominant' and recipient_role in ('sub','slave'))
    ) then
      raise exception 'Ruleset authority changed: only the assigned Top or a participant in an undecided relationship may author or approve it';
    end if;
  end if;

  if new.status=old.status then
    if new.proposed_at is distinct from old.proposed_at
       or new.accepted_at is distinct from old.accepted_at
       or new.responded_at is distinct from old.responded_at then
      raise exception 'Ruleset timestamps are system-managed';
    end if;
    new.updated_at:=now();
    return new;
  end if;

  if old.status='draft' and new.status in ('proposed','withdrawn') then
    if auth.uid()<>old.created_by then
      raise exception 'Only the author may submit or withdraw a ruleset';
    end if;
    if new.status='proposed' then new.proposed_at:=now(); end if;
  elsif old.status='proposed' and new.status in ('accepted','declined','changes_requested') then
    if auth.uid()<>old.assigned_to then
      raise exception 'Only the recipient may respond to a proposed ruleset';
    end if;
    if new.status='accepted' then
      new.accepted_at:=now();
    else
      new.responded_at:=now();
    end if;
  elsif old.status='proposed' and new.status='withdrawn' then
    if auth.uid()<>old.created_by then
      raise exception 'Only the author may withdraw a proposed ruleset';
    end if;
    new.proposed_at:=null;
  elsif old.status='changes_requested' and new.status in ('proposed','withdrawn') then
    if auth.uid()<>old.created_by then
      raise exception 'Only the author may revise or withdraw a ruleset';
    end if;
    if new.status='proposed' then
      new.proposed_at:=now();
      new.responded_at:=null;
    end if;
  else
    raise exception 'Invalid ruleset state transition';
  end if;

  new.updated_at:=now();
  return new;
end;
$$;
