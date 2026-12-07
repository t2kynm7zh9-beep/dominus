-- Age assurance must be recorded only through the authenticated,
-- explicit 18+ declaration flow. Never trust user-editable signup metadata.
drop trigger if exists on_auth_user_created_age_declaration on auth.users;
drop function if exists public.handle_new_user_age_declaration();

comment on function public.declare_adult() is
  'Records the signed-in user''s explicit 18+ self-declaration. Signup metadata is never trusted.';
