-- Preserve the independent right to end a relationship after a block.
-- Blocking revokes shared content access; it must not revoke either participant's
-- ability to leave the relationship.

create or replace function public.end_relationship(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  relationship_row public.relationships%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select * into relationship_row
  from public.relationships
  where id = target_relationship_id
  for update;

  if not found
     or auth.uid() not in (relationship_row.initiator_id, relationship_row.invitee_id) then
    raise exception 'Relationship not found';
  end if;

  if relationship_row.status = 'ended' then
    return 'ended';
  end if;

  if relationship_row.status not in ('active', 'paused') then
    raise exception 'Only an accepted relationship can be ended';
  end if;

  -- Deliberately do not require can_access_relationship_content(): a block
  -- revokes shared content, not the participant's right to exit.
  update public.relationships
  set status = 'ended',
      ended_at = coalesce(ended_at, now())
  where id = target_relationship_id;

  return 'ended';
end;
$$;

revoke all on function public.end_relationship(uuid) from public, anon;
grant execute on function public.end_relationship(uuid) to authenticated;

comment on function public.end_relationship(uuid) is
  'Allows either authenticated relationship participant to end an active or paused relationship, including after a block has revoked shared content access.';
