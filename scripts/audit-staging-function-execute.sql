-- Read-only hosted-staging audit.
-- Run after every staging deployment. This script makes no schema or data changes.
-- It fails if the live client-callable SECURITY DEFINER surface differs from the
-- explicit allowlist in security_grants_test.sql, or if any RPC loses its guards.
do $audit$
declare
  expected text[] := array[
    'activate_relationship_safety_pause(uuid)',
    'add_relationship_points(uuid,integer,text)',
    'apply_relationship_point_action(uuid,text,text,text,integer,jsonb)',
    'approve_roulette_and_send_task(uuid)',
    'approve_roulette_local_task(uuid)',
    'can_access_relationship_content(uuid)',
    'can_chat_with(uuid)',
    'can_create_own_profile()',
    'can_manage_roulette_relationship(uuid)',
    'can_publish_own_profile()',
    'can_read_private_gallery_object(text)',
    'can_read_profile_photo(text)',
    'can_read_relationship_private_profile_photo(uuid,uuid,uuid)',
    'can_submit_profile_consent()',
    'can_upload_private_gallery()',
    'can_upload_profile_photo()',
    'can_use_intelligence()',
    'can_view_private_gallery(uuid,uuid)',
    'can_view_profile(uuid)',
    'cancel_relationship_safety_resume_request(uuid)',
    'cancel_relationship_schedule_item(uuid)',
    'cancel_roulette_session(uuid)',
    'clear_my_online_presence()',
    'complete_relationship_schedule_item(uuid)',
    'confirm_relationship_safety_resume(uuid)',
    'confirm_top_only_roulette_session(uuid,text)',
    'consume_intelligence_quota()',
    'create_connect_invitation_by_public_id(text,text)',
    'create_dominant_roulette_session_with_options(uuid,text,text,jsonb)',
    'create_dominant_roulette_session(uuid,text,text)',
    'create_top_only_roulette_session_with_options(uuid,text,jsonb)',
    'create_top_only_roulette_session(uuid,text)',
    'current_relationship_control_settings(uuid)',
    'declare_adult()',
    'end_relationship(uuid)',
    'get_my_online_visibility()',
    'get_my_public_id()',
    'get_my_relationship_boundary_list(uuid)',
    'get_my_relationship_private_profile_photo(uuid)',
    'get_my_roulette_state(uuid)',
    'get_my_roulette_task_states(uuid,uuid[])',
    'get_online_status(uuid[])',
    'get_relationship_control_settings(uuid)',
    'get_relationship_points_state(uuid)',
    'is_relationship_participant(uuid)',
    'lookup_profile_by_public_id(text)',
    'mark_roulette_ready(uuid)',
    'moderate_report(uuid,text,text)',
    'propose_relationship_schedule_item(uuid,text,text,text,timestamp with time zone,timestamp with time zone,text,timestamp with time zone)',
    'request_permission_to_ask(uuid)',
    'request_relationship_permission(uuid,text,text,text,timestamp with time zone)',
    'request_relationship_role_change(uuid,text)',
    'request_relationship_safety_resume(uuid)',
    'respond_permission_to_ask(uuid,text,text,integer,text)',
    'respond_relationship_permission(uuid,text,text)',
    'respond_relationship_role_change(uuid,text)',
    'respond_relationship_ruleset(uuid,text)',
    'respond_relationship_schedule_item(uuid,text,text)',
    'respond_roulette(uuid,text)',
    'respond_to_dominant_roulette_task(uuid,text)',
    'respond_to_relationship_invitation(uuid,text,text,text)',
    'revise_relationship_permission_request(uuid,text)',
    'revoke_relationship_point_action(uuid)',
    'save_my_boundary_profile(jsonb,boolean)',
    'set_my_online_presence()',
    'set_relationship_gallery_access(uuid,boolean)',
    'set_relationship_online_visibility(uuid,boolean)',
    'set_relationship_private_profile_photo(uuid,uuid)',
    'set_submissive_chat_silence(uuid,integer)',
    'stop_active_top_only_roulette_session(uuid)',
    'stop_roulette_session(uuid)',
    'update_dominant_roulette_options(uuid,jsonb)',
    'update_relationship_display_names(uuid,text,text)',
    'update_submissive_chat_controls(uuid,smallint)',
    'withdraw_my_boundary_profile()',
    'withdraw_relationship_permission_request(uuid)'
  ]::text[];
  actual text[];
begin
  select coalesce(array_agg(p.oid::regprocedure::text order by p.oid::regprocedure::text), '{}'::text[])
    into actual
  from pg_proc p
  join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public'
    and p.prosecdef
    and has_function_privilege('authenticated',p.oid,'execute');

  if actual is distinct from expected then
    raise exception 'Authenticated SECURITY DEFINER allowlist mismatch. Unexpected: %, missing: %',
      array(select unnest(actual) except select unnest(expected)),
      array(select unnest(expected) except select unnest(actual));
  end if;

  if exists (
    select 1
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public'
      and p.prosecdef
      and has_function_privilege('authenticated',p.oid,'execute')
      and (
        has_function_privilege('anon',p.oid,'execute')
        or has_function_privilege('public',p.oid,'execute')
        or not (coalesce(p.proconfig, '{}'::text[]) @> array['search_path=""'])
        or position('auth.uid' in lower(pg_get_functiondef(p.oid))) = 0
      )
  ) then
    raise exception 'A client-callable SECURITY DEFINER function has unsafe grants, search_path, or no auth.uid guard';
  end if;
end
$audit$;

select p.oid::regprocedure::text as signature,
       p.proowner::regrole as owner,
       p.prosecdef as security_definer,
       has_function_privilege('anon',p.oid,'execute') as anon_execute,
       has_function_privilege('authenticated',p.oid,'execute') as authenticated_execute,
       has_function_privilege('public',p.oid,'execute') as public_execute,
       coalesce(p.proconfig,'{}') as function_settings
from pg_proc p
join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public'
  and (has_function_privilege('anon',p.oid,'execute')
       or has_function_privilege('authenticated',p.oid,'execute'))
order by 1;
