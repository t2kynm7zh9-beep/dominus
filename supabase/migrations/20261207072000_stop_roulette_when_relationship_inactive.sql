-- Close active Roulette sessions when a relationship is paused or ended.
-- Waiting/revealed rounds are cancelled; mutually accepted activities are stopped.
create or replace function public.stop_roulette_when_relationship_inactive()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.status in ('paused', 'ended') and old.status is distinct from new.status then
    update public.roulette_sessions
       set status = case when status = 'accepted' then 'stopped' else 'cancelled' end,
           resolved_at = coalesce(resolved_at, now())
     where relationship_id = new.id
       and status in ('waiting', 'revealed', 'accepted');
  end if;
  return new;
end;
$function$;

revoke all on function public.stop_roulette_when_relationship_inactive() from public, anon, authenticated;

drop trigger if exists relationships_stop_roulette_on_inactive on public.relationships;
create trigger relationships_stop_roulette_on_inactive
after update of status on public.relationships
for each row execute function public.stop_roulette_when_relationship_inactive();
