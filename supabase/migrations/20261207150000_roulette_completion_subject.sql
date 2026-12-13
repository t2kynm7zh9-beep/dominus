-- Make the submissive participant explicit in every curated Roulette
-- completion criterion without changing the existing measurable requirement.
update public.roulette_activity_pool
set completion_criteria =
  'Sub har afsluttet sin del af aktiviteten, når ' ||
  lower(left(trim(completion_criteria), 1)) ||
  substr(trim(completion_criteria), 2)
where active = true
  and position('Sub' in coalesce(completion_criteria, '')) = 0
  and nullif(trim(completion_criteria), '') is not null;

do $$
begin
  if exists (
    select 1
    from public.roulette_activity_pool
    where active = true
      and position('Sub' in coalesce(completion_criteria, '')) = 0
  ) then
    raise exception 'Every active Roulette completion criterion must explicitly name Sub';
  end if;
end
$$;
