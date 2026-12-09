-- Private, relationship-scoped online presence.
-- Presence is a single expiring heartbeat, not an activity history or last-seen log.

alter table public.profiles
  add column if not exists show_online_status boolean not null default false;

create table if not exists public.user_presence (
  user_id uuid primary key references auth.users(id) on delete cascade,
  last_heartbeat_at timestamptz not null
);

alter table public.user_presence enable row level security;
revoke all on table public.user_presence from public, anon, authenticated;

create or replace function public.set_my_online_presence()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if not exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and p.show_online_status = true
  ) or not public.is_age_verified(auth.uid())
    or not public.has_active_profile_consent(auth.uid()) then
    delete from public.user_presence where user_id = auth.uid();
    return false;
  end if;

  insert into public.user_presence(user_id, last_heartbeat_at)
  values (auth.uid(), clock_timestamp())
  on conflict (user_id) do update
    set last_heartbeat_at = excluded.last_heartbeat_at;

  return true;
end;
$$;

create or replace function public.clear_my_online_presence()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  delete from public.user_presence where user_id = auth.uid();
  return true;
end;
$$;

create or replace function public.get_online_status(p_user_ids uuid[])
returns table(user_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  with requested as (
    select distinct requested_id as id
    from unnest(coalesce(p_user_ids, array[]::uuid[])) as requested_id
    where requested_id is not null
    limit 100
  )
  select target.id
  from requested target
  join public.profiles p on p.id = target.id
  join public.user_presence presence
    on presence.user_id = target.id
   and presence.last_heartbeat_at > clock_timestamp() - interval '90 seconds'
  where auth.uid() is not null
    and public.is_age_verified(auth.uid())
    and target.id <> auth.uid()
    and p.show_online_status = true
    and public.is_age_verified(target.id)
    and public.has_active_profile_consent(target.id)
    and not exists (
      select 1 from public.blocks b
      where (b.blocker_id = auth.uid() and b.blocked_id = target.id)
         or (b.blocker_id = target.id and b.blocked_id = auth.uid())
    )
    and (
      exists (
        select 1
        from public.likes mine
        join public.likes theirs
          on theirs.sender_id = target.id
         and theirs.recipient_id = auth.uid()
        where mine.sender_id = auth.uid()
          and mine.recipient_id = target.id
      )
      or exists (
        select 1
        from public.relationships r
        where r.status = 'active'
          and (
            (r.initiator_id = auth.uid() and r.invitee_id = target.id)
            or (r.initiator_id = target.id and r.invitee_id = auth.uid())
          )
      )
    );
$$;

revoke all on function public.set_my_online_presence() from public, anon;
revoke all on function public.clear_my_online_presence() from public, anon;
revoke all on function public.get_online_status(uuid[]) from public, anon;
grant execute on function public.set_my_online_presence() to authenticated;
grant execute on function public.clear_my_online_presence() to authenticated;
grant execute on function public.get_online_status(uuid[]) to authenticated;

comment on table public.user_presence is
  'One expiring online heartbeat per account. No activity history; rows become invisible after 90 seconds without refresh.';
comment on column public.profiles.show_online_status is
  'Whether this member consents to show a simple online indicator to mutual Connect matches and active relationship partners.';
