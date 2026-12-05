-- DOMINUS CONNECT chat: mutual-match invitation, explicit acceptance and private messaging.
-- A mutual like alone does not open a conversation.

create or replace function public.can_chat_with(target_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    auth.uid() is not null
    and target_user_id is not null
    and target_user_id <> auth.uid()
    and public.is_age_verified(auth.uid())
    and public.is_age_verified(target_user_id)
    and public.has_active_profile_consent(auth.uid())
    and public.has_active_profile_consent(target_user_id)
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.is_visible = true
    )
    and exists (
      select 1 from public.profiles p
      where p.id = target_user_id and p.is_visible = true
    )
    and exists (
      select 1 from public.likes a
      join public.likes b
        on b.sender_id = a.recipient_id
       and b.recipient_id = a.sender_id
      where a.sender_id = auth.uid()
        and a.recipient_id = target_user_id
    )
    and not exists (
      select 1 from public.blocks bl
      where (bl.blocker_id = auth.uid() and bl.blocked_id = target_user_id)
         or (bl.blocker_id = target_user_id and bl.blocked_id = auth.uid())
    );
$$;

revoke all on function public.can_chat_with(uuid) from public, anon;
grant execute on function public.can_chat_with(uuid) to authenticated;

create table public.chat_conversations (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending','active','declined','closed')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  closed_at timestamptz,
  constraint chat_conversations_no_self check (requester_id <> recipient_id),
  constraint chat_conversations_response_time check (
    (status = 'pending' and responded_at is null)
    or (status in ('active','declined') and responded_at is not null)
    or status = 'closed'
  ),
  constraint chat_conversations_closed_time check (
    (status in ('closed','declined') and closed_at is not null)
    or (status in ('pending','active') and closed_at is null)
  )
);

create unique index chat_one_open_conversation_per_pair
  on public.chat_conversations (
    least(requester_id, recipient_id),
    greatest(requester_id, recipient_id)
  )
  where status in ('pending','active');

create index chat_conversations_requester_idx
  on public.chat_conversations (requester_id, created_at desc);
create index chat_conversations_recipient_idx
  on public.chat_conversations (recipient_id, created_at desc);

create or replace function public.guard_chat_conversation_state()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- Trusted SECURITY DEFINER cleanup triggers may close chats after an eligibility
  -- change. Ordinary clients cannot impersonate the postgres execution role.
  if tg_op = 'UPDATE' and new.status = 'closed' and current_user = 'postgres' then
    new.closed_at := coalesce(new.closed_at, now());
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.requester_id <> auth.uid()
       or new.status <> 'pending'
       or new.responded_at is not null
       or new.closed_at is not null
       or not public.can_chat_with(new.recipient_id) then
      raise exception 'A chat invitation requires a mutual match and eligible adults';
    end if;
    return new;
  end if;

  if new.id <> old.id
     or new.requester_id <> old.requester_id
     or new.recipient_id <> old.recipient_id
     or new.created_at <> old.created_at then
    raise exception 'Conversation identity is immutable';
  end if;

  if new.status = old.status then
    if new.responded_at is distinct from old.responded_at
       or new.closed_at is distinct from old.closed_at then
      raise exception 'Conversation timestamps are system-managed';
    end if;
    return new;
  end if;

  if old.status = 'pending' and new.status in ('active','declined') then
    if auth.uid() <> old.recipient_id then
      raise exception 'Only the recipient can accept or decline a chat invitation';
    end if;
    if not public.can_chat_with(old.requester_id) then
      raise exception 'Chat eligibility has changed';
    end if;
    new.responded_at := now();
    if new.status = 'declined' then new.closed_at := now(); end if;
  elsif old.status = 'pending' and new.status = 'closed' then
    if auth.uid() <> old.requester_id then
      raise exception 'Only the requester can withdraw a pending invitation';
    end if;
    new.closed_at := now();
  elsif old.status = 'active' and new.status = 'closed' then
    if auth.uid() not in (old.requester_id, old.recipient_id) then
      raise exception 'Only a conversation participant can close the chat';
    end if;
    new.closed_at := now();
  else
    raise exception 'Invalid chat conversation state transition';
  end if;
  return new;
end;
$$;

create trigger chat_conversations_guard_state
before insert or update on public.chat_conversations
for each row execute function public.guard_chat_conversation_state();

create or replace function public.close_chats_for_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_user_id uuid;
begin
  if tg_table_name = 'blocks' then
    target_user_id := new.blocker_id;
  elsif tg_table_name = 'profile_consents' then
    target_user_id := new.user_id;
  elsif tg_table_name = 'age_assurance' then
    target_user_id := new.user_id;
  elsif tg_table_name = 'likes' then
    target_user_id := old.sender_id;
  elsif tg_table_name = 'profiles' then
    target_user_id := new.id;
  end if;

  if target_user_id is not null then
    update public.chat_conversations c
       set status = 'closed', closed_at = now()
     where c.status in ('pending','active')
       and (c.requester_id = target_user_id or c.recipient_id = target_user_id)
       and (
         not public.is_age_verified(c.requester_id)
         or not public.is_age_verified(c.recipient_id)
         or not public.has_active_profile_consent(c.requester_id)
         or not public.has_active_profile_consent(c.recipient_id)
         or not exists (select 1 from public.profiles p where p.id = c.requester_id and p.is_visible = true)
         or not exists (select 1 from public.profiles p where p.id = c.recipient_id and p.is_visible = true)
         or not exists (
           select 1 from public.likes a
           join public.likes b on b.sender_id = a.recipient_id and b.recipient_id = a.sender_id
           where a.sender_id = c.requester_id and a.recipient_id = c.recipient_id
         )
         or exists (
           select 1 from public.blocks b
           where (b.blocker_id = c.requester_id and b.blocked_id = c.recipient_id)
              or (b.blocker_id = c.recipient_id and b.blocked_id = c.requester_id)
         )
       );
  end if;
  return new;
