-- Allow the terminal 'stopped' state to retain the revealed activity snapshot.
alter table public.roulette_sessions
  drop constraint if exists roulette_session_completion_check;

alter table public.roulette_sessions
  add constraint roulette_session_completion_check
  check (
    (status = 'waiting' and completion_criteria is null)
    or
    (status in ('revealed','accepted','declined','stopped') and completion_criteria is not null)
    or status = 'cancelled'
  );
