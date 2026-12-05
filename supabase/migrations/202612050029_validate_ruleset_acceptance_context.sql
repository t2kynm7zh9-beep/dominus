-- Revalidate relationship and age assurance at the moment a ruleset is accepted.
-- Declining or requesting changes remains possible so a participant can close a
-- pending proposal even if the relationship is no longer active.

create or replace function public.respond_relationship_ruleset(
  target_ruleset_id uuid,
  target_response text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  ruleset_row public.relationship_rulesets%rowtype;
  relationship_row public.relationships%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if target_response is null
     or target_response not in ('accepted','declined','changes_requested') then
    raise exception 'Invalid ruleset response';
  end if;

  select * into ruleset_row
  from public.relationship_rulesets rs
  where rs.id = target_ruleset_id
    and rs.assigned_to = auth.uid()
    and rs.status = 'proposed'
  for update;

  if not found then
    raise exception 'Proposed ruleset not found';
  end if;

  if target_response = 'accepted' then
    select * into relationship_row
    from public.relationships r
    where r.id = ruleset_row.relationship_id
    for update;

    if not found
       or relationship_row.status <> 'active'
       or auth.uid() not in (relationship_row.initiator_id, relationship_row.invitee_id)
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id) then
      raise exception 'An active relationship with current age assurance for both participants is required';
    end if;
  end if;

  update public.relationship_rulesets
  set status = target_response
  where id = target_ruleset_id;

  return target_response;
end;
$$;

revoke all on function public.respond_relationship_ruleset(uuid,text) from public, anon;
grant execute on function public.respond_relationship_ruleset(uuid,text) to authenticated;
