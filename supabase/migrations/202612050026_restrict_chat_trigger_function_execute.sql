-- Chat trigger functions are internal implementation details. PostgreSQL invokes
-- them through their triggers; browser roles must not call them through RPC.
revoke all on function public.guard_chat_conversation_state() from public, anon, authenticated;
revoke all on function public.guard_chat_message_insert() from public, anon, authenticated;
