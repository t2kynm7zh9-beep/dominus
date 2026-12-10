-- Relationship task changes are visible only to participants through the
-- existing RLS SELECT policy. Add the table to Postgres Changes publication.
do $migration$
begin
  if not exists (
    select 1
    from pg_publication_tables
    where pubname='supabase_realtime'
      and schemaname='public'
      and tablename='relationship_tasks'
  ) then
    alter publication supabase_realtime add table public.relationship_tasks;
  end if;
end;
$migration$;
