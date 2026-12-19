-- A participant may withdraw their own proposed safety-pause resumption.
-- The other participant must never be able to confirm a request after it was
-- withdrawn by its requester.
create or replace function public.cancel_relationship_safety_resume_request(target_relationship_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare rel public.relationships;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into rel from public.relationships
    where id=target_relationship_id for update;
  if not found or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'Relationship participant access required';
  end if;
  if rel.status <> 'paused' or rel.safety_pause_by is null
     or rel.safety_pause_resume_requested_by is distinct from auth.uid() then
    raise exception 'You do not have an active resumption request to withdraw';
  end if;
  perform set_config('dominus.safety_pause_rpc',rel.id::text,true);
  update public.relationships
     set safety_pause_resume_requested_by=null
   where id=rel.id;
  return 'cancelled';
end;
$$;

revoke all on function public.cancel_relationship_safety_resume_request(uuid) from public, anon;
grant execute on function public.cancel_relationship_safety_resume_request(uuid) to authenticated;
