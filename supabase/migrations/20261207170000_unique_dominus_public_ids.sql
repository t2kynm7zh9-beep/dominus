-- Give every profile a permanent, independently random public identifier.
-- Do not derive it from auth.users.id: the public ID must never reveal the
-- account UUID. A random UUID supplies 122 bits of unguessable entropy.
alter table public.profiles
  add column if not exists public_id text
  default ('DOM-' || upper(replace(gen_random_uuid()::text, '-', '')));

update public.profiles
set public_id = 'DOM-' || upper(replace(gen_random_uuid()::text, '-', ''))
where public_id is null;

alter table public.profiles
  alter column public_id set not null,
  alter column public_id set default ('DOM-' || upper(replace(gen_random_uuid()::text, '-', '')));

create unique index if not exists profiles_public_id_unique
  on public.profiles (public_id);

create or replace function public.guard_profile_public_id()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.public_id := 'DOM-' || upper(replace(gen_random_uuid()::text, '-', ''));
  elsif new.public_id is distinct from old.public_id then
    raise exception 'DOMINUS public ID is immutable';
  end if;
  return new;
end;
$$;

drop trigger if exists profiles_guard_public_id on public.profiles;
create trigger profiles_guard_public_id
before insert or update of public_id on public.profiles
for each row execute function public.guard_profile_public_id();

revoke all on function public.guard_profile_public_id() from public, anon, authenticated;

comment on column public.profiles.public_id is
  'Permanent random DOMINUS identifier, independent of the auth UUID. Share only with people the user wants to be discoverable by.';
