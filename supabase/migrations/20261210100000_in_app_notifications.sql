-- In-app notifications are metadata only. Sensitive payloads (especially local
-- Roulette rounds) never enter this table.
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid not null references auth.users(id) on delete cascade,
  actor_id uuid references auth.users(id) on delete set null,
  relationship_id uuid references public.relationships(id) on delete cascade,
  conversation_id uuid references public.chat_conversations(id) on delete cascade,
  event_type text not null check (event_type in (
    'connect_interest','connect_request','connect_counterproposal','connect_response',
    'role_change','role_change_response','ruleset_request','ruleset_request_response','ruleset_proposal','ruleset_change_request','ruleset_response','roulette_task','roulette_task_response','safety_signal'
  )),
  title text not null check (length(title) between 1 and 100),
  body text not null check (length(body) between 1 and 240),
  target_tab text not null check (target_tab in ('connect','dynamic')),
  source_table text,
  source_id uuid,
  event_key text not null unique,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  constraint notifications_not_self check (actor_id is null or actor_id<>recipient_id)
);

create index if not exists notifications_recipient_unread_created_idx
  on public.notifications(recipient_id,created_at desc)
  where read_at is null;
create index if not exists notifications_recipient_created_idx
  on public.notifications(recipient_id,created_at desc);

alter table public.notifications enable row level security;
drop policy if exists notifications_read_own on public.notifications;
create policy notifications_read_own on public.notifications
  for select to authenticated
  using (recipient_id=(select auth.uid()));
drop policy if exists notifications_update_own_read_state on public.notifications;
create policy notifications_update_own_read_state on public.notifications
  for update to authenticated
  using (recipient_id=(select auth.uid()))
  with check (recipient_id=(select auth.uid()));

revoke all on public.notifications from public,anon,authenticated;
grant select on public.notifications to authenticated;
grant update (read_at) on public.notifications to authenticated;

create or replace function public.guard_notification_read_state()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op='DELETE' then
    raise exception 'Notifications cannot be deleted by clients';
  end if;
  if tg_op='UPDATE' then
    if old.recipient_id is distinct from auth.uid()
       or new.id is distinct from old.id
       or new.recipient_id is distinct from old.recipient_id
       or new.actor_id is distinct from old.actor_id
       or new.relationship_id is distinct from old.relationship_id
       or new.conversation_id is distinct from old.conversation_id
       or new.event_type is distinct from old.event_type
       or new.title is distinct from old.title
       or new.body is distinct from old.body
       or new.target_tab is distinct from old.target_tab
       or new.source_table is distinct from old.source_table
       or new.source_id is distinct from old.source_id
       or new.event_key is distinct from old.event_key
       or new.created_at is distinct from old.created_at then
      raise exception 'Only the recipient may update their notification read state';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists notifications_read_state_guard on public.notifications;
create trigger notifications_read_state_guard
before update or delete on public.notifications
for each row execute function public.guard_notification_read_state();
revoke all on function public.guard_notification_read_state() from public,anon,authenticated;

