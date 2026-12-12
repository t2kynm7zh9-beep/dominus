-- Private profile-photo storage. Only the owner and age-verified users viewing
-- an actively consented, publicly visible profile may read an image.
alter table public.profiles
  add column if not exists avatar_path text;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('profile-photos','profile-photos',false,5242880,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update
set public=false,file_size_limit=5242880,allowed_mime_types=array['image/jpeg','image/png','image/webp'];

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
    )
  )
);

drop policy if exists "DOMINUS profile photos upload" on storage.objects;
create policy "DOMINUS profile photos upload"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'profile-photos'
  and split_part(name,'/',1) = auth.uid()::text
  and public.is_age_verified(auth.uid())
  and public.has_active_profile_consent(auth.uid())
);

drop policy if exists "DOMINUS profile photos delete" on storage.objects;
create policy "DOMINUS profile photos delete"
on storage.objects for delete to authenticated
using (
  bucket_id = 'profile-photos'
  and split_part(name,'/',1) = auth.uid()::text
);

comment on column public.profiles.avatar_path is
  'Private Storage object path for the profile photo; never store public URLs.';
