-- Reapply Ubestemt point-action permissions after the enforced-effects and
-- online-visibility migrations. Both participants retain symmetric exploratory
-- authority; in an established relationship only Top may revoke.
create or replace function public.revoke_relationship_point_action(target_action_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  action_row public.relationship_point_actions%rowtype;
  rel public.relationships%rowtype;
  remaining_silence_until timestamptz;
  both_undecided boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into action_row from public.relationship_point_actions a
    where a.id=target_action_id for update;
  if not found or action_row.action_type<>'punishment' or action_row.revoked_at is not null then
    raise exception 'An active punishment was not found';
  end if;
  select * into rel from public.relationships r
    where r.id=action_row.relationship_id for update;
  both_undecided:=coalesce(rel.initiator_relation_role,'undefined')='undefined'
    and coalesce(rel.invitee_relation_role,'undefined')='undefined';
  if not found or rel.status<>'active'
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (both_undecided and action_row.created_by=auth.uid())
     ) then
    raise exception 'Only Top, or the creator in an Ubestemt relationship, may revoke a punishment';
  end if;
  update public.relationship_point_actions set revoked_at=clock_timestamp()
    where id=target_action_id;
  if action_row.action_code='skammekrog' then
    select max(a.expires_at) into remaining_silence_until
    from public.relationship_point_actions a
    where a.relationship_id=action_row.relationship_id
      and a.subject_id=action_row.subject_id
      and a.action_code='skammekrog'
      and a.action_type='punishment'
      and a.revoked_at is null
      and a.paused_at is null
      and a.expires_at>clock_timestamp();
    update public.relationships
      set submissive_silenced_until=remaining_silence_until
      where id=action_row.relationship_id;
  end if;
  return true;
end;
$$;
revoke all on function public.revoke_relationship_point_action(uuid) from public,anon;
grant execute on function public.revoke_relationship_point_action(uuid) to authenticated;
