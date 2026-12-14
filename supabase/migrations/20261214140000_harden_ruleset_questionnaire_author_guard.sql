-- A missing auth.uid() must never pass the questionnaire author check.
-- Keep the guard null-safe even when a caller has no authenticated subject.

create or replace function public.guard_relationship_ruleset_questionnaire()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  item jsonb;
  answer_value jsonb;
  item_count integer;
  unique_item_count integer;
begin
  if jsonb_typeof(new.questionnaire_answers) <> 'object'
     or jsonb_array_length(jsonb_path_query_array(new.questionnaire_answers, '$.*')) > 80
     or jsonb_typeof(new.structured_rules) <> 'array'
     or jsonb_array_length(new.structured_rules) > 80 then
    raise exception 'Invalid structured ruleset questionnaire';
  end if;

  for answer_value in
    select value from jsonb_each(new.questionnaire_answers)
  loop
    if jsonb_typeof(answer_value) <> 'string'
       or char_length(btrim(answer_value #>> '{}')) > 1000 then
      raise exception 'Questionnaire answers must be strings of at most 1000 characters';
    end if;
  end loop;

  for item in
    select value from jsonb_array_elements(new.structured_rules)
  loop
    if jsonb_typeof(item) <> 'object'
       or not (item ?& array['id','category','label','value','scope'])
       or (item - array['id','category','label','value','scope']::text[]) <> '{}'::jsonb
       or jsonb_typeof(item->'id') <> 'string'
       or jsonb_typeof(item->'category') <> 'string'
       or jsonb_typeof(item->'label') <> 'string'
       or jsonb_typeof(item->'value') <> 'string'
       or jsonb_typeof(item->'scope') <> 'string'
       or char_length(btrim(item->>'id')) not between 1 and 80
       or char_length(btrim(item->>'category')) not between 1 and 80
       or char_length(btrim(item->>'label')) not between 1 and 200
       or char_length(btrim(item->>'value')) not between 1 and 1000
       or item->>'scope' <> new.mode then
      raise exception 'Invalid structured rule or mismatched ruleset context';
    end if;
  end loop;

  select count(*), count(distinct value->>'id')
    into item_count, unique_item_count
  from jsonb_array_elements(new.structured_rules);

  if item_count <> unique_item_count then
    raise exception 'Structured rule identifiers must be unique';
  end if;

  if tg_op = 'INSERT' then
    -- The row is inserted as a draft with its complete questionnaire payload.
    -- The existing ruleset guard requires draft status and author identity;
    -- the following state transition to proposed requires at least one rule.
    return new;
  end if;

  if new.questionnaire_answers is distinct from old.questionnaire_answers
     or new.structured_rules is distinct from old.structured_rules then
    if auth.uid() is distinct from old.created_by or old.status not in ('draft','changes_requested') then
      raise exception 'Only the author may edit questionnaire answers before resubmission';
    end if;
  end if;

  if new.status = 'proposed'
     and old.status in ('draft','changes_requested')
     and jsonb_array_length(new.structured_rules) = 0 then
    raise exception 'A ruleset proposal must contain at least one concrete selected rule';
  end if;

  return new;
end;
$$;
