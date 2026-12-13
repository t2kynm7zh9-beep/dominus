-- Storage policies are permissive by default and combine with OR.
-- Add a restrictive SELECT policy so no older/broader policy can bypass the
-- current private-gallery authorization helper after durable relationship
-- revocation. Owners still pass through the helper for their own objects.
drop policy if exists "Private gallery durable relationship restriction" on storage.objects;
create policy "Private gallery durable relationship restriction"
on storage.objects
as restrictive
for select
to authenticated
using (
  bucket_id <> 'private-galleries'
  or public.can_read_private_gallery_object(name)
);
