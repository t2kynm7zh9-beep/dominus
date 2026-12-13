-- Exact DOMINUS-ID discovery is intentionally separate from public Connect
-- visibility. Hidden profiles stay out of swipe/public discovery, but two
-- eligible adults who exchange IDs can still find and invite one another.
create or replace function public.lookup_profile_by_public_id(p_public_id text)
returns table (
  id uuid,
  handle text,
  display_name text,
  role text,
  city text,
  bio text,
  avatar_path text,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.handle, p.display_name, p.role, p.city, p.bio, p.avatar_path, p.created_at
  from public.profiles p
  where auth.uid() is not null
    and p_public_id ~ '^DOM-[0-9A-F]{32}$'
    and p.public_id = p_public_id
    and p.id <> auth.uid()
    and p.is_visible = true
    and public.is_age_verified(auth.uid())
    and public.has_active_profile_consent(auth.uid())
    and exists (
      select 1
      from public.profiles own_profile
      where own_profile.id = auth.uid()
        and own_profile.is_visible = true
    )
    and public.is_age_verified(p.id)
    and public.has_active_profile_consent(p.id)
    and not exists (
      select 1 from public.blocks b
      where (b.blocker_id = auth.uid() and b.blocked_id = p.id)
         or (b.blocker_id = p.id and b.blocked_id = auth.uid())
    )
  limit 1;
$$;

create or replace function public.create_connect_invitation_by_public_id(
  target_public_id text,
  target_initiator_role text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  recipient_id uuid;
  recipient_role text;
  relationship_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if target_public_id is null or target_public_id !~ '^DOM-[0-9A-F]{32}$' then
    raise exception 'A valid, exact DOMINUS ID is required';
  end if;

  if target_initiator_role is null
     or target_initiator_role not in ('dominant','slave','undefined') then
    raise exception 'Invalid relationship role proposal';
  end if;

  if not public.is_age_verified(auth.uid())
     or not public.has_active_profile_consent(auth.uid())
     or not exists (
       select 1 from public.profiles own_profile
       where own_profile.id = auth.uid()
         and own_profile.is_visible = true
     ) then
    raise exception 'Your visible, age-verified profile and active consent are required';
  end if;

  select p.id into recipient_id
  from public.profiles p
  where p.public_id = target_public_id
    and p.id <> auth.uid()
    and p.is_visible = true
;

  if not found
     or not public.is_age_verified(recipient_id)
     or not public.has_active_profile_consent(recipient_id) then
    raise exception 'The shared DOMINUS ID is invalid or its owner is not eligible';
  end if;

  if exists (
    select 1 from public.blocks b
    where (b.blocker_id = auth.uid() and b.blocked_id = recipient_id)
       or (b.blocker_id = recipient_id and b.blocked_id = auth.uid())
  ) then
    raise exception 'This profile is not available for Connect';
  end if;

  if exists (
    select 1 from public.relationships r
    where r.status in ('pending','counter_proposed','active','paused')
      and ((r.initiator_id = auth.uid() and r.invitee_id = recipient_id)
        or (r.initiator_id = recipient_id and r.invitee_id = auth.uid()))
  ) then
    raise exception 'A pending or active relationship already exists';
  end if;

  recipient_role := case
    when target_initiator_role = 'dominant' then 'slave'
    when target_initiator_role = 'slave' then 'dominant'
    else 'undefined'
  end;

  insert into public.relationships(
    initiator_id, invitee_id, status, initiator_relation_role, invitee_relation_role
  ) values (
    auth.uid(), recipient_id, 'pending', target_initiator_role, recipient_role
  ) returning id into relationship_id;

  return relationship_id;
end;
$$;

revoke all on function public.lookup_profile_by_public_id(text) from public, anon;
grant execute on function public.lookup_profile_by_public_id(text) to authenticated;

revoke all on function public.create_connect_invitation_by_public_id(text,text) from public, anon;
grant execute on function public.create_connect_invitation_by_public_id(text,text) to authenticated;

comment on function public.lookup_profile_by_public_id(text) is
  'Resolves one exact DOMINUS ID for eligible adults with active consent, independent of public swipe visibility; blocks and profile eligibility still apply.';
comment on function public.create_connect_invitation_by_public_id(text,text) is
  'Creates a direct Connect invitation by exact DOMINUS ID when both participants are age-verified, have active consent and are not blocked, regardless of public swipe visibility.';
