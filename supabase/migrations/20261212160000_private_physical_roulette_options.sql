-- Keep the private physical Roulette path feature-complete: prerequisites are
-- stored atomically before the private result is returned to its creator.
create or replace function public.create_top_only_roulette_session_with_options(
  target_relationship_id uuid,
  target_category text,
  target_options jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  normalized jsonb;
  new_session_id uuid;
begin
  if coalesce(jsonb_typeof(target_options),'') <> 'object'
     or (target_options - array['clothing','equipment','timeframe']) <> '{}'::jsonb
     or coalesce(length(target_options->>'clothing'),0)>200
     or coalesce(length(target_options->>'equipment'),0)>200
     or coalesce(length(target_options->>'timeframe'),0)>40 then
    raise exception 'Invalid Roulette options';
  end if;

  normalized := jsonb_strip_nulls(jsonb_build_object(
    'clothing',nullif(btrim(target_options->>'clothing'),''),
    'equipment',nullif(btrim(target_options->>'equipment'),''),
    'timeframe',nullif(btrim(target_options->>'timeframe'),'')
  ));

  new_session_id := public.create_top_only_roulette_session(
    target_relationship_id,target_category
  );

  update public.roulette_sessions
  set task_options=normalized
  where id=new_session_id
    and created_by=auth.uid()
    and display_mode='top_only'
    and interaction_mode='in_person';

  if not found then
    raise exception 'Private physical Roulette session could not be initialized';
  end if;

  return new_session_id;
end;
$$;

revoke all on function public.create_top_only_roulette_session_with_options(uuid,text,jsonb) from public,anon;
grant execute on function public.create_top_only_roulette_session_with_options(uuid,text,jsonb) to authenticated;
