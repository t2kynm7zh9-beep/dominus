-- Keep auth.uid() evaluation statement-scoped for the ruleset request policies.
-- This mirrors the existing RLS performance optimization for policies added later.
drop policy if exists "participants read their ruleset requests" on public.relationship_ruleset_requests;
create policy "participants read their ruleset requests"
on public.relationship_ruleset_requests for select to authenticated
using (requested_by = (select auth.uid()) or requested_from = (select auth.uid()));

drop policy if exists "submissives request rulesets" on public.relationship_ruleset_requests;
create policy "submissives request rulesets"
on public.relationship_ruleset_requests for insert to authenticated
with check (
  requested_by = (select auth.uid())
  and public.is_relationship_participant(relationship_id)
);

drop policy if exists "participants update their ruleset request state" on public.relationship_ruleset_requests;
create policy "participants update their ruleset request state"
on public.relationship_ruleset_requests for update to authenticated
using (requested_by = (select auth.uid()) or requested_from = (select auth.uid()))
with check (requested_by = (select auth.uid()) or requested_from = (select auth.uid()));
