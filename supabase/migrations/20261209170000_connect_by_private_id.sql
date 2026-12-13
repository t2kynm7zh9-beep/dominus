-- A privately shared DOMINUS ID is a bearer invitation address. It may
-- create a Connect request even when the recipient opted out of public discovery.
-- Age assurance, active profile consent, sender visibility, and mutual blocks
-- remain mandatory.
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
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_public_id is null or target_public_id !~ '^DOM-[0-9A-F]{32}$' then
    raise exception 'A valid, exact DOMINUS ID is required';
  end if;
  if target_initiator_role not in ('dominant','slave','undefined') then
    raise exception 'Invalid relationship role proposal';
  end if;
  if not public.is_age_verified(auth.uid())
     or not public.has_active_profile_consent(auth.uid())
     or not exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_visible=true) then
    raise exception 'Your visible, age-verified profile and active consent are required';
  end if;

  select p.id into recipient_id
  from public.profiles p
  where p.public_id=target_public_id
    and p.id<>auth.uid();
  if not found
     or not public.is_age_verified(recipient_id)
     or not public.has_active_profile_consent(recipient_id) then
    raise exception 'The shared DOMINUS ID is invalid or its owner is not eligible';
  end if;

  if exists(
    select 1 from public.blocks b
    where (b.blocker_id=auth.uid() and b.blocked_id=recipient_id)
       or (b.blocker_id=recipient_id and b.blocked_id=auth.uid())
  ) then
    raise exception 'This profile is not available for Connect';
  end if;

  if exists(
    select 1 from public.relationships r
    where r.status in ('pending','counter_proposed','active','paused')
      and ((r.initiator_id=auth.uid() and r.invitee_id=recipient_id)
        or (r.initiator_id=recipient_id and r.invitee_id=auth.uid()))
  ) then
    raise exception 'A pending or active relationship already exists';
  end if;

  recipient_role:=case
    when target_initiator_role='dominant' then 'slave'
    when target_initiator_role='slave' then 'dominant'
    else 'undefined'
  end;

  insert into public.relationships(
    initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role
  ) values (
    auth.uid(),recipient_id,'pending',target_initiator_role,recipient_role
  ) returning id into relationship_id;

  return relationship_id;
end;
$$;

revoke all on function public.create_connect_invitation_by_public_id(text,text) from public,anon;
grant execute on function public.create_connect_invitation_by_public_id(text,text) to authenticated;

comment on function public.create_connect_invitation_by_public_id(text,text) is
  'Creates a Connect invitation using an exact privately shared DOMINUS ID, even when the recipient is hidden from public discovery, while preserving age, consent, visibility of the sender and block safeguards.';
