-- Preserve message history only for relationships paused or permanently ended.
-- A manually closed chat or a chat closed for a safety/eligibility event is not
-- made readable again just because its parent relationship still exists.

drop policy if exists "participants read active chat messages" on public.chat_messages;
create policy "participants read active chat messages"
on public.chat_messages for select to authenticated
using (
  exists (
    select 1
    from public.chat_conversations c
    join public.relationships r on r.id = c.relationship_id
    where c.id = conversation_id
      and (
        (c.status = 'active' and r.status in ('active','paused'))
        or (c.status = 'closed' and r.status = 'ended')
      )
      and ((c.requester_id = (select auth.uid())) or (c.recipient_id = (select auth.uid())))
      and public.can_chat_with(
        case when c.requester_id = (select auth.uid()) then c.recipient_id else c.requester_id end
      )
  )
);

drop policy if exists "participants send messages in active chats" on public.chat_messages;
create policy "participants send messages in active chats"
on public.chat_messages for insert to authenticated
with check (
  sender_id = (select auth.uid())
  and exists (
    select 1
    from public.chat_conversations c
    join public.relationships r on r.id = c.relationship_id
    where c.id = conversation_id
      and c.status = 'active'
      and r.status = 'active'
      and ((c.requester_id = (select auth.uid())) or (c.recipient_id = (select auth.uid())))
      and public.can_chat_with(
        case when c.requester_id = (select auth.uid()) then c.recipient_id else c.requester_id end
      )
  )
);
