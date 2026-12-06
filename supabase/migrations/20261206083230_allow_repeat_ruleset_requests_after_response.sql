drop index if exists public.relationship_ruleset_requests_one_open_per_mode;
create unique index relationship_ruleset_requests_one_pending_per_mode
on public.relationship_ruleset_requests(relationship_id, requested_by, requested_from, mode)
where status = 'pending';
