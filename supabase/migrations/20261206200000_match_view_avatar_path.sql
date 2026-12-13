-- Expose only the private storage path (never a public URL) through the
-- existing mutual-match view. Signed URLs are generated client-side after RLS.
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
  profile.bio,
  profile.avatar_path
from public.likes outgoing
join public.likes incoming
  on incoming.sender_id = outgoing.recipient_id
 and incoming.recipient_id = outgoing.sender_id
join public.profiles profile
  on profile.id = outgoing.recipient_id
where outgoing.sender_id = auth.uid()
  and public.can_view_profile(outgoing.recipient_id);
