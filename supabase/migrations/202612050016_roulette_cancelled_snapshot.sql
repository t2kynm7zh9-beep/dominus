-- Preserve completion criteria in cancelled sessions after a result was revealed.
-- A waiting session has no activity snapshot; a cancelled session may or may not.

alter table public.roulette_sessions
  drop constraint if exists roulette_session_completion_check;

alter table public.roulette_sessions
  add constraint roulette_session_completion_check
  check (
    (status = 'waiting' and completion_criteria is null)
    or
    (status in ('revealed','accepted','declined') and completion_criteria is not null)
    or status = 'cancelled'
  );
