-- Expose both sides' per-profile swipe intent on mutual matches.
create or replace view public.matches as
select
  outgoing.recipient_id as match_user_id,
  greatest(outgoing.created_at, incoming.created_at) as matched_at,
  profile.handle,
  profile.display_name,
  profile.role,
  profile.city,
  profile.bio,
  profile.avatar_path,
  outgoing.relation_intent as my_intent,
  incoming.relation_intent as their_intent
from public.likes outgoing
join public.likes incoming
  on incoming.sender_id = outgoing.recipient_id
 and incoming.recipient_id = outgoing.sender_id
join public.profiles profile on profile.id = outgoing.recipient_id
where outgoing.sender_id = auth.uid()
  and public.can_view_profile(outgoing.recipient_id);

comment on view public.matches is
  'Mutual likes with each participant’s intent for this specific profile pair.';
