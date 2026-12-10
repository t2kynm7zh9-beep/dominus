-- Publish relationship state changes so both participants' DYNAMIC views
-- can refresh role assignments, pause/resume state and relationship status.
do $$
begin
  if exists (select 1 from pg_publication where pubname='supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname='supabase_realtime'
         and schemaname='public'
         and tablename='relationships'
     ) then
    execute 'alter publication supabase_realtime add table public.relationships';
  end if;
end;
$$;
