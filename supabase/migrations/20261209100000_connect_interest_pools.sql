-- CONNECT role intent is selected per profile pair. Keep the general swipe pool
-- inclusive, and expose separate incoming slave / dominant interest pools.
create or replace function public.get_connect_interest_pool(target_intent text default null)
returns table (
  id uuid,
  handle text,
  display_name text,
  city text,
  bio text,
  avatar_path text,
  created_at timestamptz,
  relation_intent text
)
language sql
stable
security invoker
set search_path = ''
as $$
  select p.id, p.handle, p.display_name, p.city, p.bio, p.avatar_path,
         p.created_at, l.relation_intent
  from public.likes l
  join public.profiles p on p.id = l.sender_id
  where auth.uid() is not null
    and l.recipient_id = auth.uid()
    and (target_intent is null or l.relation_intent = target_intent)
    and (target_intent is null or target_intent in ('slave','dominant'))
    and public.can_view_profile(p.id)
    and not exists (
      select 1
      from public.relationships r
      where (r.initiator_id = auth.uid() and r.invitee_id = p.id)
         or (r.initiator_id = p.id and r.invitee_id = auth.uid())
    )
  order by l.created_at desc
  limit 500;
$$;

revoke all on function public.get_connect_interest_pool(text) from public, anon;
grant execute on function public.get_connect_interest_pool(text) to authenticated;

comment on function public.get_connect_interest_pool(text) is
  'Returns profiles who explicitly selected the authenticated user as their intended relationship role, or all incoming intents when target_intent is null. Profile visibility, consent, age and block checks still apply.';
