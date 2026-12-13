-- Use the product's inclusive role term in ruleset notices.
create or replace function public.notify_ruleset_proposal_in_chat()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  conversation_id uuid;
  mode_label text;
begin
  if new.status='proposed' and (tg_op='INSERT' or old.status is distinct from 'proposed') then
    select id into conversation_id
    from public.chat_conversations
    where relationship_id=new.relationship_id and status='active'
    order by created_at desc limit 1;

    if conversation_id is not null then
      mode_label:=case when new.mode='remote' then 'Remote' else 'fysisk' end;
      insert into public.chat_messages(conversation_id,sender_id,body)
      values(
        conversation_id,
        new.created_by,
        'Din Top har lavet et regelsæt, der kræver din opmærksomhed. Se mere under Regelsæt ('||mode_label||'). Du kan gennemgå og acceptere eller afslå forslaget.'
      );
    end if;
  end if;
  return new;
end;
$$;

revoke all on function public.notify_ruleset_proposal_in_chat() from public,anon,authenticated;

comment on function public.notify_ruleset_proposal_in_chat() is
  'Notifies the ruleset recipient in their relationship chat when a new ruleset proposal is submitted.';
