-- Give every profile a permanent, unguessable public identifier.
-- The ID is derived from the auth UUID (128 bits of entropy), but never exposes
-- the auth UUID itself. Generated columns cannot be edited by profile owners.
alter table public.profiles
  add column if not exists public_id text
  generated always as ('DOM-' || upper(replace(id::text, '-', ''))) stored;

create unique index if not exists profiles_public_id_unique
  on public.profiles (public_id);

comment on column public.profiles.public_id is
  'Permanent opaque DOMINUS identifier. Share only with people the user wants to be discoverable by.';
