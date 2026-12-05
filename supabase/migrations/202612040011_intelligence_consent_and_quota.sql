-- DOMINUS INTELLIGENCE: explicit AI-processing consent and per-user daily quota.
-- Sensitive scenario inputs are processed in memory and are not stored by this schema.

create table public.ai_processing_consents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  policy_version text not null,
  granted_at timestamptz not null default now(),
  withdrawn_at timestamptz,
  constraint ai_consent_policy_length check (char_length(policy_version) between 1 and 80)
);

create index ai_processing_consents_active_idx
  on public.ai_processing_consents(user_id, withdrawn_at, granted_at desc);

create or replace function public.guard_ai_consent_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if old.id <> new.id
     or old.user_id <> new.user_id
     or old.policy_version <> new.policy_version
     or old.granted_at <> new.granted_at then
    raise exception 'AI consent history is immutable';
  end if;
  if old.withdrawn_at is not null or new.withdrawn_at is null then
    raise exception 'AI consent can only be withdrawn once';
  end if;
  return new;
end;
$$;

create trigger ai_processing_consents_guard_update
before update on public.ai_processing_consents
for each row execute function public.guard_ai_consent_update();

alter table public.ai_processing_consents enable row level security;

create policy "users read own AI processing consents"
on public.ai_processing_consents for select to authenticated
using (user_id = auth.uid());

create policy "verified adults grant own AI processing consent"
on public.ai_processing_consents for insert to authenticated
with check (
  user_id = auth.uid()
  and public.can_submit_profile_consent()
);

create policy "users withdraw own AI processing consent"
on public.ai_processing_consents for update to authenticated
using (user_id = auth.uid() and withdrawn_at is null)
with check (user_id = auth.uid() and withdrawn_at is not null);

create table public.intelligence_usage (
  user_id uuid not null references auth.users(id) on delete cascade,
  usage_day date not null,
  request_count integer not null default 0 check (request_count between 0 and 5),
  updated_at timestamptz not null default now(),
  primary key(user_id, usage_day)
);

alter table public.intelligence_usage enable row level security;
-- No direct API policies or table grants. Only the quota function can mutate this table.

create or replace function public.can_use_intelligence()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    auth.uid() is not null
    and public.is_age_verified(auth.uid())
    and exists (
      select 1 from public.ai_processing_consents c
      where c.user_id = auth.uid()
        and c.withdrawn_at is null
    );
$$;

create or replace function public.consume_intelligence_quota()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := auth.uid();
  allowed boolean := false;
begin
  if current_user_id is null or not public.can_use_intelligence() then
    return false;
  end if;

  insert into public.intelligence_usage(user_id, usage_day, request_count)
  values (current_user_id, (now() at time zone 'utc')::date, 1)
  on conflict (user_id, usage_day)
  do update set
    request_count = public.intelligence_usage.request_count + 1,
    updated_at = now()
  where public.intelligence_usage.request_count < 5
  returning true into allowed;

  return coalesce(allowed, false);
end;
$$;

revoke all on table public.ai_processing_consents, public.intelligence_usage from public, anon, authenticated;
grant select, insert on table public.ai_processing_consents to authenticated;
grant update (withdrawn_at) on table public.ai_processing_consents to authenticated;

revoke execute on function public.guard_ai_consent_update() from public, anon, authenticated;
revoke execute on function public.can_use_intelligence() from public, anon, authenticated;
revoke execute on function public.consume_intelligence_quota() from public, anon, authenticated;
grant execute on function public.can_use_intelligence() to authenticated;
grant execute on function public.consume_intelligence_quota() to authenticated;

comment on table public.ai_processing_consents is
  'Separate, revocable opt-in for sending user-provided scenario inputs to the AI processor. Consent history is immutable.';
comment on table public.intelligence_usage is
  'Internal per-user UTC daily request counter. No direct client table access.';
