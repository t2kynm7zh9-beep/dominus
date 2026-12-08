-- CONNECT role intent is separate from the user's general profile role.
alter table public.profiles
  add column if not exists connect_role_preference text not null default 'undetermined'
  check (connect_role_preference in ('dominant','slave','undetermined'));

comment on column public.profiles.connect_role_preference is
  'Preferred role when matching on CONNECT. A dominant preference is paired with slave preference and vice versa; undetermined users use unrestricted discovery.';
