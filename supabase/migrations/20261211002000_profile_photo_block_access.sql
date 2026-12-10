-- Keep Storage policy checks behind one narrowly scoped SECURITY DEFINER
-- helper. The underlying age/consent helpers are intentionally not executable
-- by authenticated clients directly.
create or replace function public.can_read_profile_photo(owner_path text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    auth.uid() is not null
    and owner_path ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
      or (
        public.is_age_verified(auth.uid())
        and exists (
          select 1
          from public.profiles p
          where p.id = owner_path::uuid
            and p.is_visible = true
            and public.is_age_verified(p.id)
            and public.has_active_profile_consent(p.id)
        )
        and not exists (
          select 1
          from public.blocks b
          where (b.blocker_id = auth.uid() and b.blocked_id = owner_path::uuid)
             or (b.blocker_id = owner_path::uuid and b.blocked_id = auth.uid())
        )
      )
    );
$$;

revoke all on function public.can_read_profile_photo(text) from public, anon;
grant execute on function public.can_read_profile_photo(uuid) to authenticated;

drop policy if exists "DOMINUS profile photos read" on storage.objects;
create policy "DOMINUS profile photos read"
on storage.objects for select to authenticated
using (
  bucket_id = 'profile-photos'
  and public.can_read_profile_photo(split_part(name,'/',1))
);

    and (
      owner_path::uuid = auth.uid()
      or (
        public.is_age_verified(auth.uid())
        and exists (
          select 1
          from public.profiles p
          where p.id = owner_id
            and p.is_visible = true
            and public.is_age_verified(p.id)
            and public.has_active_profile_consent(p.id)
        )
        and not exists (
          select 1
          from public.blocks b
          where (b.blocker_id = auth.uid() and b.blocked_id = owner_id)
             or (b.blocker_id = owner_id and b.blocked_id = auth.uid())
        )
      )
    );
$$;

revoke all on function public.can_read_profile_photo(uuid) from public, anon;
grant execute on function public.can_read_profile_photo(uuid) to authenticated;

drop policy if exists "DOMINUS profile photos read" on storage.objects;
create policy "DOMINUS profile photos read"
on storage.objects for select to authenticated
using (
  bucket_id = 'profile-photos'
  and public.can_read_profile_photo(
    nullif(split_part(name,'/',1),'')::uuid
  )
);
