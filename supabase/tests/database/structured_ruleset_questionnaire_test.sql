begin;
create schema if not exists extensions;
create extension if not exists pgtap with schema extensions;
select extensions.plan(13);

select extensions.ok(
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='relationship_rulesets' and column_name='questionnaire_answers' and data_type='jsonb'),
  'rulesets store questionnaire answers as JSONB'
);
select extensions.ok(
  exists(select 1 from information_schema.columns where table_schema='public' and table_name='relationship_rulesets' and column_name='structured_rules' and data_type='jsonb'),
  'rulesets store machine-readable structured rules as JSONB'
);
select extensions.ok(
  exists(select 1 from pg_constraint where conrelid='public.relationship_rulesets'::regclass and conname='relationship_rulesets_questionnaire_answers_shape'),
  'questionnaire answers are constrained to a bounded JSON object'
);
select extensions.ok(
  exists(select 1 from pg_constraint where conrelid='public.relationship_rulesets'::regclass and conname='relationship_rulesets_structured_rules_shape'),
  'structured rules are constrained to a bounded JSON array'
);
select extensions.ok(
  exists(select 1 from pg_trigger where tgrelid='public.relationship_rulesets'::regclass and tgname='relationship_rulesets_questionnaire_guard' and not tgisinternal),
  'questionnaire and structured rule payloads are validated on writes'
);
select extensions.ok(
  exists(select 1 from pg_proc where oid='public.guard_relationship_ruleset_questionnaire()'::regprocedure and not prosecdef and coalesce(proconfig,'{}'::text[]) @> array['search_path=""']),
  'questionnaire validation runs as invoker with an empty search_path'
);
select extensions.ok(
  not has_function_privilege('anon','public.guard_relationship_ruleset_questionnaire()','execute'),
  'anonymous users cannot invoke the internal questionnaire trigger function'
);
select extensions.ok(
  not has_function_privilege('authenticated','public.guard_relationship_ruleset_questionnaire()','execute'),
  'authenticated users cannot invoke the internal questionnaire trigger function directly'
);
select extensions.ok(
  position('auth.uid() is distinct from old.created_by' in pg_get_functiondef('public.guard_relationship_ruleset_questionnaire()'::regprocedure)) > 0,
  'questionnaire author guard rejects a missing authenticated identity'
);
select extensions.ok(
  has_column_privilege('authenticated','public.relationship_rulesets','questionnaire_answers','UPDATE'),
  'authenticated participants can submit questionnaire answers through row policies'
);
select extensions.ok(
  has_column_privilege('authenticated','public.relationship_rulesets','structured_rules','UPDATE'),
  'authenticated participants can submit structured rules through row policies'
);
select extensions.ok(
  exists(select 1 from pg_constraint where conrelid='public.relationship_rulesets'::regclass and conname='relationship_rulesets_hide_only_physical'),
  'physical-only visibility constraint remains in place'
);
select extensions.ok(
  exists(select 1 from pg_constraint where conrelid='public.relationship_rulesets'::regclass and conname='relationship_rulesets_concrete_rules_shape'),
  'legacy concrete rule fields remain constrained and compatible'
);

select * from extensions.finish();
rollback;
