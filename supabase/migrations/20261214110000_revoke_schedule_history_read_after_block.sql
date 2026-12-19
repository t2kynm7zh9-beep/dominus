-- Schedule entries are shared relationship content. Keep historical entries
-- readable while a relationship is merely paused/ended, but hide them from
-- both participants after a durable block revocation.
drop policy if exists relationship_schedule_items_participant_read
  on public.relationship_schedule_items;

create policy relationship_schedule_items_participant_read
  on public.relationship_schedule_items
  for select to authenticated
  using (
    public.can_access_relationship_content(relationship_id)
    and public.is_relationship_participant(relationship_id)
  );
