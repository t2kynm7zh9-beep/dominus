-- Evaluate the private gallery upload age gate without exposing the
-- restricted age-assurance helper to browser roles.
create or replace function public.can_upload_private_gallery()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1
      from public.age_assurance aa
      where aa.user_id = (select auth.uid())
        and aa.status = 'verified'
        and (aa.expires_at is null or aa.expires_at > now())
    );
$$;

revoke all on function public.can_upload_private_gallery() from public, anon;
grant execute on function public.can_upload_private_gallery() to authenticated;
