-- Relationship intent belongs to a specific profile pair, never to the user's profile.
alter table public.likes
  add column if not exists relation_intent text not null default 'normal'
  check (relation_intent in ('slave', 'dominant', 'normal'));

comment on column public.likes.relation_intent is
  'The sender intent for this specific recipient: slave, dominant, or normal. It is not a permanent profile role.';

-- Profile roles are not part of profile creation; relationship roles are agreed later.
alter table public.profiles alter column role drop not null;

-- Remove the earlier, now-obsolete profile-level preference if that migration was applied.
alter table public.profiles drop column if exists connect_role_preference;

create index if not exists likes_recipient_intent_created_idx
  on public.likes (recipient_id, relation_intent, created_at desc);

-- The recipient can browse only people who explicitly selected "slave for me".
-- SECURITY INVOKER preserves the existing RLS rules on likes, profiles and relationships.
create or replace function public.get_slave_interest_pool()
returns table (
  id uuid,
  handle text,
  display_name text,
  city text,
  bio text,
  avatar_path text,
  created_at timestamptz
)
language sql
stable
security invoker
set search_path = ''
as $$
  select p.id, p.handle, p.display_name, p.city, p.bio, p.avatar_path, p.created_at
  from public.likes l
  join public.profiles p on p.id = l.sender_id
  where auth.uid() is not null
    and l.recipient_id = auth.uid()
    and l.relation_intent = 'slave'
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

revoke all on function public.get_slave_interest_pool() from public, anon;
grant execute on function public.get_slave_interest_pool() to authenticated;

comment on function public.get_slave_interest_pool() is
  'Returns profiles that have explicitly selected the current user as the person they want to be a slave for, subject to normal profile visibility, age, consent, and block policies.';
