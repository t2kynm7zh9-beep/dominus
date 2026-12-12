-- DOMINUS only uses an explicit 18+ self-declaration in this release.
-- Prevent legacy browser RPCs from collecting or recording a date of birth.
revoke all on function public.declare_adult(date) from public, anon, authenticated;
revoke all on function public.record_self_declared_age(uuid, date) from public, anon, authenticated;

comment on function public.declare_adult(date) is
  'Legacy date-of-birth RPC retained for compatibility but unavailable to browser roles; use declare_adult() for the 18+ self-declaration.';
