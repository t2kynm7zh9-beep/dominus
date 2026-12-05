-- DOMINUS private profile preferences
-- These are private owner-only settings. They are never exposed in discovery,
-- matches, chat, shared Roulette or AI requests by this migration.

create table public.profile_preference_consents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  purpose text not null default 'private_profile_preferences'
    check (purpose = 'private_profile_preferences'),
  consent_text_version text not null,
  granted_at timestamptz not null default now(),
  withdrawn_at timestamptz
);

create index profile_preference_consents_active_idx
  on public.profile_preference_consents (user_id, withdrawn_at);

create unique index profile_preference_consents_one_active_idx
  on public.profile_preference_consents (user_id)
  where withdrawn_at is null;

create table public.profile_preferences (
  user_id uuid primary key references auth.users(id) on delete cascade,
  connection_goals text[] not null default '{}'::text[],
  interaction_modes text[] not null default '{}'::text[],
  interest_themes text[] not null default '{}'::text[],
  communication_style text not null default 'not_set',
  updated_at timestamptz not null default now(),
  constraint profile_preferences_goals_allowed check (
    cardinality(connection_goals) <= 6
    and connection_goals <@ array[
      'relationship','friendship','community','long_term_dynamic',
      'exploration','not_sure'
    ]::text[]
  ),
  constraint profile_preferences_modes_allowed check (
    cardinality(interaction_modes) <= 3
    and interaction_modes <@ array['online','in_person','hybrid']::text[]
  ),
  constraint profile_preferences_themes_allowed check (
    cardinality(interest_themes) <= 8
    and interest_themes <@ array[
      'communication','trust','structure','service','rituals','games',
      'creativity','learning','care','leadership','collaboration'
    ]::text[]
  ),
  constraint profile_preferences_communication_allowed check (
    communication_style in ('not_set','direct','thoughtful','structured','spontaneous')
  )
);

create or replace function public.guard_profile_preference_consent_update()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if old.user_id <> new.user_id
     or old.purpose <> new.purpose
     or old.consent_text_version <> new.consent_text_version
     or old.granted_at <> new.granted_at
     or old.id <> new.id then
    raise exception 'Preference consent history is immutable';
  end if;
  if old.withdrawn_at is not null or new.withdrawn_at is null then
    raise exception 'Preference consent can only be withdrawn once';
  end if;
  return new;
end;
$$;

create or replace function public.delete_private_preferences_on_withdrawal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.withdrawn_at is null and new.withdrawn_at is not null then
    delete from public.profile_preferences where user_id = old.user_id;
  end if;
  return new;
end;
$$;

create trigger profile_preference_consents_guard_update
before update on public.profile_preference_consents
for each row execute function public.guard_profile_preference_consent_update();

create trigger profile_preference_consents_delete_data
after update of withdrawn_at on public.profile_preference_consents
for each row execute function public.delete_private_preferences_on_withdrawal();

create trigger profile_preferences_set_updated_at
before update on public.profile_preferences
for each row execute function public.set_updated_at();

alter table public.profile_preference_consents enable row level security;
alter table public.profile_preferences enable row level security;

create policy "users read their own preference consent history"
on public.profile_preference_consents for select to authenticated
using (user_id = auth.uid());

create policy "verified adults record their own preference consent"
on public.profile_preference_consents for insert to authenticated
with check (
  user_id = auth.uid()
  and purpose = 'private_profile_preferences'
  and public.can_submit_profile_consent()
);

create policy "users may withdraw their own preference consent"
on public.profile_preference_consents for update to authenticated
using (user_id = auth.uid() and withdrawn_at is null)
with check (user_id = auth.uid() and withdrawn_at is not null);

create policy "users read their own private preferences"
on public.profile_preferences for select to authenticated
using (user_id = auth.uid());

create policy "verified users manage preferences with active consent"
on public.profile_preferences for insert to authenticated
with check (
  user_id = auth.uid()
  and public.can_submit_profile_consent()
  and exists (
    select 1 from public.profile_preference_consents c
    where c.user_id = auth.uid()
      and c.purpose = 'private_profile_preferences'
      and c.withdrawn_at is null
  )
);

create policy "verified users update preferences with active consent"
on public.profile_preferences for update to authenticated
using (user_id = auth.uid())
with check (
  user_id = auth.uid()
  and public.can_submit_profile_consent()
  and exists (
    select 1 from public.profile_preference_consents c
    where c.user_id = auth.uid()
      and c.purpose = 'private_profile_preferences'
      and c.withdrawn_at is null
  )
);

create policy "users delete their own private preferences"
on public.profile_preferences for delete to authenticated
using (user_id = auth.uid());

revoke all on public.profile_preference_consents, public.profile_preferences
from public, anon, authenticated;
grant select, insert, update on public.profile_preference_consents to authenticated;
grant select, insert, update, delete on public.profile_preferences to authenticated;

revoke all on function public.guard_profile_preference_consent_update() from public, anon, authenticated;
revoke all on function public.delete_private_preferences_on_withdrawal() from public, anon, authenticated;

comment on table public.profile_preference_consents is
  'Separate, revocable consent history for private profile preference processing.';
comment on table public.profile_preferences is
  'Private owner-only preference settings. Never expose through public profile, match, chat or AI APIs without a separately reviewed consent flow.';
