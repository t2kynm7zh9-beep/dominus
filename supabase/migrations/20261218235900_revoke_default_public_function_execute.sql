-- PostgreSQL grants EXECUTE on new functions to PUBLIC by default.
-- Remove that default for functions created by the postgres migration role.
-- Existing functions keep their explicit grants; this only protects future functions.
alter default privileges for role postgres
revoke execute on functions from public;
