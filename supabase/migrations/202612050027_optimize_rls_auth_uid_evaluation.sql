-- Avoid per-row evaluation of auth.uid() in RLS policies.
-- Supabase/Postgres can evaluate the scalar subquery once per statement.
-- Policy semantics, roles, commands, and predicates are preserved.
do $$
declare
  policy_record record;
  roles_sql text;
  using_sql text;
  check_sql text;
  create_sql text;
begin
  for policy_record in
    select schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
    from pg_policies
    where schemaname = 'public'
      and (
        coalesce(qual, '') ~* 'auth[.]uid[[:space:]]*[(][[:space:]]*[)]'
        or coalesce(with_check, '') ~* 'auth[.]uid[[:space:]]*[(][[:space:]]*[)]'
      )
  loop
    select string_agg(quote_ident(role_name), ', ' order by role_name)
      into roles_sql
    from unnest(policy_record.roles) as role_name;

    using_sql := case
      when policy_record.qual is null then ''
      else ' using (' || regexp_replace(
        policy_record.qual,
        'auth[.]uid[[:space:]]*[(][[:space:]]*[)]',
        '(select auth.uid())',
        'gi'
      ) || ')'
    end;

    check_sql := case
      when policy_record.with_check is null then ''
      else ' with check (' || regexp_replace(
        policy_record.with_check,
        'auth[.]uid[[:space:]]*[(][[:space:]]*[)]',
        '(select auth.uid())',
        'gi'
      ) || ')'
    end;

    execute format(
      'drop policy %I on %I.%I',
      policy_record.policyname,
      policy_record.schemaname,
      policy_record.tablename
    );

    create_sql := format(
      'create policy %I on %I.%I as %s for %s to %s%s%s',
      policy_record.policyname,
      policy_record.schemaname,
      policy_record.tablename,
      lower(policy_record.permissive),
      policy_record.cmd,
      roles_sql,
      using_sql,
      check_sql
    );
    execute create_sql;
  end loop;
end
$$;
