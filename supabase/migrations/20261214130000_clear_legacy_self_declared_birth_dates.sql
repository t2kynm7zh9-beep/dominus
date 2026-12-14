-- The checkbox-only 18+ declaration no longer needs a date of birth.
-- Scrub values collected by the earlier DOB-based self-declaration flow.
-- This is intentionally limited to self-declared records; provider-verified
-- records are not modified by this privacy cleanup.
update public.age_assurance
   set date_of_birth = null
 where provider = 'self_declaration'
   and date_of_birth is not null;
