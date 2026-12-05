-- DOMINUS report moderation: trusted moderator claims, audited decisions, no client-side role assignment.
-- A moderator role must be assigned only through trusted Supabase admin/server tooling
-- in auth.users.app_metadata. Never use user_metadata or a browser-controlled profile field.

alter table public.reports
  add column if not exists reviewed_by uuid references auth.users(id) on delete set null,
  add column if not exists reviewed_at timestamptz,
  add column if not exists resolution_note text;

alter table public.reports
  add constraint reports_resolution_note_length
  check (resolution_note is null or char_length(resolution_note) <= 1000);

create table public.report_moderation_events (
  id uuid primary key default gen_random_uuid(),
  report_id uuid not null references public.reports(id) on delete cascade,
  moderator_id uuid not null references auth.users(id) on delete restrict,
  previous_status text not null check (previous_status in ('received','reviewing','resolved','dismissed')),
  new_status text not null check (new_status in ('received','reviewing','resolved','dismissed')),
  note text,
  created_at timestamptz not null default now(),
  constraint moderation_event_note_length check (note is null or char_length(note) <= 1000)
);

create index report_moderation_events_report_idx
  on public.report_moderation_events(report_id, created_at desc);

alter table public.report_moderation_events enable row level security;

create or replace function public.is_dom_moderator()
returns boolean
language sql
stable
security invoker
set search_path = ''
as $$
  select coalesce(auth.jwt() -> 'app_metadata' ->> 'role' = 'moderator', false);
$$;

revoke all on function public.is_dom_moderator() from public, anon;
grant execute on function public.is_dom_moderator() to authenticated;

drop policy if exists "users read reports they submitted" on public.reports;
create policy "reporters and moderators read reports"
on public.reports for select to authenticated
using (reporter_id = auth.uid() or public.is_dom_moderator());

create policy "moderators read moderation audit"
on public.report_moderation_events for select to authenticated
using (public.is_dom_moderator());

revoke all on public.report_moderation_events from public, anon, authenticated;
grant select on public.report_moderation_events to authenticated;

create or replace function public.moderate_report(
  target_report_id uuid,
  next_status text,
  moderator_note text default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  previous text;
begin
  if auth.uid() is null or not public.is_dom_moderator() then
    raise exception 'Moderator access required' using errcode = '42501';
  end if;

  if next_status not in ('reviewing','resolved','dismissed') then
    raise exception 'Unsupported moderation status' using errcode = '22023';
  end if;

  if moderator_note is not null and char_length(moderator_note) > 1000 then
    raise exception 'Moderation note is too long' using errcode = '22023';
  end if;

  select status into previous
  from public.reports
  where id = target_report_id
  for update;

  if previous is null then
    raise exception 'Report not found' using errcode = 'P0002';
  end if;

  if previous in ('resolved','dismissed') then
    raise exception 'Closed reports cannot be changed' using errcode = '55000';
  end if;

  update public.reports
  set status = next_status,
      reviewed_by = auth.uid(),
      reviewed_at = now(),
      resolution_note = nullif(btrim(moderator_note),'')
  where id = target_report_id;

  insert into public.report_moderation_events
    (report_id,moderator_id,previous_status,new_status,note)
  values
    (target_report_id,auth.uid(),previous,next_status,nullif(btrim(moderator_note),''));

  return true;
end;
$$;

revoke all on function public.moderate_report(uuid,text,text) from public, anon;
grant execute on function public.moderate_report(uuid,text,text) to authenticated;

comment on function public.is_dom_moderator() is
  'Moderator authorization from trusted auth.users.app_metadata role claim; never client-editable user_metadata.';
comment on function public.moderate_report(uuid,text,text) is
  'Audited moderator-only report transition. Terminal states cannot be reopened.';
