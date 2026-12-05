-- Optional, consent-led rulesets for an active Dominant/submissive relationship.
-- A ruleset is a proposal, not a unilateral source of authority. The recipient
-- must read and explicitly accept it. Requesting changes or declining is always allowed.

create table public.relationship_rulesets (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  version integer not null check (version > 0),
  created_by uuid not null references auth.users(id) on delete cascade,
  assigned_to uuid not null references auth.users(id) on delete cascade,
  title text not null default 'Fælles regelsæt',
  answers jsonb not null,
  document text not null,
  status text not null default 'draft'
    check (status in ('draft','proposed','changes_requested','accepted','declined','withdrawn')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  proposed_at timestamptz,
  accepted_at timestamptz,
  responded_at timestamptz,
  constraint relationship_rulesets_pair_distinct check (created_by <> assigned_to),
  constraint relationship_rulesets_title_length check (char_length(title) between 1 and 100),
  constraint relationship_rulesets_document_length check (char_length(document) between 100 and 12000),
  constraint relationship_rulesets_answers_shape check (
    jsonb_typeof(answers) = 'object'
    and answers ?& array['purpose','communication','expectations','boundaries','routines','responsibilities','privacy','checkins','review','stop_signal']
    and (answers - array['purpose','communication','expectations','boundaries','routines','responsibilities','privacy','checkins','review','stop_signal']::text[]) = '{}'::jsonb
    and char_length(answers->>'purpose') between 1 and 1000
    and char_length(answers->>'communication') between 1 and 1000
    and char_length(answers->>'expectations') between 1 and 1000
    and char_length(answers->>'boundaries') between 1 and 1000
    and char_length(answers->>'routines') between 1 and 1000
    and char_length(answers->>'responsibilities') between 1 and 1000
    and char_length(answers->>'privacy') between 1 and 1000
    and char_length(answers->>'checkins') between 1 and 1000
    and char_length(answers->>'review') between 1 and 1000
    and char_length(answers->>'stop_signal') between 1 and 1000
  ),
  constraint relationship_rulesets_acceptance_time check (
    (status = 'accepted' and accepted_at is not null)
    or (status <> 'accepted' and accepted_at is null)
  ),
  constraint relationship_rulesets_response_time check (
    (status in ('changes_requested','declined') and responded_at is not null)
    or (status not in ('changes_requested','declined') and responded_at is null)
  ),
  constraint relationship_rulesets_proposal_time check (
    (status in ('proposed','changes_requested','accepted','declined') and proposed_at is not null)
    or (status in ('draft','withdrawn') and proposed_at is null)
  ),
  constraint relationship_rulesets_version_unique unique (relationship_id, version)
);

create index relationship_rulesets_relationship_idx
  on public.relationship_rulesets (relationship_id, version desc);

create or replace function public.guard_relationship_ruleset()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel_status text;
  creator_role text;
  recipient_role text;
begin
  if tg_op = 'INSERT' then
    if new.created_by <> auth.uid()
       or new.status <> 'draft'
       or new.proposed_at is not null
       or new.accepted_at is not null
       or new.responded_at is not null then
      raise exception 'A ruleset draft must be created by its author';
    end if;

    select r.status into rel_status
    from public.relationships r
    where r.id = new.relationship_id
      and (r.initiator_id = auth.uid() or r.invitee_id = auth.uid())
      and (r.initiator_id = new.assigned_to or r.invitee_id = new.assigned_to)
      and new.assigned_to <> auth.uid();

    if rel_status is distinct from 'active' then
      raise exception 'Rulesets require an active relationship and the other participant';
    end if;

    select p.role into creator_role from public.profiles p where p.id = new.created_by;
    select p.role into recipient_role from public.profiles p where p.id = new.assigned_to;
    if creator_role is distinct from 'dominant'
       or recipient_role is null
       or recipient_role not in ('sub','slave') then
      raise exception 'A ruleset can only be proposed by a Dominant to a Sub or Slave profile';
    end if;
    return new;
  end if;

  if new.id <> old.id
     or new.relationship_id <> old.relationship_id
     or new.version <> old.version
     or new.created_by <> old.created_by
     or new.assigned_to <> old.assigned_to
     or new.created_at <> old.created_at then
    raise exception 'Ruleset identity is immutable';
  end if;

  if (new.title is distinct from old.title
      or new.answers is distinct from old.answers
      or new.document is distinct from old.document)
     and (auth.uid() <> old.created_by or old.status not in ('draft','changes_requested')) then
    raise exception 'Only the author may edit a draft or requested changes';
  end if;

  if new.status = old.status then
    if new.proposed_at is distinct from old.proposed_at
       or new.accepted_at is distinct from old.accepted_at
       or new.responded_at is distinct from old.responded_at then
      raise exception 'Ruleset timestamps are system-managed';
    end if;
    new.updated_at := now();
    return new;
  end if;

  if old.status = 'draft' and new.status in ('proposed','withdrawn') then
    if auth.uid() <> old.created_by then
      raise exception 'Only the author may submit or withdraw a ruleset';
    end if;
    if new.status = 'proposed' then new.proposed_at := now(); end if;
  elsif old.status = 'proposed' and new.status in ('accepted','declined','changes_requested') then
    if auth.uid() <> old.assigned_to then
      raise exception 'Only the recipient may respond to a proposed ruleset';
    end if;
    if new.status = 'accepted' then
      new.accepted_at := now();
    else
      new.responded_at := now();
    end if;
  elsif old.status = 'proposed' and new.status = 'withdrawn' then
    if auth.uid() <> old.created_by then
      raise exception 'Only the author may withdraw a proposed ruleset';
    end if;
    new.proposed_at := null;
  elsif old.status = 'changes_requested' and new.status in ('proposed','withdrawn') then
    if auth.uid() <> old.created_by then
      raise exception 'Only the author may revise or withdraw a ruleset';
    end if;
    if new.status = 'proposed' then
      new.proposed_at := now();
      new.responded_at := null;
    end if;
  else
    raise exception 'Invalid ruleset state transition';
  end if;

  new.updated_at := now();
  return new;
end;
$$;

create trigger relationship_rulesets_guard_state
before insert or update on public.relationship_rulesets
for each row execute function public.guard_relationship_ruleset();

alter table public.relationship_rulesets enable row level security;

create policy "participants read relationship rulesets"
on public.relationship_rulesets for select to authenticated
using (public.is_relationship_participant(relationship_id));

create policy "participants create ruleset drafts"
on public.relationship_rulesets for insert to authenticated
with check (
  created_by = auth.uid()
  and assigned_to <> auth.uid()
  and public.is_relationship_participant(relationship_id)
);

create policy "ruleset participants update proposal state"
on public.relationship_rulesets for update to authenticated
using (
  public.is_relationship_participant(relationship_id)
  and (created_by = auth.uid() or assigned_to = auth.uid())
)
with check (
  public.is_relationship_participant(relationship_id)
  and (created_by = auth.uid() or assigned_to = auth.uid())
);

revoke all on table public.relationship_rulesets from public, anon, authenticated;
grant select, insert on table public.relationship_rulesets to authenticated;
grant update (title, answers, document, status) on table public.relationship_rulesets to authenticated;
revoke execute on function public.guard_relationship_ruleset() from public, anon, authenticated;

comment on table public.relationship_rulesets is
  'Optional, versioned ruleset proposal for an active Dominant/submissive relationship. The recipient must explicitly accept; it never overrides boundaries or stop rights.';
