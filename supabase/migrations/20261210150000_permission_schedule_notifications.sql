-- Notify the other participant about permission and schedule workflow events.
alter table public.notifications
  drop constraint if exists notifications_event_type_check;
alter table public.notifications
  add constraint notifications_event_type_check check (event_type in (
    'connect_interest','connect_request','connect_counterproposal','connect_response',
    'role_change','role_change_response','ruleset_request','ruleset_request_response',
    'ruleset_proposal','ruleset_change_request','ruleset_response',
    'roulette_task','roulette_task_response','safety_signal',
    'permission_request','permission_response','schedule_proposal','schedule_response'
  ));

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
       'role_change','role_change_response','ruleset_request','ruleset_request_response',
       'ruleset_proposal','ruleset_change_request','ruleset_response',
       'roulette_task','roulette_task_response','safety_signal',
       'permission_request','permission_response','schedule_proposal','schedule_response'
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

create or replace function public.notify_permission_request_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  recipient uuid;
  rel public.relationships;
begin
  select * into rel from public.relationships where id=new.relationship_id;
  if not found then return new; end if;
  if tg_op='INSERT' and new.status='pending' then
    recipient:=case when new.requested_by=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
    perform public.enqueue_notification(
      recipient,new.requested_by,new.relationship_id,null,'permission_request',
      'Ny tilladelsesforespørgsel',
      'En konkret forespørgsel afventer din stillingtagen i kontrolrummet.',
      'dynamic','relationship_permission_requests',new.id,
      'permission-request:'||new.id::text
    );
  elsif tg_op='UPDATE' and old.status is distinct from new.status then
    if old.status='pending' and new.status in ('approved','declined','clarification_requested') then
      perform public.enqueue_notification(
        new.requested_by,auth.uid(),new.relationship_id,null,'permission_response',
        case when new.status='approved' then 'Forespørgslen er godkendt'
          when new.status='declined' then 'Forespørgslen er afslået'
          else 'Der ønskes uddybning' end,
        case when new.status='approved' then 'Din forespørgsel er godkendt.'
          when new.status='declined' then 'Din forespørgsel er afslået.'
          else 'Top har bedt dig uddybe din forespørgsel.' end,
        'dynamic','relationship_permission_requests',new.id,
        'permission-response:'||new.id::text||':'||new.status||':'||coalesce(new.responded_at,now())::text
      );
    elsif old.status='clarification_requested' and new.status='pending' then
      recipient:=case when new.requested_by=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
      perform public.enqueue_notification(
        recipient,new.requested_by,new.relationship_id,null,'permission_request',
        'Forespørgslen er uddybet',
        'Der er sendt en uddybning. Forespørgslen afventer nu din stillingtagen.',
        'dynamic','relationship_permission_requests',new.id,
        'permission-follow-up:'||new.id::text||':'||coalesce(new.followed_up_at,now())::text
      );
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists notify_permission_request_event on public.relationship_permission_requests;
create trigger notify_permission_request_event
after insert or update of status on public.relationship_permission_requests
for each row execute function public.notify_permission_request_event();
revoke all on function public.notify_permission_request_event() from public,anon,authenticated;

create or replace function public.notify_schedule_item_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
  recipient uuid;
begin
  select * into rel from public.relationships where id=new.relationship_id;
  if not found then return new; end if;
  if tg_op='INSERT' and new.status='pending' then
    recipient:=case when new.created_by=rel.initiator_id then rel.invitee_id else rel.initiator_id end;
    perform public.enqueue_notification(
      recipient,new.created_by,new.relationship_id,null,'schedule_proposal',
      'Nyt aftaleforslag',
      'Den anden part har foreslået en aftale eller rutine til kalenderen.',
      'dynamic','relationship_schedule_items',new.id,
      'schedule-proposal:'||new.id::text
    );
  elsif tg_op='UPDATE' and old.status is distinct from new.status then
    if old.status='pending' and new.status in ('accepted','declined') then
      perform public.enqueue_notification(
        new.created_by,auth.uid(),new.relationship_id,null,'schedule_response',
        case when new.status='accepted' then 'Aftaleforslaget er godkendt' else 'Aftaleforslaget er afslået' end,
        case when new.status='accepted' then 'Din foreslåede aftale eller rutine er godkendt.'
          else 'Din foreslåede aftale eller rutine er afslået.' end,
        'dynamic','relationship_schedule_items',new.id,
        'schedule-response:'||new.id::text||':'||new.status
      );
    elsif new.status='cancelled' and old.status in ('pending','accepted') then
      recipient:=case when coalesce(new.cancelled_by,auth.uid())=rel.initiator_id
        then rel.invitee_id else rel.initiator_id end;
      perform public.enqueue_notification(
        recipient,coalesce(new.cancelled_by,auth.uid()),new.relationship_id,null,'schedule_response',
        'Aftalen er annulleret',
        'En aftale eller rutine i jeres kalender er blevet annulleret.',
        'dynamic','relationship_schedule_items',new.id,
        'schedule-cancelled:'||new.id::text||':'||coalesce(new.cancelled_at,now())::text
      );
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists notify_schedule_item_event on public.relationship_schedule_items;
create trigger notify_schedule_item_event
after insert or update of status on public.relationship_schedule_items
for each row execute function public.notify_schedule_item_event();
revoke all on function public.notify_schedule_item_event() from public,anon,authenticated;
