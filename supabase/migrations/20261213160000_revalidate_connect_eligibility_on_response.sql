-- Revalidate both participants at the moment a pending invitation or counterproposal
-- becomes an active relationship. A later consent withdrawal or block must win
-- over an earlier invitation. Decline remains available as an independent exit.
create or replace function public.respond_to_relationship_invitation(
  target_relationship_id uuid,
  response text,
  chosen_initiator_role text default null,
  chosen_invitee_role text default null
)
returns public.relationships
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if response is null then
    raise exception 'Unsupported response';
  end if;

  select * into rel
  from public.relationships
  where id = target_relationship_id
  for update;

  if not found then
    raise exception 'Relationship not found';
  end if;

  -- Accepting either the original invitation or its counterproposal creates an
  -- active relationship. A counterproposal is also a new interaction and must
  -- not proceed after either participant has withdrawn eligibility or blocked.
  if response in ('accept','counter','accept_counter') then
    if not public.is_age_verified(rel.initiator_id)
       or not public.is_age_verified(rel.invitee_id)
       or not public.has_active_profile_consent(rel.initiator_id)
       or not public.has_active_profile_consent(rel.invitee_id)
       or not public.can_access_relationship_content(rel.id)
       or exists (
         select 1 from public.blocks b
         where (b.blocker_id=rel.initiator_id and b.blocked_id=rel.invitee_id)
            or (b.blocker_id=rel.invitee_id and b.blocked_id=rel.initiator_id)
       ) then
      raise exception 'Both participants must remain age-verified, consenting and unblocked';
    end if;
  end if;

  if response = 'accept' then
    if rel.status <> 'pending' or rel.invitee_id <> auth.uid() then
      raise exception 'Only the invitee can accept a pending invitation';
    end if;
    update public.relationships
      set status='active', accepted_at=now()
      where id=rel.id
      returning * into rel;

  elsif response = 'counter' then
    if rel.status <> 'pending' or rel.invitee_id <> auth.uid() then
      raise exception 'Only the invitee can counter a pending invitation';
    end if;
    if chosen_initiator_role is null
       or chosen_invitee_role is null
       or chosen_initiator_role not in ('dominant','slave','undefined')
       or chosen_invitee_role not in ('dominant','slave','undefined') then
      raise exception 'Invalid role selection';
    end if;
    if not (
      (chosen_initiator_role='undefined' and chosen_invitee_role='undefined')
      or (chosen_initiator_role='dominant' and chosen_invitee_role='slave')
      or (chosen_initiator_role='slave' and chosen_invitee_role='dominant')
    ) then
      raise exception 'Role pairing is not complementary';
    end if;
    update public.relationships
      set status='counter_proposed',
          initiator_relation_role=chosen_initiator_role,
          invitee_relation_role=chosen_invitee_role,
          accepted_at=null
      where id=rel.id
      returning * into rel;

  elsif response = 'accept_counter' then
    if rel.status <> 'counter_proposed' or rel.initiator_id <> auth.uid() then
      raise exception 'Only the original proposer can accept a counterproposal';
    end if;
    update public.relationships
      set status='active', accepted_at=now()
      where id=rel.id
      returning * into rel;

  elsif response = 'decline' then
    if rel.status not in ('pending','counter_proposed')
       or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
      raise exception 'Invitation cannot be declined by this user';
    end if;
    update public.relationships
      set status='declined', ended_at=now()
      where id=rel.id
      returning * into rel;
  else
    raise exception 'Unsupported response';
  end if;

  return rel;
end;
$$;

revoke all on function public.respond_to_relationship_invitation(uuid,text,text,text) from public, anon;
grant execute on function public.respond_to_relationship_invitation(uuid,text,text,text) to authenticated;
