-- Private member galleries with relationship-scoped, asymmetric access.
create table if not exists public.private_gallery_items (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  object_path text not null unique,
  caption text not null default '' check (char_length(caption) <= 300),
  content_type text not null check (content_type in ('image/jpeg','image/png','image/webp')),
  byte_size bigint not null check (byte_size > 0 and byte_size <= 10485760),
  created_at timestamptz not null default now(),
  constraint private_gallery_path_owner check (split_part(object_path,'/',1)=owner_id::text),
  constraint private_gallery_path_id check (split_part(split_part(object_path,'/',2),'.',1)=id::text)
);
create index if not exists private_gallery_items_owner_created_idx
  on public.private_gallery_items(owner_id,created_at desc);

create table if not exists public.relationship_gallery_permissions (
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  owner_id uuid not null references auth.users(id) on delete cascade,
  viewer_id uuid not null references auth.users(id) on delete cascade,
  enabled boolean not null default false,
  updated_at timestamptz not null default now(),
  primary key (relationship_id,owner_id,viewer_id),
  constraint gallery_permission_distinct_users check (owner_id <> viewer_id)
);
alter table public.private_gallery_items enable row level security;
alter table public.relationship_gallery_permissions enable row level security;

create or replace function public.can_view_private_gallery(p_owner_id uuid,p_relationship_id uuid)
returns boolean language plpgsql stable security definer set search_path = ''
as $$
declare rel public.relationships; viewer uuid := (select auth.uid()); owner_role text; viewer_role text;
begin
  if viewer is null then return false; end if;
  if viewer=p_owner_id then return true; end if;
  if p_relationship_id is null then return false; end if;
  if not public.is_age_verified(viewer) or not public.is_age_verified(p_owner_id) then return false; end if;
  if exists (select 1 from public.blocks b where
    (b.blocker_id=viewer and b.blocked_id=p_owner_id)
    or (b.blocker_id=p_owner_id and b.blocked_id=viewer)) then return false; end if;
  select * into rel from public.relationships r
   where r.id=p_relationship_id and r.status='active'
     and viewer in (r.initiator_id,r.invitee_id)
     and p_owner_id in (r.initiator_id,r.invitee_id);
  if not found then return false; end if;
  owner_role := case when p_owner_id=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  viewer_role := case when viewer=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  if owner_role in ('sub','slave') and viewer_role in ('dominant','undefined') then
    return coalesce((select gp.enabled from public.relationship_gallery_permissions gp
      where gp.relationship_id=rel.id and gp.owner_id=p_owner_id and gp.viewer_id=viewer),true);
  end if;
  return exists (
    select 1 from public.relationship_gallery_permissions gp
    where gp.relationship_id=rel.id and gp.owner_id=p_owner_id
      and gp.viewer_id=viewer and gp.enabled=true
  );
end;
$$;
revoke all on function public.can_view_private_gallery(uuid,uuid) from public,anon;
grant execute on function public.can_view_private_gallery(uuid,uuid) to authenticated;

create or replace function public.set_relationship_gallery_access(p_relationship_id uuid,p_enabled boolean)
returns boolean language plpgsql security definer set search_path = ''
as $$
declare rel public.relationships; other_user uuid; my_role text;
begin
  if (select auth.uid()) is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships r
   where r.id=p_relationship_id and r.status='active'
     and (select auth.uid()) in (r.initiator_id,r.invitee_id) for update;
  if not found then raise exception 'Active relationship required'; end if;
  other_user := case when (select auth.uid())=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  my_role := case when (select auth.uid())=rel.initiator_id then coalesce(rel.initiator_relation_role,'undefined') else coalesce(rel.invitee_relation_role,'undefined') end;
  if my_role not in ('dominant','undefined','sub','slave') then
    raise exception 'A valid relationship role is required';
  end if;
  insert into public.relationship_gallery_permissions(relationship_id,owner_id,viewer_id,enabled,updated_at)
  values(p_relationship_id,(select auth.uid()),other_user,p_enabled,now())
  on conflict (relationship_id,owner_id,viewer_id) do update
    set enabled=excluded.enabled,updated_at=now();
  return true;
