-- Age assurance must be recorded only through the authenticated,
-- explicit 18+ declaration flow. Never trust user-editable signup metadata.

-- The active UI uses an explicit checkbox declaration without collecting
-- date of birth. Keep this RPC self-scoped to auth.uid(); it is not identity
-- verification and cannot be invoked for another account.
create or replace function public.declare_adult()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  existing_provider text;
  existing_status text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select aa.provider, aa.status
    into existing_provider, existing_status
  from public.age_assurance aa
  where aa.user_id = auth.uid()
  for update;

  if found then
    if existing_status = 'verified' and existing_provider <> 'self_declaration' then
      return true;
    end if;
    update public.age_assurance
       set provider = 'self_declaration',
           status = 'verified',
           verified_at = coalesce(verified_at, now()),
           expires_at = null,
           date_of_birth = null
     where user_id = auth.uid();
  else
    insert into public.age_assurance(user_id, provider, status, verified_at, expires_at, date_of_birth)
    values (auth.uid(), 'self_declaration', 'verified', now(), null, null);
  end if;

  return true;
end;
$$;

revoke all on function public.declare_adult() from public, anon;
grant execute on function public.declare_adult() to authenticated;

drop trigger if exists on_auth_user_created_age_declaration on auth.users;
drop function if exists public.handle_new_user_age_declaration();

comment on function public.declare_adult() is
  'Records the signed-in user''s explicit 18+ self-declaration. Signup metadata is never trusted.';
