-- DOMINUS: replace third-party age verification gate with an 18+ self-declaration.
-- The user supplies date of birth and explicitly confirms adulthood. This is
-- self-declaration, not identity verification; date of birth remains private.

alter table public.age_assurance
  add column if not exists date_of_birth date;

create or replace function public.record_self_declared_age(
  target_user_id uuid,
  birth_date date
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  existing_provider text;
  existing_birth_date date;
begin
  if target_user_id is null or birth_date is null then
    raise exception 'Date of birth is required';
  end if;
  if birth_date > current_date - interval '18 years' then
    raise exception 'You must be at least 18 years old';
  end if;
  if birth_date > current_date then
    raise exception 'Date of birth cannot be in the future';
  end if;

  select aa.provider, aa.date_of_birth
    into existing_provider, existing_birth_date
  from public.age_assurance aa
  where aa.user_id = target_user_id
  for update;

  if found then
    if existing_provider <> 'self_declaration' then
      return public.is_age_verified(target_user_id);
    end if;
    if existing_birth_date is not null and existing_birth_date <> birth_date then
      raise exception 'Date of birth is already recorded; contact support to correct it';
    end if;

    update public.age_assurance
       set date_of_birth = birth_date,
           status = 'verified',
           verified_at = coalesce(verified_at, now()),
           expires_at = null
     where user_id = target_user_id;
  else
    insert into public.age_assurance(user_id, provider, status, verified_at, expires_at, date_of_birth)
    values (target_user_id, 'self_declaration', 'verified', now(), null, birth_date);
  end if;

  return true;
end;
$$;

revoke all on function public.record_self_declared_age(uuid,date) from public, anon, authenticated;

create or replace function public.declare_adult(p_date_of_birth date)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  return public.record_self_declared_age(auth.uid(), p_date_of_birth);
end;
$$;

revoke all on function public.declare_adult(date) from public, anon;
grant execute on function public.declare_adult(date) to authenticated;

create or replace function public.handle_new_user_age_declaration()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  birth_date date;
begin
  if coalesce(new.raw_user_meta_data ->> 'age_declaration', 'false') <> 'true' then
    return new;
  end if;

  begin
    birth_date := (new.raw_user_meta_data ->> 'date_of_birth')::date;
    perform public.record_self_declared_age(new.id, birth_date);
  exception when others then
    -- Do not abort account creation because of invalid or absent age metadata.
    -- The user can complete the declaration after signing in.
    null;
  end;
  return new;
end;
$$;

revoke all on function public.handle_new_user_age_declaration() from public, anon, authenticated;

drop trigger if exists on_auth_user_created_age_declaration on auth.users;
create trigger on_auth_user_created_age_declaration
  after insert on auth.users
  for each row execute function public.handle_new_user_age_declaration();

comment on column public.age_assurance.date_of_birth is
  'Private date of birth used only to evaluate the user''s 18+ self-declaration; never expose through profile or discovery APIs.';
