-- DOMINUS CONNECT: expose mutual likes as policy-filtered matches.
-- A match is derived from two independent likes; it is not consent to chat or activity.
-- security_invoker ensures underlying table grants and RLS apply as the signed-in user.

create or replace view public.matches
with (security_invoker = true)
as
select
  outgoing.recipient_id as match_user_id,
  greatest(outgoing.created_at, incoming.created_at) as matched_at,
  profile.handle,
  profile.display_name,
  profile.role,
  profile.city,
  profile.bio
from public.likes as outgoing
join public.likes as incoming
  on incoming.sender_id = outgoing.recipient_id
 and incoming.recipient_id = outgoing.sender_id
join public.profiles as profile
  on profile.id = outgoing.recipient_id
where outgoing.sender_id = auth.uid()
  and public.can_view_profile(outgoing.recipient_id);

revoke all on table public.matches from public, anon, authenticated;
grant select on table public.matches to authenticated;

comment on view public.matches is
  'Derived mutual-like list. Requires authenticated SELECT privileges and underlying RLS. A match is not consent to chat or any activity.';
