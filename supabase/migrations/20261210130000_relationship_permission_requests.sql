-- Relationship-scoped permission requests with explicit Top decisions.
create table if not exists public.relationship_permission_requests (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  requested_by uuid not null references auth.users(id) on delete cascade,
  request_category text not null check (request_category in ('activity','schedule','purchase','communication','other')),
  title text not null check (length(btrim(title)) between 3 and 100),
  details text not null check (length(btrim(details)) between 3 and 1200),
  requested_for timestamptz,
  requester_follow_up text,
  status text not null default 'pending'
    check (status in ('pending','approved','declined','clarification_requested','withdrawn')),
  response_note text,
  responded_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  followed_up_at timestamptz,
  constraint relationship_permission_response_note_length
    check (response_note is null or length(response_note)<=500),
  constraint relationship_permission_follow_up_length
    check (requester_follow_up is null or length(requester_follow_up) between 3 and 1200)
);

create index if not exists relationship_permission_requests_room_created_idx
  on public.relationship_permission_requests(relationship_id,created_at desc);
create index if not exists relationship_permission_requests_pending_idx
  on public.relationship_permission_requests(relationship_id,created_at desc)
  where status in ('pending','clarification_requested');

alter table public.relationship_permission_requests enable row level security;
drop policy if exists relationship_permission_requests_participant_read
  on public.relationship_permission_requests;
create policy relationship_permission_requests_participant_read
  on public.relationship_permission_requests
  for select to authenticated
  using (exists (
    select 1 from public.relationships r
    where r.id=relationship_id
      and (select auth.uid()) in (r.initiator_id,r.invitee_id)
  ));
revoke all on public.relationship_permission_requests from public,anon,authenticated;
grant select on public.relationship_permission_requests to authenticated;

create or replace function public.request_relationship_permission(
  target_relationship_id uuid,
  request_category text,
  request_title text,
  request_details text,
  requested_for timestamptz default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships;
  my_role text;
  other_role text;
  request_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  if coalesce(my_role,'undefined') not in ('sub','slave') or coalesce(other_role,'undefined')<>'dominant' then
    raise exception 'Only the Sub/Slave can submit a permission request';
  end if;
  if request_category not in ('activity','schedule','purchase','communication','other') then
    raise exception 'Invalid permission request category';
  end if;
  if length(btrim(coalesce(request_title,''))) not between 3 and 100
     or length(btrim(coalesce(request_details,''))) not between 3 and 1200 then
    raise exception 'A title and details are required';
  end if;
  insert into public.relationship_permission_requests(
    relationship_id,requested_by,request_category,title,details,requested_for
  ) values (
    rel.id,auth.uid(),request_category,btrim(request_title),btrim(request_details),requested_for
  ) returning id into request_id;
  return request_id;
end;
$$;

create or replace function public.respond_relationship_permission(
  target_request_id uuid,
  decision text,
  response_note text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  req public.relationship_permission_requests;
  rel public.relationships;
  my_role text;
  other_role text;
  next_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if decision is null or decision not in ('approve','decline','clarification') then
    raise exception 'Unsupported permission decision';
  end if;
  if length(coalesce(response_note,''))>500
     or (decision='clarification' and length(btrim(coalesce(response_note,'')))<3) then
    raise exception 'A short clarification note is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'pending' then
    raise exception 'Permission request is no longer pending';
  end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id)
     or req.requested_by not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  if coalesce(my_role,'undefined')<>'dominant' or coalesce(other_role,'undefined') not in ('sub','slave')
     or auth.uid()=req.requested_by then
    raise exception 'Only the assigned Top can decide this request';
  end if;
  next_status:=case decision
    when 'approve' then 'approved'
    when 'decline' then 'declined'
    else 'clarification_requested' end;
  update public.relationship_permission_requests
    set status=next_status,response_note=nullif(btrim(coalesce(response_note,'')),''),
        responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  return next_status;
end;
$$;

create or replace function public.revise_relationship_permission_request(
  target_request_id uuid,
  follow_up text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  req public.relationship_permission_requests;
  rel public.relationships;
  my_role text;
  other_role text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if length(btrim(coalesce(follow_up,''))) not between 3 and 1200 then
    raise exception 'A follow-up explanation is required';
  end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.status<>'clarification_requested' or req.requested_by<>auth.uid() then
    raise exception 'This request is not awaiting your clarification';
  end if;
  select * into rel from public.relationships
    where id=req.relationship_id for update;
  if not found or rel.status<>'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  my_role:=case when auth.uid()=rel.initiator_id
    then rel.initiator_relation_role else rel.invitee_relation_role end;
  other_role:=case when auth.uid()=rel.initiator_id
    then rel.invitee_relation_role else rel.initiator_relation_role end;
  if coalesce(my_role,'undefined') not in ('sub','slave') or coalesce(other_role,'undefined')<>'dominant' then
    raise exception 'Only the assigned Sub/Slave can clarify this request';
  end if;
  update public.relationship_permission_requests
    set requester_follow_up=btrim(follow_up),followed_up_at=now(),status='pending'
    where id=req.id;
  return 'pending';
end;
$$;

create or replace function public.withdraw_relationship_permission_request(
  target_request_id uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  req public.relationship_permission_requests;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into req from public.relationship_permission_requests
    where id=target_request_id for update;
  if not found or req.requested_by<>auth.uid()
     or req.status not in ('pending','clarification_requested') then
    raise exception 'Only your open permission request can be withdrawn';
  end if;
  update public.relationship_permission_requests
    set status='withdrawn',responded_by=auth.uid(),responded_at=now()
    where id=req.id;
  return 'withdrawn';
end;
$$;

revoke all on function public.request_relationship_permission(uuid,text,text,text,timestamptz) from public,anon;
revoke all on function public.respond_relationship_permission(uuid,text,text) from public,anon;
revoke all on function public.revise_relationship_permission_request(uuid,text) from public,anon;
revoke all on function public.withdraw_relationship_permission_request(uuid) from public,anon;
grant execute on function public.request_relationship_permission(uuid,text,text,text,timestamptz) to authenticated;
grant execute on function public.respond_relationship_permission(uuid,text,text) to authenticated;
grant execute on function public.revise_relationship_permission_request(uuid,text) to authenticated;
grant execute on function public.withdraw_relationship_permission_request(uuid) to authenticated;

alter publication supabase_realtime add table public.relationship_permission_requests;