create or replace function public.enqueue_notification(
  target_recipient_id uuid,
  target_actor_id uuid,
  target_relationship_id uuid,
  target_conversation_id uuid,
  target_event_type text,
  target_title text,
  target_body text,
  target_tab text,
  target_source_table text,
  target_source_id uuid,
  target_event_key text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if target_recipient_id is null or target_recipient_id=target_actor_id
     or target_event_type not in (
       'connect_interest','connect_request','connect_counterproposal','connect_response',
       'role_change','role_change_response','ruleset_request','ruleset_request_response','ruleset_proposal','ruleset_change_request','ruleset_response','roulette_task','roulette_task_response','safety_signal'
     )
     or target_tab not in ('connect','dynamic')
     or target_event_key is null then
    return;
  end if;
  insert into public.notifications(
    recipient_id,actor_id,relationship_id,conversation_id,event_type,
    title,body,target_tab,source_table,source_id,event_key
  ) values (
    target_recipient_id,target_actor_id,target_relationship_id,target_conversation_id,
    target_event_type,target_title,target_body,target_tab,target_source_table,
    target_source_id,target_event_key
  ) on conflict(event_key) do nothing;
end;
$$;
revoke all on function public.enqueue_notification(uuid,uuid,uuid,uuid,text,text,text,text,text,uuid,text)
  from public,anon,authenticated;

-- A new incoming interest is an invitation to review the Connect profile,
-- not consent to a relationship or chat.
create or replace function public.notify_connect_interest()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.enqueue_notification(
    new.recipient_id,new.sender_id,null,null,'connect_interest',
    'Ny Connect-interesse',
    'En person har vist interesse. Åbn Connect for at se dine muligheder.',
    'connect','likes',null,
    'connect-interest:'||new.sender_id::text||':'||new.recipient_id::text
  );
  return new;
end;
$$;
drop trigger if exists notify_connect_interest on public.likes;
create trigger notify_connect_interest after insert on public.likes
for each row execute function public.notify_connect_interest();
revoke all on function public.notify_connect_interest() from public,anon,authenticated;

-- Relationship invitations and counterproposals are separate actionable events.
create or replace function public.notify_relationship_action()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  recipient uuid;
  actor uuid;
  event_key_value text;
begin
  if tg_op='INSERT' and new.status='pending' then
    perform public.enqueue_notification(
      new.invitee_id,new.initiator_id,new.id,null,'connect_request',
      'Ny Connect-anmodning',
      'Du har modtaget en relationsanmodning. Gennemgå den under Dynamic.',
      'dynamic','relationships',new.id,'connect-request:'||new.id::text
    );
  elsif tg_op='UPDATE' and old.status is distinct from new.status then
    if new.status='counter_proposed' then
      perform public.enqueue_notification(
        new.initiator_id,new.invitee_id,new.id,null,'connect_counterproposal',
        'Nyt rolleforslag',
        'Den anden part har foreslået en anden rollefordeling. Din godkendelse er nødvendig.',
        'dynamic','relationships',new.id,'connect-counterproposal:'||new.id::text
      );
    elsif new.status in ('active','declined')
       and old.status in ('pending','counter_proposed') then
      if old.status='pending' then
        recipient:=new.initiator_id;
        actor:=new.invitee_id;
      else
        recipient:=case when auth.uid()=new.initiator_id then new.invitee_id else new.initiator_id end;
        actor:=auth.uid();
      end if;
      event_key_value:='connect-response:'||new.id::text||':'||new.status;
      perform public.enqueue_notification(
        recipient,actor,new.id,null,'connect_response',
        case when new.status='active' then 'Connect-anmodning accepteret' else 'Connect-anmodning afslået' end,
        case when new.status='active'
          then 'Din relationsanmodning er accepteret. Åbn Dynamic for at se relationen.'
          else 'Din relationsanmodning er afslået. Du behøver ikke foretage dig mere.' end,
        'dynamic','relationships',new.id,event_key_value
      );
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.notify_relationship_action() from public,anon,authenticated;
drop trigger if exists notify_relationship_action on public.relationships;
create trigger notify_relationship_action
after insert or update of status on public.relationships
for each row execute function public.notify_relationship_action();


create or replace function public.notify_role_change_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  recipient uuid;
begin
  if tg_op='INSERT' and new.status='pending' then
    select case when new.requested_by=r.initiator_id then r.invitee_id else r.initiator_id end
      into recipient
    from public.relationships r where r.id=new.relationship_id;
    perform public.enqueue_notification(
      recipient,new.requested_by,new.relationship_id,null,'role_change',
      'Rolleforslag afventer dig',
      'Den anden part foreslår en ny rollefordeling. Intet ændres, før du godkender.',
      'dynamic','relationship_role_change_requests',new.id,'role-change:'||new.id::text
    );
  elsif tg_op='UPDATE' and old.status='pending' and new.status in ('approved','declined') then
    perform public.enqueue_notification(
      new.requested_by,new.responded_by,new.relationship_id,null,'role_change_response',
      case when new.status='approved' then 'Rolleforslaget er godkendt' else 'Rolleforslaget er afslået' end,
      case when new.status='approved'
        then 'Den anden part har godkendt den nye rollefordeling.'
        else 'Den anden part har afslået rolleforslaget. Den nuværende rollefordeling er uændret.' end,
      'dynamic','relationship_role_change_requests',new.id,
      'role-change-response:'||new.id::text||':'||new.status
    );
  end if;
  return new;
end;
$$;
drop trigger if exists notify_role_change_request on public.relationship_role_change_requests;
create trigger notify_role_change_request
after insert or update of status on public.relationship_role_change_requests
for each row execute function public.notify_role_change_request();
revoke all on function public.notify_role_change_request() from public,anon,authenticated;

create or replace function public.notify_ruleset_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op='INSERT' and new.status='pending' then
    perform public.enqueue_notification(
      new.requested_from,new.requested_by,new.relationship_id,null,'ruleset_request',
      'Regelsætanmodning',
      'Den anden part ønsker et regelsæt. Gennemgå anmodningen under Dynamic.',
      'dynamic','relationship_ruleset_requests',new.id,'ruleset-request:'||new.id::text
    );
  elsif tg_op='UPDATE' and old.status='pending' and new.status in ('accepted','declined') then
    perform public.enqueue_notification(
      new.requested_by,new.requested_from,new.relationship_id,null,'ruleset_request_response',
      case when new.status='accepted' then 'Regelsætanmodning accepteret' else 'Regelsætanmodning afslået' end,
      case when new.status='accepted'
        then 'Din anmodning er accepteret. I kan nu gennemgå et regelsæt under Dynamic.'
        else 'Din anmodning er afslået. Den nuværende aftale er uændret.' end,
      'dynamic','relationship_ruleset_requests',new.id,
      'ruleset-request-response:'||new.id::text||':'||new.status
    );
  end if;
  return new;
end;
$$;
drop trigger if exists notify_ruleset_request on public.relationship_ruleset_requests;
create trigger notify_ruleset_request
after insert or update of status on public.relationship_ruleset_requests
for each row execute function public.notify_ruleset_request();
revoke all on function public.notify_ruleset_request() from public,anon,authenticated;

create or replace function public.notify_ruleset_proposal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status='proposed' and (tg_op='INSERT' or old.status is distinct from 'proposed') then
    perform public.enqueue_notification(
      new.assigned_to,new.created_by,new.relationship_id,null,'ruleset_proposal',
      'Regelsæt kræver din opmærksomhed',
      'Den anden part har foreslået et regelsæt. Gennemgå det under Dynamic.',
      'dynamic','relationship_rulesets',new.id,
      'ruleset-proposal:'||new.id::text||':'||coalesce(new.proposed_at,new.updated_at,new.created_at)::text
    );
  elsif tg_op='UPDATE' and old.status='proposed' and new.status='changes_requested' then
    perform public.enqueue_notification(
      new.created_by,new.assigned_to,new.relationship_id,null,'ruleset_change_request',
      'Ændringer ønskes til regelsættet',
      'Modtageren ønsker ændringer, før regelsættet kan accepteres. Gennemgå det under Dynamic.',
      'dynamic','relationship_rulesets',new.id,
      'ruleset-changes:'||new.id::text||':'||coalesce(new.responded_at,new.updated_at)::text
    );
  elsif tg_op='UPDATE' and old.status='proposed' and new.status in ('accepted','declined') then
    perform public.enqueue_notification(
      new.created_by,new.assigned_to,new.relationship_id,null,'ruleset_response',
      case when new.status='accepted' then 'Regelsættet er accepteret' else 'Regelsættet er afslået' end,
      case when new.status='accepted'
        then 'Modtageren har accepteret regelsættet.'
        else 'Modtageren har afslået regelsættet. Tal sammen, hvis I ønsker at revidere det.' end,
      'dynamic','relationship_rulesets',new.id,
      'ruleset-response:'||new.id::text||':'||new.status
    );
  end if;
  return new;
end;
$$;
drop trigger if exists notify_ruleset_proposal_notification on public.relationship_rulesets;
create trigger notify_ruleset_proposal_notification
after insert or update of status on public.relationship_rulesets
for each row execute function public.notify_ruleset_proposal();
revoke all on function public.notify_ruleset_proposal() from public,anon,authenticated;

-- Only an explicitly delivered Roulette task has a chat message and therefore
-- produces a notification. Local/private rounds never touch this trigger.
create or replace function public.notify_roulette_task_delivery()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  task_message public.chat_messages%rowtype;
  conversation public.chat_conversations%rowtype;
  recipient uuid;
begin
  -- The send RPC inserts the message first, then flips delivery_mode and sets
  -- task_sent_at. Notify only after that explicit server-approved transition.
  if old.task_sent_at is not null or new.task_sent_at is null
     or new.delivery_mode<>'chat' then return new; end if;
  select * into task_message from public.chat_messages
    where roulette_session_id=new.id
    order by created_at desc limit 1;
  if not found or task_message.sender_id<>new.created_by then return new; end if;
  select * into conversation from public.chat_conversations
    where id=task_message.conversation_id
      and relationship_id=new.relationship_id
      and status='active';
  if not found or task_message.sender_id not in (conversation.requester_id,conversation.recipient_id) then return new; end if;
  recipient:=case when task_message.sender_id=conversation.requester_id
    then conversation.recipient_id else conversation.requester_id end;
  perform public.enqueue_notification(
    recipient,task_message.sender_id,conversation.relationship_id,conversation.id,
    'roulette_task','Ny Roulette-opgave',
    'Du har modtaget en Roulette-opgave. Gennemgå den i jeres chat; du kan acceptere eller afslå.',
    'connect','roulette_sessions',new.id,'roulette-task:'||new.id::text
  );
  return new;
end;
$$;
revoke all on function public.notify_roulette_task_delivery() from public,anon,authenticated;
drop trigger if exists notify_roulette_task_delivery on public.chat_messages;
drop trigger if exists notify_roulette_task_delivery on public.roulette_sessions;
create trigger notify_roulette_task_delivery
after update of task_sent_at on public.roulette_sessions
for each row execute function public.notify_roulette_task_delivery();


-- Realtime is used only for the recipient's own rows; RLS remains authoritative.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname='supabase_realtime' and schemaname='public' and tablename='notifications'
  ) then
    alter publication supabase_realtime add table public.notifications;
  end if;
