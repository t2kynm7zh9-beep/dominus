begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(25);

-- RLS must be enabled on every exposed application table.
select extensions.ok(
  (select rowsecurity from pg_tables where schemaname='public' and tablename='age_assurance'),
  'age_assurance has RLS enabled'
);
select extensions.ok(
  (select rowsecurity from pg_tables where schemaname='public' and tablename='profile_consents'),
  'profile_consents has RLS enabled'
);
select extensions.ok(
  (select rowsecurity from pg_tables where schemaname='public' and tablename='profiles'),
  'profiles has RLS enabled'
);
select extensions.ok(
  (select rowsecurity from pg_tables where schemaname='public' and tablename='blocks'),
  'blocks has RLS enabled'
);
select extensions.ok(
  (select rowsecurity from pg_tables where schemaname='public' and tablename='reports'),
  'reports has RLS enabled'
);
select extensions.ok(
  (select rowsecurity from pg_tables where schemaname='public' and tablename='likes'),
  'likes has RLS enabled'
);

-- Anonymous users must have no direct access to any application table.
select extensions.ok(not has_table_privilege('anon','public.profiles','select'), 'anon cannot read profiles');
select extensions.ok(not has_table_privilege('anon','public.likes','select'), 'anon cannot read likes');
select extensions.ok(not has_table_privilege('anon','public.reports','insert'), 'anon cannot submit reports');

-- The browser cannot inspect or forge age-assurance results.
select extensions.ok(not has_table_privilege('authenticated','public.age_assurance','select'), 'authenticated cannot read age assurance');
select extensions.ok(not has_table_privilege('authenticated','public.age_assurance','insert'), 'authenticated cannot insert age assurance');
select extensions.ok(not has_table_privilege('authenticated','public.age_assurance','update'), 'authenticated cannot update age assurance');

-- Profiles: read/create/update only; no hard-delete from the browser.
select extensions.ok(has_table_privilege('authenticated','public.profiles','select'), 'authenticated can read policy-filtered profiles');
select extensions.ok(has_table_privilege('authenticated','public.profiles','insert'), 'authenticated can attempt profile creation subject to RLS');
select extensions.ok(has_table_privilege('authenticated','public.profiles','update'), 'authenticated can attempt own profile updates subject to RLS');
select extensions.ok(not has_table_privilege('authenticated','public.profiles','delete'), 'authenticated cannot hard-delete profiles');

-- Likes and blocks: user-owned create/read/remove operations only.
select extensions.ok(has_table_privilege('authenticated','public.likes','select'), 'authenticated can read policy-filtered likes');
select extensions.ok(has_table_privilege('authenticated','public.likes','insert'), 'authenticated can attempt likes subject to RLS');
select extensions.ok(has_table_privilege('authenticated','public.likes','delete'), 'authenticated can remove own likes subject to RLS');
select extensions.ok(has_table_privilege('authenticated','public.blocks','delete'), 'authenticated can remove own blocks subject to RLS');

-- Reports are append-only for users; moderation status is not user-editable.
select extensions.ok(has_table_privilege('authenticated','public.reports','insert'), 'authenticated can submit reports subject to RLS');
select extensions.ok(not has_table_privilege('authenticated','public.reports','update'), 'authenticated cannot change report status');
select extensions.ok(not has_table_privilege('authenticated','public.reports','delete'), 'authenticated cannot delete reports');

-- Internal helper functions are not directly callable by browser users.
select extensions.ok(not has_function_privilege('authenticated','public.is_age_verified(uuid)','execute'), 'age verification helper is private');
select extensions.ok(not has_function_privilege('authenticated','public.has_active_profile_consent(uuid)','execute'), 'consent helper is private');

select * from extensions.finish();
rollback;
