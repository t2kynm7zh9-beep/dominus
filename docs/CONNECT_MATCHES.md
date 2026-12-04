# CONNECT match contract

Migration `202612040009_connect_matches_view.sql` adds a read-only `public.matches` view derived from reciprocal likes.

## Contract
- A match exists only when A liked B and B liked A.
- The current authenticated user sees only their own matches.
- The view returns the other user's public profile fields and the match timestamp.
- The view uses PostgreSQL `security_invoker = true`, so underlying table grants and row-level security apply as the requesting user.
- `can_view_profile` still enforces current age assurance, active profile consent, visibility and mutual block exclusion.
- The client receives SELECT only; it cannot insert, update or delete matches.
- A match is not consent to chat, share private information or perform an activity.

## Not included
No chat, media, private preference fields, exact location, presence, or activity-consent records are added. Those need separate authorization, moderation, retention and deletion design.

The pgTAP checks in `connect_matches_test.sql` validate the view's existence, invoker-security setting and grants. They do not replace two-user behavioral tests with actual authenticated sessions.
