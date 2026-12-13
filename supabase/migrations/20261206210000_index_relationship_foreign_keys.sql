-- Cover the FK access patterns used by moderation, chat, rules and roulette.
create index if not exists blocks_blocked_id_idx on public.blocks(blocked_id);
create index if not exists chat_messages_sender_id_idx on public.chat_messages(sender_id);
create index if not exists relationship_ruleset_requests_requested_by_idx on public.relationship_ruleset_requests(requested_by);
create index if not exists relationship_ruleset_requests_requested_from_idx on public.relationship_ruleset_requests(requested_from);
create index if not exists relationship_rulesets_assigned_to_idx on public.relationship_rulesets(assigned_to);
create index if not exists relationship_rulesets_created_by_idx on public.relationship_rulesets(created_by);
create index if not exists relationship_tasks_created_by_idx on public.relationship_tasks(created_by);
create index if not exists report_moderation_events_moderator_id_idx on public.report_moderation_events(moderator_id);
create index if not exists reports_reported_user_id_idx on public.reports(reported_user_id);
create index if not exists reports_reporter_id_idx on public.reports(reporter_id);
create index if not exists reports_reviewed_by_idx on public.reports(reviewed_by);
create index if not exists roulette_ready_user_id_idx on public.roulette_ready(user_id);
create index if not exists roulette_responses_user_id_idx on public.roulette_responses(user_id);
create index if not exists roulette_sessions_activity_id_idx on public.roulette_sessions(activity_id);
create index if not exists roulette_sessions_created_by_idx on public.roulette_sessions(created_by);
create index if not exists roulette_sessions_top_only_confirmed_by_idx on public.roulette_sessions(top_only_confirmed_by);
