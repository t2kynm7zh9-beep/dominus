-- Close an open pair chat when its DOMINUS relationship is permanently ended.
-- A later relationship between the same two members can then start a fresh chat.

create or replace function public.close_chat_when_relationship_ended()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status is distinct from 'ended' and new.status = 'ended' then
    update public.chat_conversations c
       set status = 'closed',
           closed_at = now()
     where c.status in ('pending','active')
       and (
         (c.requester_id = new.initiator_id and c.recipient_id = new.invitee_id)
         or
         (c.requester_id = new.invitee_id and c.recipient_id = new.initiator_id)
       );
  end if;
  return new;
end;
$$;

revoke all on function public.close_chat_when_relationship_ended() from public, anon, authenticated;

drop trigger if exists close_chat_after_relationship_ended on public.relationships;
create trigger close_chat_after_relationship_ended
after update of status on public.relationships
for each row
when (old.status is distinct from new.status and new.status = 'ended')
execute function public.close_chat_when_relationship_ended();

comment on function public.close_chat_when_relationship_ended() is
  'Closes pending or active pair chat when their DOMINUS relationship is permanently ended, allowing a later relationship to begin a fresh chat.';
