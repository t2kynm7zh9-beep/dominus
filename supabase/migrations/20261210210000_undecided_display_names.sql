-- Relationship-specific display names are controlled by the agreed Dominant.
alter table public.relationships
  add column if not exists dominant_display_name text,
  add column if not exists submissive_display_name text;

alter table public.relationships
  add constraint relationships_display_names_length
  check (
    dominant_display_name is null or char_length(btrim(dominant_display_name)) between 1 and 32
  ) not valid;
alter table public.relationships
  add constraint relationships_submissive_display_name_length
  check (
    submissive_display_name is null or char_length(btrim(submissive_display_name)) between 1 and 32
  ) not valid;

create or replace function public.update_relationship_display_names(
  target_relationship_id uuid,
  target_dominant_name text,
  target_submissive_name text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  dominant_name text;
  submissive_name text;
  conversation_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  dominant_name:=nullif(btrim(target_dominant_name),'');
  submissive_name:=nullif(btrim(target_submissive_name),'');
  if dominant_name is null or submissive_name is null
     or char_length(dominant_name)>32 or char_length(submissive_name)>32 then
    raise exception 'Both display names must contain 1 to 32 characters';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status not in ('active','paused')
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (
         auth.uid() in (rel.initiator_id,rel.invitee_id)
         and coalesce(rel.initiator_relation_role,'undefined')='undefined'
         and coalesce(rel.invitee_relation_role,'undefined')='undefined'
       )
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may change its display names';
  end if;

  update public.relationships
  set dominant_display_name=dominant_name,
      submissive_display_name=submissive_name
  where id=target_relationship_id
  returning * into rel;

  select id into conversation_id from public.chat_conversations
  where relationship_id=target_relationship_id and status='active'
  order by created_at desc limit 1;

  if conversation_id is not null and rel.status='active' then
    insert into public.chat_messages(conversation_id,sender_id,body)
    values(
      conversation_id,
      auth.uid(),
      case
        when coalesce(rel.initiator_relation_role,'undefined')='undefined'
         and coalesce(rel.invitee_relation_role,'undefined')='undefined'
        then 'Visningsnavne til jeres eventuelle Top/Sub-roller er ændret: Top vises som "'||dominant_name||'", og Sub/Slave vises som "'||submissive_name||'".'
        else 'Visningsnavne ændret: Du vises fremover som "'||dominant_name||'", og din Sub/Slave vises som "'||submissive_name||'".'
      end
    );
  end if;

  return jsonb_build_object(
    'dominant_display_name',rel.dominant_display_name,
    'submissive_display_name',rel.submissive_display_name
  );
end;
$$;

revoke all on function public.update_relationship_display_names(uuid,text,text) from public,anon;
grant execute on function public.update_relationship_display_names(uuid,text,text) to authenticated;
