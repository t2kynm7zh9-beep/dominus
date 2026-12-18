begin;

create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;

select extensions.plan(59);

-- RLS must be enabled on every exposed application table.
select extensions.ok(
  (select rowsecurity from pg_tables where schemaname='public' and tablename='age_assurance'),
  'age_assurance has RLS enabled'
);
select extensions.ok(
  (select rowsecurity from pg_tables where schemaname='public' and tablename='profile_consents'),
  'profile_consents has RLS enabled'
);
select extensions.ok(
  (select rowsecurity from pg_tables where schemaname='public' and tablename='profiles'),
  'profiles has RLS enabled'
);
select extensions.ok(
  (select rowsecurity from pg_tables where schemaname='public' and tablename='blocks'),
  'blocks has RLS enabled'
);
select extensions.ok(
  (select rowsecurity from pg_tables where schemaname='public' and tablename='reports'),
  'reports has RLS enabled'
);
select extensions.ok(
  (select rowsecurity from pg_tables where schemaname='public' and tablename='likes'),
  'likes has RLS enabled'
);

-- Anonymous users must have no direct access to any application table.
select extensions.ok(not has_table_privilege('anon','public.profiles','select'), 'anon cannot read profiles');
select extensions.ok(not has_table_privilege('anon','public.likes','select'), 'anon cannot read likes');
select extensions.ok(not has_table_privilege('anon','public.reports','insert'), 'anon cannot submit reports');

-- The browser cannot inspect or forge age-assurance results.
select extensions.ok(not has_table_privilege('authenticated','public.age_assurance','select'), 'authenticated cannot read age assurance');
select extensions.ok(not has_table_privilege('authenticated','public.age_assurance','insert'), 'authenticated cannot insert age assurance');
select extensions.ok(not has_table_privilege('authenticated','public.age_assurance','update'), 'authenticated cannot update age assurance');

-- Profiles: read/create/update only; no hard-delete from the browser.
select extensions.ok(has_any_column_privilege('authenticated','public.profiles','select'), 'authenticated can read policy-filtered profiles');
select extensions.ok(has_any_column_privilege('authenticated','public.profiles','insert'), 'authenticated can attempt profile creation subject to RLS');
select extensions.ok(has_any_column_privilege('authenticated','public.profiles','update'), 'authenticated can attempt own profile updates subject to RLS');
select extensions.ok(not has_table_privilege('authenticated','public.profiles','delete'), 'authenticated cannot hard-delete profiles');

-- Likes and blocks: user-owned create/read/remove operations only.
select extensions.ok(has_table_privilege('authenticated','public.likes','select'), 'authenticated can read policy-filtered likes');
select extensions.ok(has_table_privilege('authenticated','public.likes','insert'), 'authenticated can attempt likes subject to RLS');
select extensions.ok(has_table_privilege('authenticated','public.likes','delete'), 'authenticated can remove own likes subject to RLS');
select extensions.ok(has_table_privilege('authenticated','public.blocks','delete'), 'authenticated can remove own blocks subject to RLS');

-- Reports are append-only for users; moderation status is not user-editable.
select extensions.ok(has_table_privilege('authenticated','public.reports','insert'), 'authenticated can submit reports subject to RLS');
select extensions.ok(not has_table_privilege('authenticated','public.reports','update'), 'authenticated cannot change report status');
select extensions.ok(not has_table_privilege('authenticated','public.reports','delete'), 'authenticated cannot delete reports');

-- Relationship state is writable only through the three guarded workflow fields.
select extensions.ok(
  not has_table_privilege('authenticated','public.relationships','DELETE'),
  'authenticated cannot hard-delete relationship rows outside the guarded exit workflow'
);
-- Identity and system-managed timestamps must never be directly client-editable.
select extensions.ok(has_column_privilege('authenticated','public.relationships','status','UPDATE'), 'authenticated can request guarded relationship state transitions');
select extensions.ok(has_column_privilege('authenticated','public.relationships','initiator_relation_role','UPDATE'), 'authenticated can request guarded initiator role changes');
select extensions.ok(has_column_privilege('authenticated','public.relationships','invitee_relation_role','UPDATE'), 'authenticated can request guarded invitee role changes');
select extensions.ok(not has_column_privilege('authenticated','public.relationships','id','UPDATE'), 'authenticated cannot rewrite relationship identity');
select extensions.ok(not has_column_privilege('authenticated','public.relationships','initiator_id','UPDATE'), 'authenticated cannot change the relationship initiator');
select extensions.ok(not has_column_privilege('authenticated','public.relationships','invitee_id','UPDATE'), 'authenticated cannot change the relationship invitee');
select extensions.ok(not has_column_privilege('authenticated','public.relationships','created_at','UPDATE'), 'authenticated cannot rewrite relationship creation time');
select extensions.ok(not has_column_privilege('authenticated','public.relationships','accepted_at','UPDATE') and not has_column_privilege('authenticated','public.relationships','ended_at','UPDATE'), 'authenticated cannot forge system-managed relationship timestamps');

