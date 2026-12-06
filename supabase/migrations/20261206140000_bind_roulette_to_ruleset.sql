-- Bind every Roulette round to the latest mutually accepted ruleset.
-- A Roulette spin is unavailable until both participants have accepted a concrete
-- ruleset for the same interaction context. Revalidate it at reveal time.

alter table public.roulette_sessions
  add column if not exists ruleset_id uuid
  references public.relationship_rulesets(id) on delete restrict;

create index if not exists roulette_sessions_ruleset_idx
  on public.roulette_sessions(ruleset_id)
  where ruleset_id is not null;

create or replace function public.bind_roulette_ruleset()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  selected_ruleset public.relationship_rulesets%rowtype;
begin
  if tg_op = 'INSERT' then
    if new.ruleset_id is null then
      select rs.* into selected_ruleset
      from public.relationship_rulesets rs
      where rs.relationship_id = new.relationship_id
        and rs.mode = new.interaction_mode
        and rs.status = 'accepted'
        and jsonb_typeof(rs.structured_rules) = 'array'
        and jsonb_array_length(rs.structured_rules) > 0
        and rs.version = (
          select max(latest.version)
          from public.relationship_rulesets latest
          where latest.relationship_id = rs.relationship_id
            and latest.mode = rs.mode
            and latest.status = 'accepted'
        )
      order by rs.version desc
      limit 1;
      if not found then
        raise exception 'An accepted concrete ruleset for this Roulette context is required';
      end if;
      new.ruleset_id := selected_ruleset.id;
    else
      select rs.* into selected_ruleset
      from public.relationship_rulesets rs
      where rs.id = new.ruleset_id
        and rs.relationship_id = new.relationship_id
        and rs.mode = new.interaction_mode
        and rs.status = 'accepted'
        and jsonb_typeof(rs.structured_rules) = 'array'
        and jsonb_array_length(rs.structured_rules) > 0
        and rs.version = (
          select max(latest.version)
          from public.relationship_rulesets latest
          where latest.relationship_id = rs.relationship_id
            and latest.mode = rs.mode
            and latest.status = 'accepted'
        );
      if not found then
        raise exception 'The selected ruleset must be the latest accepted concrete ruleset for this context';
      end if;
    end if;
    return new;
  end if;

  if new.ruleset_id is distinct from old.ruleset_id
     or new.relationship_id is distinct from old.relationship_id
     or new.interaction_mode is distinct from old.interaction_mode then
    raise exception 'A Roulette round cannot change its relationship, context or ruleset';
  end if;

  if new.status = 'revealed' and old.status = 'waiting' then
    perform 1
    from public.relationship_rulesets rs
    where rs.id = new.ruleset_id
      and rs.relationship_id = new.relationship_id
      and rs.mode = new.interaction_mode
      and rs.status = 'accepted'
      and jsonb_typeof(rs.structured_rules) = 'array'
      and jsonb_array_length(rs.structured_rules) > 0
      and rs.version = (
        select max(latest.version)
        from public.relationship_rulesets latest
        where latest.relationship_id = rs.relationship_id
          and latest.mode = rs.mode
            and latest.status = 'accepted'
      );
    if not found then
      raise exception 'The accepted ruleset changed; create a new Roulette round after both participants accept the current version';
    end if;
  end if;

  return new;
end;
$$;

create trigger roulette_sessions_ruleset_guard
before insert or update on public.roulette_sessions
for each row execute function public.bind_roulette_ruleset();

revoke execute on function public.bind_roulette_ruleset() from public, anon, authenticated;

comment on column public.roulette_sessions.ruleset_id is
  'The latest mutually accepted, context-matching DYNAMIC ruleset that governed this Roulette round. Immutable after creation.';
