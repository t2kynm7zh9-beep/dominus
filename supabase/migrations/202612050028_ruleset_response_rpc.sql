-- Allow the assigned recipient to accept a top-only physical ruleset.
-- Once accepted, the SELECT policy intentionally hides the row from that recipient.
-- A SECURITY DEFINER RPC performs the state transition without exposing the row.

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
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if target_response not in ('accepted','declined','changes_requested') then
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

  update public.relationship_rulesets
  set status = target_response
  where id = target_ruleset_id;

  return target_response;
end;
$$;

revoke all on function public.respond_relationship_ruleset(uuid,text) from public, anon;
grant execute on function public.respond_relationship_ruleset(uuid,text) to authenticated;

comment on function public.respond_relationship_ruleset(uuid,text) is
  'Lets only the assigned recipient respond to a proposed ruleset. Supports hidden-after-acceptance rulesets without exposing their accepted row.';