-- Internal helper functions are not directly callable by browser users.
select extensions.ok(not has_function_privilege('authenticated','public.is_age_verified(uuid)','execute'), 'age verification helper is private');
select extensions.ok(not has_function_privilege('authenticated','public.has_active_profile_consent(uuid)','execute'), 'consent helper is private');


-- Date-of-birth age-assurance RPCs are not available to browser users.
select extensions.ok(not has_function_privilege('authenticated','public.declare_adult(date)','execute') and not has_function_privilege('anon','public.declare_adult(date)','execute'), 'birth-date age declaration RPC is unavailable to browser roles');
select extensions.ok(not has_function_privilege('authenticated','public.record_self_declared_age(uuid,date)','execute') and not has_function_privilege('anon','public.record_self_declared_age(uuid,date)','execute'), 'direct age-recording helper is unavailable to browser roles');

-- Only the purpose-limited policy helpers are callable by authenticated users.
select extensions.ok(has_function_privilege('authenticated','public.can_view_profile(uuid)','execute'), 'authenticated can call the profile eligibility helper');
select extensions.ok(has_function_privilege('authenticated','public.can_create_own_profile()','execute'), 'authenticated can call the own-profile creation helper');
select extensions.ok(has_function_privilege('authenticated','public.can_submit_profile_consent()','execute'), 'authenticated can call the consent eligibility helper');
select extensions.ok(has_function_privilege('authenticated','public.can_publish_own_profile()','execute'), 'authenticated can call the own-profile publication helper');

select extensions.ok(
  (select prosecdef and coalesce(proconfig, '{}'::text[]) @> array['search_path=""']
   from pg_proc where oid='public.guard_relationship_state()'::regprocedure),
  'relationship state trigger is SECURITY DEFINER with an empty search_path'
);
select extensions.ok(
  not has_function_privilege('anon','public.guard_relationship_state()','execute')
  and not has_function_privilege('authenticated','public.guard_relationship_state()','execute'),
  'relationship state trigger cannot be invoked directly by browser roles'
);

select extensions.ok(
  not has_function_privilege('anon','public.require_boundary_consent_for_profile()','execute')
  and not has_function_privilege('authenticated','public.require_boundary_consent_for_profile()','execute'),
  'boundary consent trigger cannot be invoked directly by browser roles'
);
select extensions.ok(
  not has_function_privilege('anon','public.withdraw_boundary_profile_on_consent_withdrawal()','execute')
  and not has_function_privilege('authenticated','public.withdraw_boundary_profile_on_consent_withdrawal()','execute'),
  'boundary withdrawal trigger cannot be invoked directly by browser roles'
);

select extensions.ok(
  not has_function_privilege('anon','public.guard_participant_boundary_consent_update()','execute')
  and not has_function_privilege('authenticated','public.guard_participant_boundary_consent_update()','execute')
  and (select coalesce(proconfig, '{}'::text[]) @> array['search_path=""']
       from pg_proc where oid='public.guard_participant_boundary_consent_update()'::regprocedure),
  'boundary consent update trigger is not browser-callable and has an empty search_path'
);

-- SECURITY DEFINER and trigger functions must use an empty search_path.
select extensions.ok(
  (select coalesce(proconfig, '{}'::text[]) @> array['search_path=""'] from pg_proc where oid='public.is_age_verified(uuid)'::regprocedure),
  'age verification helper has an empty search_path'
);
select extensions.ok(
  (select coalesce(proconfig, '{}'::text[]) @> array['search_path=""'] from pg_proc where oid='public.has_active_profile_consent(uuid)'::regprocedure),
  'consent helper has an empty search_path'
);
select extensions.ok(
  (select coalesce(proconfig, '{}'::text[]) @> array['search_path=""'] from pg_proc where oid='public.can_view_profile(uuid)'::regprocedure),
  'profile visibility helper has an empty search_path'
);
select extensions.ok(
  (select coalesce(proconfig, '{}'::text[]) @> array['search_path=""'] from pg_proc where oid='public.guard_profile_consent_update()'::regprocedure),
  'consent trigger has an empty search_path'
);
select extensions.ok(
  (select coalesce(proconfig, '{}'::text[]) @> array['search_path=""'] from pg_proc where oid='public.set_updated_at()'::regprocedure),
  'updated-at trigger has an empty search_path'
);

