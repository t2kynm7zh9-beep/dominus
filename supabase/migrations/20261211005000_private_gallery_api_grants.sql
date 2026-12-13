-- Explicit least-privilege API grants for private relationship galleries.
-- RLS controls rows; these grants control which operations authenticated users may attempt.

revoke all on table public.private_gallery_items,
  public.relationship_gallery_permissions
from public, anon, authenticated;

-- Members manage gallery metadata for their own items; RLS enforces ownership
-- and relationship visibility for each operation.
grant select, insert, update, delete
  on table public.private_gallery_items to authenticated;

-- Permission decisions are readable only by the gallery owner under RLS.
-- Writes remain available solely through set_relationship_gallery_access().
grant select
  on table public.relationship_gallery_permissions to authenticated;

revoke all on function public.can_view_private_gallery(uuid,uuid) from public, anon;
grant execute on function public.can_view_private_gallery(uuid,uuid) to authenticated;

revoke all on function public.set_relationship_gallery_access(uuid,boolean) from public, anon;
grant execute on function public.set_relationship_gallery_access(uuid,boolean) to authenticated;

revoke all on function public.can_read_private_gallery_object(text) from public, anon;
grant execute on function public.can_read_private_gallery_object(text) to authenticated;
