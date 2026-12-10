-- Storage reads must enforce the same mutual-block boundary as profile reads.
-- A known object path must never bypass a block through Storage's independent RLS.
drop policy if exists "DOMINUS profile photos read" on storage.objects;
create policy "DOMINUS profile photos read"
on storage.objects for select to authenticated
using (
  bucket_id = 'profile-photos'
  and (
    split_part(name,'/',1) = auth.uid()::text
    or (
      public.is_age_verified(auth.uid())
      and exists (
        select 1
        from public.profiles p
        where p.id::text = split_part(storage.objects.name,'/',1)
          and p.is_visible = true
          and public.is_age_verified(p.id)
          and public.has_active_profile_consent(p.id)
      )
      and not exists (
        select 1
        from public.blocks b
        where (b.blocker_id = auth.uid()
               and b.blocked_id::text = split_part(storage.objects.name,'/',1))
           or (b.blocker_id::text = split_part(storage.objects.name,'/',1)
               and b.blocked_id = auth.uid())
      )
    )
  )
);
