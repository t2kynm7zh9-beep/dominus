-- Relationship-scoped profile photo selected by the governing participant
-- from the other participant's private gallery. Never changes public profile data.

create table if not exists public.relationship_private_profile_photos (
  relationship_id uuid primary key references public.relationships(id) on delete cascade,
  subject_user_id uuid not null references auth.users(id) on delete cascade,
  selected_by uuid not null references auth.users(id) on delete cascade,
  gallery_item_id uuid not null references public.private_gallery_items(id) on delete cascade,
  updated_at timestamptz not null default now(),
  constraint relationship_private_photo_distinct check (subject_user_id <> selected_by)
);

alter table public.relationship_private_profile_photos enable row level security;

create or replace function public.can_read_relationship_private_profile_photo(
  p_relationship_id uuid,
  p_subject_user_id uuid,
  p_selected_by uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null
    and exists (
      select 1 from public.relationships r
      where r.id=p_relationship_id
        and r.status='active'
        and auth.uid() in (r.initiator_id,r.invitee_id)
        and p_subject_user_id in (r.initiator_id,r.invitee_id)
        and p_selected_by in (r.initiator_id,r.invitee_id)
        and public.is_age_verified(r.initiator_id)
        and public.is_age_verified(r.invitee_id)
        and not exists (
          select 1 from public.blocks b
          where (b.blocker_id=r.initiator_id and b.blocked_id=r.invitee_id)
             or (b.blocker_id=r.invitee_id and b.blocked_id=r.initiator_id)
        )
    );
$$;

revoke all on function public.can_read_relationship_private_profile_photo(uuid,uuid,uuid)
  from public,anon;
grant execute on function public.can_read_relationship_private_profile_photo(uuid,uuid,uuid)
  to authenticated;

drop policy if exists "Relationship private profile photo participants read"
  on public.relationship_private_profile_photos;
create policy "Relationship private profile photo participants read"
on public.relationship_private_profile_photos
for select to authenticated
using (
  public.can_read_relationship_private_profile_photo(
    relationship_id,subject_user_id,selected_by
  )
);

revoke all on table public.relationship_private_profile_photos from anon, authenticated;
grant select on table public.relationship_private_profile_photos to authenticated;

create or replace function public.set_relationship_private_profile_photo(
  p_relationship_id uuid,
  p_gallery_item_id uuid default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  partner_id uuid;
  my_role text;
  partner_role text;
  gallery_item public.private_gallery_items%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and r.status='active'
    and auth.uid() in (r.initiator_id,r.invitee_id)
  for update;

  if not found then raise exception 'Active relationship required'; end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Verified adult participants required';
  end if;
  if exists (
    select 1 from public.blocks b
    where (b.blocker_id=rel.initiator_id and b.blocked_id=rel.invitee_id)
       or (b.blocker_id=rel.invitee_id and b.blocked_id=rel.initiator_id)
  ) then raise exception 'Blocked relationship'; end if;

  partner_id := case when auth.uid()=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
  my_role := case when auth.uid()=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  partner_role := case when partner_id=rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;

  if my_role not in ('dominant','undefined') then
    raise exception 'Only the governing participant can select the relationship photo';
  end if;
  if partner_role not in ('sub','slave') then
    raise exception 'The selected participant must have a Sub or Slave role';
  end if;

  if p_gallery_item_id is null then
    delete from public.relationship_private_profile_photos
    where relationship_id=p_relationship_id;
    return true;
  end if;

  select * into gallery_item
  from public.private_gallery_items i
  where i.id=p_gallery_item_id
    and i.owner_id=partner_id;

  if not found then raise exception 'Image must belong to the other participant private gallery'; end if;
  if not public.can_view_private_gallery(partner_id,p_relationship_id) then
    raise exception 'Private gallery access is not available';
  end if;

  insert into public.relationship_private_profile_photos(
    relationship_id,subject_user_id,selected_by,gallery_item_id,updated_at
  ) values (
    p_relationship_id,partner_id,auth.uid(),p_gallery_item_id,clock_timestamp()
  )
  on conflict (relationship_id) do update
    set subject_user_id=excluded.subject_user_id,
        selected_by=excluded.selected_by,
        gallery_item_id=excluded.gallery_item_id,
        updated_at=clock_timestamp();

  return true;
end;
$$;

revoke all on function public.set_relationship_private_profile_photo(uuid,uuid)
  from public,anon;
grant execute on function public.set_relationship_private_profile_photo(uuid,uuid)
  to authenticated;

create or replace function public.get_my_relationship_private_profile_photo(
  p_relationship_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  photo jsonb;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel
  from public.relationships r
  where r.id=p_relationship_id
    and r.status='active'
    and auth.uid() in (r.initiator_id,r.invitee_id);

  if not found
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or exists (
       select 1 from public.blocks b
       where (b.blocker_id=rel.initiator_id and b.blocked_id=rel.invitee_id)
          or (b.blocker_id=rel.invitee_id and b.blocked_id=rel.initiator_id)
     ) then
    raise exception 'Active relationship participant access required';
  end if;

  select jsonb_build_object(
    'gallery_item_id',i.id,
    'object_path',i.object_path,
    'caption',i.caption,
    'content_type',i.content_type,
    'updated_at',p.updated_at
  ) into photo
  from public.relationship_private_profile_photos p
  join public.private_gallery_items i on i.id=p.gallery_item_id
  where p.relationship_id=p_relationship_id
    and p.subject_user_id in (rel.initiator_id,rel.invitee_id)
    and p.selected_by in (rel.initiator_id,rel.invitee_id)
    and i.owner_id=p.subject_user_id;

  return coalesce(photo,jsonb_build_object('selected',false));
end;
$$;

revoke all on function public.get_my_relationship_private_profile_photo(uuid)
  from public,anon;
grant execute on function public.get_my_relationship_private_profile_photo(uuid)
  to authenticated;

-- The selected image remains a private-gallery object. Grant read access only
-- to the two members of this active relation, subject to age/block checks.
create or replace function public.can_read_private_gallery_object(p_path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.private_gallery_items i
    where i.object_path=p_path
      and (
        i.owner_id=(select auth.uid())
        or exists (
          select 1 from public.relationships r
          where r.status='active'
            and (select auth.uid()) in (r.initiator_id,r.invitee_id)
            and i.owner_id in (r.initiator_id,r.invitee_id)
            and public.can_view_private_gallery(i.owner_id,r.id)
        )
        or exists (
          select 1
          from public.relationship_private_profile_photos p
          join public.relationships r on r.id=p.relationship_id
          where p.gallery_item_id=i.id
            and p.subject_user_id=i.owner_id
            and r.status='active'
            and (select auth.uid()) in (r.initiator_id,r.invitee_id)
            and p.subject_user_id in (r.initiator_id,r.invitee_id)
            and p.selected_by in (r.initiator_id,r.invitee_id)
            and public.is_age_verified(r.initiator_id)
            and public.is_age_verified(r.invitee_id)
            and not exists (
              select 1 from public.blocks b
              where (b.blocker_id=r.initiator_id and b.blocked_id=r.invitee_id)
                 or (b.blocker_id=r.invitee_id and b.blocked_id=r.initiator_id)
            )
        )
      )
  );
$$;

revoke all on function public.can_read_private_gallery_object(text)
  from public,anon;
grant execute on function public.can_read_private_gallery_object(text)
  to authenticated;

-- A role swap changes who the relation profile represents. Clear the old
-- selection so the newly submissive participant is not shown with the former one.
create or replace function public.reset_relationship_private_profile_photo_on_role_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_subject uuid;
  new_subject uuid;
begin
  old_subject := case
    when coalesce(old.initiator_relation_role,'undefined') in ('sub','slave') then old.initiator_id
    when coalesce(old.invitee_relation_role,'undefined') in ('sub','slave') then old.invitee_id
    else null
  end;
  new_subject := case
    when coalesce(new.initiator_relation_role,'undefined') in ('sub','slave') then new.initiator_id
    when coalesce(new.invitee_relation_role,'undefined') in ('sub','slave') then new.invitee_id
    else null
  end;

  if old_subject is distinct from new_subject then
    delete from public.relationship_private_profile_photos
    where relationship_id=new.id;
  end if;
  return new;
end;
$$;

revoke all on function public.reset_relationship_private_profile_photo_on_role_change()
  from public,anon,authenticated;
drop trigger if exists reset_relationship_private_profile_photo_on_role_change
  on public.relationships;
create trigger reset_relationship_private_profile_photo_on_role_change
after update of initiator_relation_role,invitee_relation_role
on public.relationships
for each row
execute function public.reset_relationship_private_profile_photo_on_role_change();

comment on table public.relationship_private_profile_photos is
  'Relationship-only avatar selected by the governing participant from the other participant private gallery. Never modifies public profile photo.';