end;
$$;

revoke all on function public.close_chats_for_user() from public, anon, authenticated;

create trigger close_chats_after_block
after insert on public.blocks
for each row execute function public.close_chats_for_user();

create trigger close_chats_after_consent_withdrawal
after update of withdrawn_at on public.profile_consents
for each row
when (old.withdrawn_at is null and new.withdrawn_at is not null)
execute function public.close_chats_for_user();

create trigger close_chats_after_age_assurance_change
after update of status, expires_at on public.age_assurance
for each row
execute function public.close_chats_for_user();

create trigger close_chats_after_unlike
after delete on public.likes
for each row execute function public.close_chats_for_user();

create trigger close_chats_after_profile_hidden
after update of is_visible on public.profiles
for each row
when (old.is_visible is distinct from new.is_visible)
execute function public.close_chats_for_user();

create trigger close_chats_after_unlike
  after delete on public.likes
  for each row execute function public.close_chats_for_user();

create trigger close_chats_after_profile_hidden
  after update of is_visible on public.profiles
  for each row
  when (old.is_visible is distinct from new.is_visible)
  execute function public.close_chats_for_user();

create table public.chat_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.chat_conversations(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null,
  created_at timestamptz not null default now(),
  constraint chat_messages_body_length check (char_length(btrim(body)) between 1 and 3000)
);

create index chat_messages_conversation_idx
  on public.chat_messages (conversation_id, created_at desc);

create or replace function public.guard_chat_message_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  other_user_id uuid;
begin
  if new.sender_id <> auth.uid() then
    raise exception 'Messages must be sent by the authenticated participant';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.id = new.conversation_id
  for update;

  if not found or conversation_row.status <> 'active'
     or auth.uid() not in (conversation_row.requester_id, conversation_row.recipient_id) then
    raise exception 'An active chat conversation is required';
  end if;

  other_user_id := case
    when auth.uid() = conversation_row.requester_id then conversation_row.recipient_id
    else conversation_row.requester_id
  end;

  if not public.can_chat_with(other_user_id) then
    raise exception 'Chat is unavailable because eligibility or consent changed';
  end if;

  new.created_at := now();
  return new;
end;
$$;

create trigger chat_messages_guard_insert
before insert on public.chat_messages
for each row execute function public.guard_chat_message_insert();

alter table public.chat_conversations enable row level security;
alter table public.chat_messages enable row level security;

create policy "participants read their chat conversations"
on public.chat_conversations for select to authenticated
using (requester_id = auth.uid() or recipient_id = auth.uid());

create policy "matched adults may request a chat"
on public.chat_conversations for insert to authenticated
with check (
  requester_id = auth.uid()
  and status = 'pending'
  and public.can_chat_with(recipient_id)
);

create policy "participants may respond to or close a chat"
on public.chat_conversations for update to authenticated
using (requester_id = auth.uid() or recipient_id = auth.uid())
with check (requester_id = auth.uid() or recipient_id = auth.uid());

create policy "participants read active chat messages"
on public.chat_messages for select to authenticated
using (
  exists (
    select 1 from public.chat_conversations c
    where c.id = conversation_id
      and c.status = 'active'
      and (c.requester_id = auth.uid() or c.recipient_id = auth.uid())
      and public.can_chat_with(case when c.requester_id = auth.uid() then c.recipient_id else c.requester_id end)
  )
);

create policy "participants send messages in active chats"
on public.chat_messages for insert to authenticated
with check (
  sender_id = auth.uid()
  and exists (
    select 1 from public.chat_conversations c
    where c.id = conversation_id
      and c.status = 'active'
      and (c.requester_id = auth.uid() or c.recipient_id = auth.uid())
      and public.can_chat_with(case when c.requester_id = auth.uid() then c.recipient_id else c.requester_id end)
  )
);

create policy "senders may delete their own chat messages"
on public.chat_messages for delete to authenticated
using (sender_id = auth.uid());

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'chat_conversations'
  ) then
    alter publication supabase_realtime add table public.chat_conversations;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'chat_messages'
  ) then
    alter publication supabase_realtime add table public.chat_messages;
  end if;
end;
$$;

revoke all on public.chat_conversations, public.chat_messages from public, anon;
grant select, insert, update on public.chat_conversations to authenticated;
grant select, insert, delete on public.chat_messages to authenticated;

comment on table public.chat_conversations is
  'Private chat invitation and acceptance. A mutual like is not sufficient to open messaging.';
comment on table public.chat_messages is
  'Text-only private chat messages. Attachments, media, read receipts and moderation retention are not part of this initial implementation.';
