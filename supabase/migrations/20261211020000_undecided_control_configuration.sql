-- Undecided participants have the same ruleset-configuration rights as Top.
-- Controls remain proposals until the other participant accepts the ruleset.
do $migration$
declare
  definition text;
  old_guard text := $old$
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant'
        and rel.invitee_id=new.assigned_to and rel.invitee_relation_role in ('sub','slave'))
       or
       (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant'
        and rel.initiator_id=new.assigned_to and rel.initiator_relation_role in ('sub','slave'))
     ) then
    raise exception 'Only the assigned Top may configure relationship controls for a Sub/Slave';
$old$;
  new_guard text := $new$
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant'
        and rel.invitee_id=new.assigned_to and rel.invitee_relation_role in ('sub','slave'))
       or
       (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant'
        and rel.initiator_id=new.assigned_to and rel.initiator_relation_role in ('sub','slave'))
       or
       (
         coalesce(rel.initiator_relation_role,'undefined')='undefined'
         and coalesce(rel.invitee_relation_role,'undefined')='undefined'
         and (
           (rel.initiator_id=auth.uid() and rel.invitee_id=new.assigned_to)
           or
           (rel.invitee_id=auth.uid() and rel.initiator_id=new.assigned_to)
         )
       )
     ) then
    raise exception 'Only Top or a participant in an undecided relationship may configure relationship controls';
$new$;
begin
  select pg_get_functiondef('public.guard_relationship_control_settings()'::regprocedure)
    into definition;
  if position(old_guard in definition)=0 then
    raise exception 'Expected relationship control guard was not found; refusing unsafe migration';
  end if;
  definition:=replace(definition,old_guard,new_guard);
  execute definition;
end;
$migration$;

comment on column public.relationship_rulesets.control_settings is
  'Point and ask settings may be proposed by the assigned Top, or by either participant while both are Ubestemt. Settings apply only after the other participant accepts the ruleset.';
