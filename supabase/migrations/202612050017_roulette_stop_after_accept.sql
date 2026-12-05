-- DOMINUS Roulette: participants can stop an already accepted activity at any time.
-- An accepted round remains visible as active until either participant stops it.

alter table public.roulette_sessions
  drop constraint if exists roulette_sessions_status_check;

alter table public.roulette_sessions
  add constraint roulette_sessions_status_check
  check (status in ('waiting','revealed','accepted','declined','cancelled','stopped'));

create or replace function public.stop_roulette_session(target_session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into session_row
  from public.roulette_sessions s
  where s.id = target_session_id
  for update;

  if not found or not public.is_relationship_participant(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;

  if session_row.status <> 'accepted' then
    raise exception 'Only an accepted activity can be stopped';
  end if;

  update public.roulette_sessions
     set status = 'stopped', resolved_at = now()
   where id = target_session_id;

  return true;
end;
$$;

revoke all on function public.stop_roulette_session(uuid) from public, anon;
grant execute on function public.stop_roulette_session(uuid) to authenticated;

comment on function public.stop_roulette_session(uuid) is
  'Either participant may stop an accepted Roulette activity at any time. Stopping is final and never triggers a penalty.';
