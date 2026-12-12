-- Preserve the established task authorization error message for fixed-role
-- mismatches while retaining equal Ubestemt task permissions.
do $migration$
declare
  definition text;
  old_message text := 'Tasks require a Dominant-to-Sub/Slave pairing or a mutually undecided relationship';
  new_message text := 'Only the relationship Dominant can assign a task to its Sub or Slave';
begin
  definition := pg_get_functiondef('public.guard_relationship_task_state()'::regprocedure);
  if position(old_message in definition) = 0 then
    if position(new_message in definition) > 0 then return; end if;
    raise exception 'Expected task authorization error text was not found; refusing partial migration';
  end if;
  execute replace(definition,old_message,new_message);
end;
$migration$;
