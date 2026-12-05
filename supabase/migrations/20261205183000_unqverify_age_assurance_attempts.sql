-- Private one-time state for server-validated UNQVerify age callbacks.
create table public.age_assurance_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  state_hash text not null unique
    check (state_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  consumed_at timestamptz,
  constraint age_assurance_attempts_expiry_check check (expires_at > created_at)
);

create index age_assurance_attempts_user_created_idx
  on public.age_assurance_attempts (user_id, created_at desc);

alter table public.age_assurance_attempts enable row level security;
revoke all on table public.age_assurance_attempts from anon, authenticated;
grant all on table public.age_assurance_attempts to service_role;

comment on table public.age_assurance_attempts is
  'Server-only single-use callback state for UNQVerify. Stores only a SHA-256 state hash.';
