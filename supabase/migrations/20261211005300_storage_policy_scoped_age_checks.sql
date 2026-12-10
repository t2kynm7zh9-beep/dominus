-- Storage policies are evaluated across every object in the shared bucket table.
-- Keep profile-photo checks behind narrowly scoped helpers so private-gallery
-- operations never need direct browser EXECUTE on age/consent internals.
create or replace function public.can_upload_profile_photo()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1 from public.age_assurance aa
      where aa.user_id = (select auth.uid())
        and aa.status = 'verified'
        and (aa.expires_at is null or aa.expires_at > now())
    )
    and exists (
      select 1 from public.profile_consents pc
      where pc.user_id = (select auth.uid())
        and pc.purpose = 'sensitive_profile'
        and pc.withdrawn_at is null
    );
$$;

drop policy if exists "DOMINUS profile photos read" on storage.objects;
drop function if exists public.can_read_profile_photo(text);

create function public.can_read_profile_photo(owner_path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when (select auth.uid()) is null then false
    when owner_path = (select auth.uid())::text then true
    else
      exists (
        select 1 from public.age_assurance viewer_age
        where viewer_age.user_id::text = (select auth.uid())::text
          and viewer_age.status = 'verified'
          and (viewer_age.expires_at is null or viewer_age.expires_at > now())
      )
      and exists (
        select 1 from public.age_assurance owner_age
        where owner_age.user_id::text = owner_path
          and owner_age.status = 'verified'
          and (owner_age.expires_at is null or owner_age.expires_at > now())
      )
      and exists (
        select 1 from public.profiles p
        where p.id::text = owner_path and p.is_visible = true
      )
      and exists (
        select 1 from public.profile_consents pc
        where pc.user_id::text = owner_path
          and pc.purpose = 'sensitive_profile'
          and pc.withdrawn_at is null
      )
      and not exists (
        select 1 from public.blocks b
        where (b.blocker_id::text = (select auth.uid())::text and b.blocked_id::text = owner_path)
           or (b.blocker_id::text = owner_path and b.blocked_id::text = (select auth.uid())::text)
      )
  end;
$$;

revoke all on function public.can_upload_profile_photo() from public, anon;
revoke all on function public.can_read_profile_photo(text) from public, anon;
grant execute on function public.can_upload_profile_photo() to authenticated;
grant execute on function public.can_read_profile_photo(text) to authenticated;

drop policy if exists "DOMINUS profile photos upload" on storage.objects;
create policy "DOMINUS profile photos upload" on storage.objects
 for insert to authenticated with check (
   bucket_id='profile-photos'
   and split_part(name,'/',1)=(select auth.uid())::text
   and public.can_upload_profile_photo()
 );

drop policy if exists "DOMINUS profile photos read" on storage.objects;
create policy "DOMINUS profile photos read" on storage.objects
 for select to authenticated using (
   bucket_id='profile-photos'
   and public.can_read_profile_photo(split_part(name,'/',1))
 );
