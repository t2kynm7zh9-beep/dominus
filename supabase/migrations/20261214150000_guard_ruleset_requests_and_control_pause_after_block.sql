-- Durable block revocation must also hide ruleset-request and control-pause history.
-- These tables are shared relationship content; participant identity alone is
-- not sufficient after a block, including after the block row is later removed.

drop policy if exists "participants read their ruleset requests"
  on public.relationship_ruleset_requests;
create policy "participants read their ruleset requests"
on public.relationship_ruleset_requests
for select to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and public.can_access_relationship_content(relationship_id)
  and (
    requested_by = (select auth.uid())
    or requested_from = (select auth.uid())
  )
);

drop policy if exists "participants update their ruleset request state"
  on public.relationship_ruleset_requests;
create policy "participants update their ruleset request state"
on public.relationship_ruleset_requests
for update to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and public.can_access_relationship_content(relationship_id)
  and (
    requested_by = (select auth.uid())
    or requested_from = (select auth.uid())
  )
)
with check (
  public.is_relationship_participant(relationship_id)
  and public.can_access_relationship_content(relationship_id)
  and (
    requested_by = (select auth.uid())
    or requested_from = (select auth.uid())
  )
);

drop policy if exists "submissives request rulesets"
  on public.relationship_ruleset_requests;
create policy "submissives request rulesets"
on public.relationship_ruleset_requests
for insert to authenticated
with check (
  requested_by = (select auth.uid())
  and public.is_relationship_participant(relationship_id)
  and public.can_access_relationship_content(relationship_id)
);

drop policy if exists relationship_control_pause_read
  on public.relationship_control_pause_periods;
create policy relationship_control_pause_read
on public.relationship_control_pause_periods
for select to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and public.can_access_relationship_content(relationship_id)
);
