-- Remove the standalone chat help notification shortcut.
-- The product intentionally has no in-chat safety bypass during an agreed silence.
-- Participants retain independent relationship exit, blocking, reporting and consent withdrawal.
drop function if exists public.request_chat_help(uuid);