end $$;

comment on table public.notifications is
  'Recipient-only in-app notification metadata. Never store private Roulette content or message bodies here.';


-- The assigned Top is notified when the recipient accepts or declines a task
-- that was explicitly delivered to chat. No local/private round is involved.
create or replace function public.notify_roulette_task_response()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  task_message public.chat_messages%rowtype;
begin
  if old.status is distinct from new.status
     and new.status in ('accepted','declined')
     and new.task_sent_at is not null then
    select * into task_message from public.chat_messages
      where roulette_session_id=new.id
      order by created_at desc limit 1;
    if found then
      perform public.enqueue_notification(
        new.created_by,
        case when task_message.sender_id=new.created_by then
          (select case when new.created_by=r.initiator_id then r.invitee_id else r.initiator_id end
           from public.relationships r where r.id=new.relationship_id)
        else task_message.sender_id end,
        new.relationship_id,task_message.conversation_id,
        'roulette_task_response','Svar på Roulette-opgave',
        case when new.status='accepted'
          then 'Modtageren har accepteret opgaven. Åbn jeres chat for at følge op.'
          else 'Modtageren har afslået opgaven. Respekter svaret, og tal sammen, hvis det er nødvendigt.' end,
        'connect','roulette_sessions',new.id,
        'roulette-task-response:'||new.id::text||':'||new.status
      );
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists notify_roulette_task_response on public.roulette_sessions;
create trigger notify_roulette_task_response
after update of status on public.roulette_sessions
for each row execute function public.notify_roulette_task_response();
revoke all on function public.notify_roulette_task_response() from public,anon,authenticated;
