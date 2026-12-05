-- Make consent records append-only except for a one-way withdrawal timestamp.
create or replace function public.guard_profile_consent_update()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if old.user_id <> new.user_id
     or old.purpose <> new.purpose
     or old.consent_text_version <> new.consent_text_version
     or old.granted_at <> new.granted_at
     or old.id <> new.id then
    raise exception 'Consent history is immutable';
  end if;

  if old.withdrawn_at is not null or new.withdrawn_at is null then
    raise exception 'Consent can only be withdrawn once';
  end if;

  return new;
end;
$$;

drop trigger if exists profile_consents_guard_update on public.profile_consents;
create trigger profile_consents_guard_update
before update on public.profile_consents
for each row execute function public.guard_profile_consent_update();

drop policy if exists "users may withdraw their own consent" on public.profile_consents;
create policy "users may withdraw their own consent"
on public.profile_consents for update to authenticated
using (user_id = auth.uid() and withdrawn_at is null)
with check (user_id = auth.uid() and withdrawn_at is not null);
