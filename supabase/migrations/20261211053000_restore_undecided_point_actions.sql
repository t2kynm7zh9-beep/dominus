-- Restore symmetric Ubestemt point actions while retaining the restricted,
-- server-enforced action catalogue from 20261211040000.
do $migration$
declare
  definition text;
  old_roles text := $old$
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  else raise exception 'A defined Top/Sub relationship is required'; end if;
$old$;
  new_roles text := $new$
  if rel.initiator_relation_role='dominant' then top_id:=rel.initiator_id; bottom_id:=rel.invitee_id;
  elsif rel.invitee_relation_role='dominant' then top_id:=rel.invitee_id; bottom_id:=rel.initiator_id;
  elsif coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined' then
    top_id:=auth.uid();
    bottom_id:=case when auth.uid()=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  else raise exception 'A defined Top/Sub relationship or two Ubestemt participants is required'; end if;
$new$;
  old_recipient text := $old$
  if (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) not in ('sub','slave') then
    raise exception 'The action recipient must hold the Sub/Slave role';
  end if;
$old$;
  new_recipient text := $new$
  if not (
    (coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined')
    or (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) in ('sub','slave')
  ) then
    raise exception 'The action recipient must be Sub/Slave unless both participants are Ubestemt';
  end if;
$new$;
begin
  definition:=pg_get_functiondef('public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb)'::regprocedure);
  if position(old_roles in definition)=0 or position(old_recipient in definition)=0 then
    raise exception 'Expected enforced point-action role checks were not found; refusing partial migration';
  end if;
  definition:=replace(definition,old_roles,new_roles);
  definition:=replace(definition,old_recipient,new_recipient);
  execute definition;
end;
$migration$;

comment on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) is
  'Applies only server-enforced point actions. Top controls fixed-role relationships; while both participants are Ubestemt, either may apply an accepted action to the other.';