end;
$$;
revoke all on function public.set_relationship_gallery_access(uuid,boolean) from public,anon;
grant execute on function public.set_relationship_gallery_access(uuid,boolean) to authenticated;

create or replace function public.can_read_private_gallery_object(p_path text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.private_gallery_items i
    where i.object_path=p_path
      and (
        i.owner_id=(select auth.uid())
        or exists (
          select 1 from public.relationships r
          where r.status='active' and (select auth.uid()) in (r.initiator_id,r.invitee_id)
            and i.owner_id in (r.initiator_id,r.invitee_id)
            and public.can_view_private_gallery(i.owner_id,r.id)
        )
      )
  );
$$;
revoke all on function public.can_read_private_gallery_object(text) from public,anon;
grant execute on function public.can_read_private_gallery_object(text) to authenticated;

drop policy if exists "Private gallery items read" on public.private_gallery_items;
create policy "Private gallery items read" on public.private_gallery_items
 for select to authenticated using (
   owner_id=(select auth.uid())
   or exists (select 1 from public.relationships r
     where r.status='active' and (select auth.uid()) in (r.initiator_id,r.invitee_id)
       and owner_id in (r.initiator_id,r.invitee_id)
       and public.can_view_private_gallery(owner_id,r.id))
 );
drop policy if exists "Private gallery items insert own" on public.private_gallery_items;
create policy "Private gallery items insert own" on public.private_gallery_items
 for insert to authenticated with check (
   owner_id=(select auth.uid()) and public.is_age_verified((select auth.uid()))
   and split_part(object_path,'/',1)=(select auth.uid())::text
 );
drop policy if exists "Private gallery items update own" on public.private_gallery_items;
create policy "Private gallery items update own" on public.private_gallery_items
 for update to authenticated using (owner_id=(select auth.uid()))
 with check (owner_id=(select auth.uid()) and split_part(object_path,'/',1)=(select auth.uid())::text);
drop policy if exists "Private gallery items delete own" on public.private_gallery_items;
create policy "Private gallery items delete own" on public.private_gallery_items
 for delete to authenticated using (owner_id=(select auth.uid()));

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('private-galleries','private-galleries',false,10485760,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public=false,file_size_limit=10485760,allowed_mime_types=array['image/jpeg','image/png','image/webp'];

drop policy if exists "Private gallery upload own" on storage.objects;
create policy "Private gallery upload own" on storage.objects
 for insert to authenticated with check (
   bucket_id='private-galleries' and split_part(name,'/',1)=(select auth.uid())::text
   and public.is_age_verified((select auth.uid()))
 );
drop policy if exists "Private gallery read authorized" on storage.objects;
create policy "Private gallery read authorized" on storage.objects
 for select to authenticated using (
   bucket_id='private-galleries' and public.can_read_private_gallery_object(name)
 );
drop policy if exists "Private gallery delete own" on storage.objects;
create policy "Private gallery delete own" on storage.objects
 for delete to authenticated using (
   bucket_id='private-galleries' and split_part(name,'/',1)=(select auth.uid())::text
 );

create policy "Private gallery permission owner reads" on public.relationship_gallery_permissions
 for select to authenticated using (owner_id=(select auth.uid()));

-- Role changes invalidate previous gallery decisions. New role pairings must
-- establish their own access state; default Sub/Slave-to-Dominant access is
-- then recalculated by can_view_private_gallery.
create or replace function public.reset_relationship_gallery_permissions_on_role_change()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if old.initiator_relation_role is distinct from new.initiator_relation_role
     or old.invitee_relation_role is distinct from new.invitee_relation_role then
    delete from public.relationship_gallery_permissions
      where relationship_id=new.id;
  end if;
  return new;
end;
$$;
revoke all on function public.reset_relationship_gallery_permissions_on_role_change() from public,anon;
drop trigger if exists reset_relationship_gallery_permissions_on_role_change on public.relationships;
create trigger reset_relationship_gallery_permissions_on_role_change
after update of initiator_relation_role,invitee_relation_role on public.relationships
for each row execute function public.reset_relationship_gallery_permissions_on_role_change();
