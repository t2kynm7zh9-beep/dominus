begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(5);

select extensions.ok(
  exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='profiles'
      and policyname='users read own profile and eligible public profiles'
      and qual ~* '[(][[:space:]]*select[[:space:]]+auth[.]uid[[:space:]]*[(][[:space:]]*[)][[:space:]]+as[[:space:]]+uid'
  ),
  'profile visibility policy evaluates auth.uid through a scalar subquery'
);

select extensions.ok(
  exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='blocks'
      and policyname='users read their own blocks'
      and qual ~* '[(][[:space:]]*select[[:space:]]+auth[.]uid[[:space:]]*[(][[:space:]]*[)][[:space:]]+as[[:space:]]+uid'
  ),
  'block ownership policy evaluates auth.uid through a scalar subquery'
);

select extensions.ok(
  exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='relationships'
      and policyname='participants read their relationships'
      and qual ~* '[(][[:space:]]*select[[:space:]]+auth[.]uid[[:space:]]*[(][[:space:]]*[)][[:space:]]+as[[:space:]]+uid'
  ),
  'relationship participant policy evaluates auth.uid through a scalar subquery'
);

select extensions.ok(
  exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='reports'
      and policyname='reporters and moderators read reports'
      and qual ~* '[(][[:space:]]*select[[:space:]]+auth[.]uid[[:space:]]*[(][[:space:]]*[)][[:space:]]+as[[:space:]]+uid'
  ),
  'report visibility policy evaluates auth.uid through a scalar subquery'
);

select extensions.ok(
  not exists (
    select 1 from pg_policies
    where schemaname='public'
      and (
        coalesce(qual,'') ~* '(^|[^[:alnum:]_])auth[.]uid[[:space:]]*[(][[:space:]]*[)]'
        or coalesce(with_check,'') ~* '(^|[^[:alnum:]_])auth[.]uid[[:space:]]*[(][[:space:]]*[)]'
      )
      and coalesce(qual,'') !~* '[(][[:space:]]*select[[:space:]]+auth[.]uid[[:space:]]*[(][[:space:]]*[)][[:space:]]+as[[:space:]]+uid'
      and coalesce(with_check,'') !~* '[(][[:space:]]*select[[:space:]]+auth[.]uid[[:space:]]*[(][[:space:]]*[)][[:space:]]+as[[:space:]]+uid'
  ),
  'no public RLS policy contains an unwrapped auth.uid call'
);

select * from extensions.finish();
rollback;
