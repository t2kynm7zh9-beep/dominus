-- hide_online applies to the participant receiving the action (the Sub/Slave),
-- and hides that participant's presence from the assigned Top only.
create or replace function public.get_online_status(p_user_ids uuid[])
returns table(user_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  with requested as(
    select distinct requested_id as id
    from unnest(coalesce(p_user_ids,array[]::uuid[])) as requested_id
    where requested_id is not null
    limit 100
  )
  select target.id
  from requested target
  join public.user_presence presence
    on presence.user_id=target.id
   and presence.last_heartbeat_at>now()-interval '90 seconds'
  where auth.uid() is not null
    and public.is_age_verified(auth.uid())
    and target.id<>auth.uid()
    and public.is_age_verified(target.id)
    and public.has_active_profile_consent(target.id)
    and not exists(
      select 1 from public.blocks b
      where (b.blocker_id=auth.uid() and b.blocked_id=target.id)
         or (b.blocker_id=target.id and b.blocked_id=auth.uid())
    )
    and exists(
      select 1
      from public.relationships r
      join public.relationship_presence_preferences pref
        on pref.relationship_id=r.id
       and pref.visible_user_id=target.id
       and pref.enabled=true
      where r.status='active'
        and ((r.initiator_id=auth.uid() and r.invitee_id=target.id)
          or (r.initiator_id=target.id and r.invitee_id=auth.uid()))
        and (
          (r.initiator_id=target.id and r.initiator_relation_role in ('dominant','undefined'))
          or (r.invitee_id=target.id and r.invitee_relation_role in ('dominant','undefined'))
        )
        and not (
          public.has_active_relationship_point_action(r.id,target.id,'hide_online')
          and (
            (r.initiator_id=target.id and r.initiator_relation_role in ('sub','slave')
              and r.invitee_id=auth.uid() and r.invitee_relation_role='dominant')
            or
            (r.invitee_id=target.id and r.invitee_relation_role in ('sub','slave')
              and r.initiator_id=auth.uid() and r.initiator_relation_role='dominant')
          )
        )
    );
$$;
revoke all on function public.get_online_status(uuid[]) from public,anon;
grant execute on function public.get_online_status(uuid[]) to authenticated;