select extensions.ok(not has_function_privilege('anon','public.guard_chat_conversation_state()','execute') and not has_function_privilege('authenticated','public.guard_chat_conversation_state()','execute'),'chat conversation trigger cannot be invoked directly by browser roles');
select extensions.ok(not has_function_privilege('anon','public.guard_chat_message_insert()','execute') and not has_function_privilege('authenticated','public.guard_chat_message_insert()','execute'),'chat message trigger cannot be invoked directly by browser roles');

select extensions.ok(
  (select count(*) = 5 from pg_trigger where not tgisinternal and tgname in (
    'close_chats_after_block',
    'close_chats_after_consent_withdrawal',
    'close_chats_after_age_assurance_change',
    'close_chats_after_unlike',
    'close_chats_after_profile_hidden'
  )),
  'all five eligibility and safety events automatically close affected chats'
);
select extensions.ok(
  not has_function_privilege('anon','public.close_chats_for_user()','execute')
  and not has_function_privilege('authenticated','public.close_chats_for_user()','execute'),
  'automatic chat closure helper cannot be called directly by browser roles'
);
select extensions.ok(
  (select prosecdef and coalesce(proconfig, '{}'::text[]) @> array['search_path=""']
   from pg_proc where oid='public.close_chats_for_user()'::regprocedure),
  'automatic chat closure helper is SECURITY DEFINER with an empty search_path'
);


-- Every relationship-control SECURITY DEFINER function introduced or hardened
-- for the closed-beta candidate must keep an empty search_path. These functions
-- bypass RLS, so a future migration must not silently reintroduce a writable
-- schema lookup path.
select extensions.ok(
  (
    select count(*) = 26
       and count(distinct p.proname) = 26
       and coalesce(bool_and(
         p.prosecdef
         and coalesce(p.proconfig, '{}'::text[]) @> array['search_path=""']
         and not has_function_privilege('anon', p.oid, 'execute')
       ), false)
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = any(array[
        'add_relationship_points',
        'apply_relationship_point_action',
        'get_relationship_points_state',
        'revoke_relationship_point_action',
        'request_permission_to_ask',
        'request_relationship_permission',
        'respond_permission_to_ask',
        'respond_relationship_permission',
        'revise_relationship_permission_request',
        'set_relationship_gallery_access',
        'current_relationship_control_settings',
        'get_my_roulette_task_states',
        'request_relationship_role_change',
        'respond_relationship_role_change',
        'respond_relationship_ruleset',
        'set_submissive_chat_silence',
        'update_relationship_display_names',
        'update_submissive_chat_controls',
        'set_relationship_online_visibility',
        'guard_relationship_blocked_write',
        'propose_relationship_schedule_item',
        'respond_relationship_schedule_item',
        'cancel_relationship_schedule_item',
        'complete_relationship_schedule_item',
        'guard_chat_message_insert',
        'guard_relationship_state'
      ])
  ),
  'all 26 relationship-control SECURITY DEFINER functions use an empty search_path and are not executable by anon'
);

-- Client-callable SECURITY DEFINER functions are an explicit allowlist.
-- A newly added RPC must be reviewed and added deliberately.
select extensions.ok(
  (
    select array_agg(p.oid::regprocedure::text order by p.oid::regprocedure::text)
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public'
      and p.prosecdef
      and has_function_privilege('authenticated',p.oid,'execute')
  ) = array[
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
  ]::text[],
  'authenticated-callable SECURITY DEFINER functions match the explicit allowlist'
);

select extensions.ok(
  (
    select count(*) = 76
       and coalesce(bool_and(
         coalesce(p.proconfig, '{}'::text[]) @> array['search_path=""']
         and not has_function_privilege('anon',p.oid,'execute')
         and not has_function_privilege('public',p.oid,'execute')
         and position('auth.uid' in lower(pg_get_functiondef(p.oid))) > 0
       ),false)
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public'
      and p.prosecdef
      and has_function_privilege('authenticated',p.oid,'execute')
  ),
  'all allowlisted client SECURITY DEFINER functions enforce auth context and empty search_path'
);

create function public.__dominus_default_execute_probe() returns boolean
language sql
as 'select true';

select extensions.ok(
  not has_function_privilege('anon', 'public.__dominus_default_execute_probe()', 'execute')
  and not has_function_privilege('authenticated', 'public.__dominus_default_execute_probe()', 'execute')
  and not has_function_privilege('public', 'public.__dominus_default_execute_probe()', 'execute'),
  'new public functions do not inherit browser or PUBLIC EXECUTE'
);

drop function public.__dominus_default_execute_probe();

select * from extensions.finish();
rollback;
