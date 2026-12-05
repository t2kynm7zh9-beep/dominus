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


-- Serialize attempt creation per account so parallel requests cannot bypass
-- the three-starts-per-minute limit. Only the server service role may call it.
create or replace function public.create_age_assurance_attempt(
  p_user_id uuid,
  p_state_hash text,
  p_expires_at timestamptz
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  recent_attempts integer;
begin
  if p_user_id is null
     or p_state_hash is null
     or p_expires_at is null
     or p_state_hash !~ '^[0-9a-f]{64}$'
     or p_expires_at <= now()
     or p_expires_at > now() + interval '16 minutes' then
    return false;
  end if;

  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text, 0));

  delete from public.age_assurance_attempts
   where expires_at <= now();

  select count(*) into recent_attempts
    from public.age_assurance_attempts
   where user_id = p_user_id
     and created_at >= now() - interval '1 minute';

  if recent_attempts >= 3 then
    return false;
  end if;

  insert into public.age_assurance_attempts(user_id, state_hash, expires_at)
  values (p_user_id, p_state_hash, p_expires_at);

  return true;
end;
$function$;

revoke all on function public.create_age_assurance_attempt(uuid, text, timestamptz) from public, anon, authenticated;
grant execute on function public.create_age_assurance_attempt(uuid, text, timestamptz) to service_role;
