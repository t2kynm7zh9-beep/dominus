-- Backfill durable relationship revocations for blocks that existed before
-- the AFTER INSERT trigger in 20261211057000 was installed.
-- Without this backfill, a pre-existing block removed after deployment could
-- otherwise restore shared access to historical relationship content.
insert into public.relationship_access_revocations (
  relationship_id,
  revoked_by,
  revoked_at
)
select
  r.id,
  b.blocker_id,
  coalesce(b.created_at, now())
from public.blocks b
join public.relationships r
  on (r.initiator_id = b.blocker_id and r.invitee_id = b.blocked_id)
  or (r.initiator_id = b.blocked_id and r.invitee_id = b.blocker_id)
on conflict (relationship_id) do nothing;
