-- Give both Ubestemt participants the same exploratory point-control rights as Top.
-- The other participant is the recipient; this does not impose a Sub/Slave chat restriction.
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
  old_point_recipient text := $old$
  if (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) not in ('sub','slave') then
    raise exception 'The point recipient must hold the Sub/Slave role';
  end if;
$old$;
  new_point_recipient text := $new$
  if not (
    (coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined')
    or (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) in ('sub','slave')
  ) then
    raise exception 'The point recipient must be Sub/Slave unless both participants are Ubestemt';
  end if;
$new$;
  old_action_recipient text := $old$
  if (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) not in ('sub','slave') then
    raise exception 'The action recipient must hold the Sub/Slave role';
  end if;
$old$;
  new_action_recipient text := $new$
  if not (
    (coalesce(rel.initiator_relation_role,'undefined')='undefined'
      and coalesce(rel.invitee_relation_role,'undefined')='undefined')
    or (case when bottom_id=rel.initiator_id then rel.initiator_relation_role else rel.invitee_relation_role end) in ('sub','slave')
  ) then
    raise exception 'The action recipient must be Sub/Slave unless both participants are Ubestemt';
  end if;
$new$;
begin
  definition:=pg_get_functiondef('public.add_relationship_points(uuid,integer,text)'::regprocedure);
  if position(old_roles in definition)=0 or position(old_point_recipient in definition)=0 then
    raise exception 'Expected add-points role checks were not found; refusing partial migration';
  end if;
  definition:=replace(definition,old_roles,new_roles);
  definition:=replace(definition,old_point_recipient,new_point_recipient);
  execute definition;

  definition:=pg_get_functiondef('public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb)'::regprocedure);
  if position(old_roles in definition)=0 or position(old_action_recipient in definition)=0 then
    raise exception 'Expected point-action role checks were not found; refusing partial migration';
  end if;
  definition:=replace(definition,old_roles,new_roles);
  definition:=replace(definition,old_action_recipient,new_action_recipient);
  execute definition;

  definition:=pg_get_functiondef('public.revoke_relationship_point_action(uuid)'::regprocedure);
  if position('or (rel.invitee_id=auth.uid() and rel.invitee_relation_role=''dominant'')) then' in definition)=0 then
    raise exception 'Expected revoke authorization was not found; refusing partial migration';
  end if;
  definition:=replace(definition,
    'or (rel.invitee_id=auth.uid() and rel.invitee_relation_role=''dominant'')) then',
    'or (rel.invitee_id=auth.uid() and rel.invitee_relation_role=''dominant'')' ||
    ' or (coalesce(rel.initiator_relation_role,''undefined'')=''undefined''' ||
    ' and coalesce(rel.invitee_relation_role,''undefined'')=''undefined''' ||
    ' and action_row.created_by=auth.uid())) then');
  execute definition;
end;
$migration$;

comment on function public.add_relationship_points(uuid,integer,text) is
  'Top may award points; while both participants are Ubestemt, either may award points to the other for consensual role exploration.';
comment on function public.apply_relationship_point_action(uuid,text,text,text,integer,jsonb) is
  'Top may apply accepted point catalogue actions; while both participants are Ubestemt, either may apply an action to the other.';
