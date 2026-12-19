-- Keep age-assurance internals private while allowing gallery upload policies
-- to evaluate the signed-in user's self-declaration safely.
create or replace function public.can_upload_private_gallery()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
    and public.is_age_verified((select auth.uid()));
$$;

revoke all on function public.can_upload_private_gallery() from public, anon;
grant execute on function public.can_upload_private_gallery() to authenticated;

drop policy if exists "Private gallery items insert own" on public.private_gallery_items;
create policy "Private gallery items insert own" on public.private_gallery_items
 for insert to authenticated with check (
   owner_id=(select auth.uid())
   and public.can_upload_private_gallery()
   and split_part(object_path,'/',1)=(select auth.uid())::text
 );

drop policy if exists "Private gallery upload own" on storage.objects;
create policy "Private gallery upload own" on storage.objects
 for insert to authenticated with check (
   bucket_id='private-galleries'
   and split_part(name,'/',1)=(select auth.uid())::text
   and public.can_upload_private_gallery()
 );
