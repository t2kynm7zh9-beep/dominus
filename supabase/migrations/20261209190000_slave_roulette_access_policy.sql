-- A Sub/Slave does not have access to the Roulette feature in a
-- relationship with an assigned submissive role. Approved tasks are delivered
-- as messages in the relationship chat. Undefined relationships remain equal:
-- both participants can read and use their shared Roulette rounds.
drop policy if exists "participants read shared or own private roulette sessions"
  on public.roulette_sessions;
drop policy if exists "top and undefined participants read roulette sessions"
  on public.roulette_sessions;

create policy "top and undefined participants read roulette sessions"
on public.roulette_sessions
for select
to authenticated
using (
  is_relationship_participant(relationship_id)
  and exists (
    select 1
    from public.relationships r
    where r.id = roulette_sessions.relationship_id
      and (
        (r.initiator_id = (select auth.uid())
          and coalesce(r.initiator_relation_role,'undefined') not in ('sub','slave'))
        or
        (r.invitee_id = (select auth.uid())
          and coalesce(r.invitee_relation_role,'undefined') not in ('sub','slave'))
      )
      and (
        roulette_sessions.created_by = (select auth.uid())
        or roulette_sessions.display_mode = 'shared'
      )
  )
);

comment on policy "top and undefined participants read roulette sessions" on public.roulette_sessions is
  'Only the Dominant/Top or either participant in an undefined relationship can read Roulette rows. Sub/Slave receives approved tasks through chat and cannot access Roulette.';
