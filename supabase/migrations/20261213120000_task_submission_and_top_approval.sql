-- PR 1: immutable task submissions, Top-only review and private optional evidence.
-- Existing legacy tasks retain their previous completion workflow. New UI-created
-- tasks opt into approval_required=true; all new transitions are database-guarded.

alter table public.relationship_tasks
  add column if not exists approval_required boolean not null default false,
  add column if not exists evidence_required boolean not null default false,
  add column if not exists submission_count integer not null default 0,
  add column if not exists approved_at timestamptz,
  add column if not exists revision_reason text,
  add column if not exists decline_reason text;

-- Existing rows remain on the legacy lifecycle; every newly created task opts
-- into review by default. The trigger below prevents clients opting out.
alter table public.relationship_tasks
  alter column approval_required set default true;

alter table public.relationship_tasks
  drop constraint if exists relationship_tasks_status_check;
alter table public.relationship_tasks
  add constraint relationship_tasks_status_check
  check (status in (
    'proposed','accepted','declined','completed','cancelled',
    'submitted','revision_requested','approved'
  ));

alter table public.relationship_tasks
  drop constraint if exists relationship_tasks_approval_options_check;
alter table public.relationship_tasks
  add constraint relationship_tasks_approval_options_check
  check (not evidence_required or approval_required);

alter table public.relationship_tasks
  drop constraint if exists relationship_tasks_review_reason_length;
alter table public.relationship_tasks
  add constraint relationship_tasks_review_reason_length
  check (
    (revision_reason is null or char_length(revision_reason) <= 1000)
    and (decline_reason is null or char_length(decline_reason) <= 1000)
  );

create table if not exists public.relationship_task_submissions (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references public.relationship_tasks(id) on delete cascade,
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  submission_number integer not null check (submission_number > 0),
  submitted_by uuid not null references auth.users(id) on delete cascade,
  submission_text text,
  evidence_object_path text,
  created_at timestamptz not null default now(),
  constraint relationship_task_submissions_text_length
    check (submission_text is null or char_length(submission_text) <= 3000),
  constraint relationship_task_submissions_unique_sequence
    unique (task_id, submission_number),
  constraint relationship_task_submissions_unique_id_task
    unique (id, task_id)
);

create index if not exists relationship_task_submissions_relationship_idx
  on public.relationship_task_submissions (relationship_id, created_at desc);

create table if not exists public.relationship_task_events (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references public.relationship_tasks(id) on delete cascade,
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  actor_id uuid references auth.users(id) on delete set null,
  event_type text not null check (event_type in (
    'proposed','accepted','declined','cancelled','completed',
    'submitted','revision_requested','approved'
  )),
  from_status text,
  to_status text not null,
  reason text,
  submission_id uuid,
  created_at timestamptz not null default now(),
  constraint relationship_task_events_submission_fk
    foreign key (submission_id)
    references public.relationship_task_submissions(id) on delete set null
);

create index if not exists relationship_task_events_relationship_idx
  on public.relationship_task_events (relationship_id, created_at desc);

alter table public.relationship_task_submissions enable row level security;
alter table public.relationship_task_events enable row level security;
revoke all on public.relationship_task_submissions, public.relationship_task_events
  from public, anon, authenticated;

create or replace function public.can_read_relationship_task_history(target_relationship_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null
    and public.can_access_relationship_content(target_relationship_id)
    and exists (
      select 1
      from public.relationships r
      join public.age_assurance aa on aa.user_id = r.initiator_id
      join public.age_assurance ab on ab.user_id = r.invitee_id
      where r.id = target_relationship_id
        and auth.uid() in (r.initiator_id, r.invitee_id)
        and aa.status = 'verified'
        and ab.status = 'verified'
        and (aa.expires_at is null or aa.expires_at > now())
        and (ab.expires_at is null or ab.expires_at > now())
        and exists (
          select 1 from public.profile_consents ca
          where ca.user_id = r.initiator_id
            and ca.purpose = 'sensitive_profile'
            and ca.withdrawn_at is null
        )
        and exists (
          select 1 from public.profile_consents cb
          where cb.user_id = r.invitee_id
            and cb.purpose = 'sensitive_profile'
            and cb.withdrawn_at is null
        )
    );
$$;

create or replace function public.can_read_relationship_task_evidence(target_relationship_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.can_read_relationship_task_history(target_relationship_id)
    and exists (
      select 1 from public.relationships r
      where r.id = target_relationship_id and r.status = 'active'
    );
$$;

create or replace function public.guard_relationship_task_approval_options()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  creator_role text;
  assignee_role text;
begin
  if tg_op = 'INSERT' then
    if not new.approval_required
       and current_setting('dominus.legacy_task_fixture',true) is distinct from 'on' then
      raise exception 'New tasks must use the approval workflow';
    end if;
    if new.evidence_required and not new.approval_required then
      raise exception 'Evidence requirement needs the approval workflow';
    end if;
    if new.approval_required then
      select * into rel from public.relationships r
      where r.id = new.relationship_id and r.status = 'active'
        and auth.uid() in (r.initiator_id, r.invitee_id)
        and new.assigned_to in (r.initiator_id, r.invitee_id)
        and new.assigned_to <> auth.uid();
      if not found then
        raise exception 'Approval tasks require an active relationship and the other participant';
      end if;
      if rel.initiator_id = new.created_by then
        creator_role := coalesce(rel.initiator_relation_role,'undefined');
        assignee_role := coalesce(rel.invitee_relation_role,'undefined');
      else
        creator_role := coalesce(rel.invitee_relation_role,'undefined');
        assignee_role := coalesce(rel.initiator_relation_role,'undefined');
      end if;
      if not (
        (creator_role in ('dominant','undefined') and assignee_role in ('sub','slave'))
        or (creator_role = 'undefined' and assignee_role = 'undefined')
      ) then
        raise exception 'Only the relationship Top can create an approval task';
      end if;
    end if;
    return new;
  end if;

  if new.approval_required is distinct from old.approval_required
     or new.evidence_required is distinct from old.evidence_required then
    raise exception 'Task approval and evidence requirements are immutable after creation';
  end if;

  if new.status is distinct from old.status then
    if new.status in ('submitted','revision_requested','approved')
       and current_setting('dominus.task_approval_rpc', true) is distinct from 'on' then
      raise exception 'This task transition requires its authorized RPC';
    end if;
    if old.approval_required and old.status = 'accepted' and new.status = 'completed' then
      raise exception 'Approval tasks must be submitted and approved before completion';
    end if;
    if old.approval_required and old.status = 'proposed' and new.status = 'declined'
       and nullif(btrim(new.decline_reason),'') is null then
      raise exception 'A decline reason is required';
    end if;
  end if;

  if current_setting('dominus.task_approval_rpc', true) is distinct from 'on'
     and (
       new.approved_at is distinct from old.approved_at
       or new.revision_reason is distinct from old.revision_reason
     ) then
    raise exception 'Task review metadata is server-managed';
  end if;

  if new.status = 'revision_requested'
     and nullif(btrim(new.revision_reason),'') is null then
    raise exception 'A revision reason is required';
  end if;
  if new.status = 'approved'
     and new.approved_at is null then
    raise exception 'Approval metadata is required';
  end if;
  return new;
end;
$$;

create trigger relationship_tasks_guard_approval_options
before insert or update on public.relationship_tasks
for each row execute function public.guard_relationship_task_approval_options();

create or replace function public.guard_relationship_task_history_append_only()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- Permit referential-action cascades (for relationship/account deletion) while
  -- rejecting direct UPDATE/DELETE attempts against the audit tables.
  if pg_trigger_depth() > 1 then
    if tg_op = 'DELETE' then return old; else return new; end if;
  end if;
  raise exception 'Task submission and event history is append-only';
end;
$$;

create trigger relationship_task_submissions_append_only
before update or delete on public.relationship_task_submissions
for each row execute function public.guard_relationship_task_history_append_only();

create trigger relationship_task_events_append_only
before update or delete on public.relationship_task_events
for each row execute function public.guard_relationship_task_history_append_only();

create or replace function public.record_relationship_task_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_event text;
  v_submission_id uuid;
  v_reason text;
begin
  if tg_op = 'INSERT' then
    v_event := 'proposed';
    insert into public.relationship_task_events(
      task_id, relationship_id, actor_id, event_type, from_status, to_status
    ) values (
      new.id, new.relationship_id, new.created_by, v_event, null, new.status
    );
    return new;
  end if;

  if new.status is not distinct from old.status then
    return new;
  end if;

  v_event := new.status;
  if new.status = 'submitted' then
    select s.id into v_submission_id
    from public.relationship_task_submissions s
    where s.task_id = new.id
    order by s.submission_number desc
    limit 1;
  elsif new.status = 'revision_requested' then
    v_reason := new.revision_reason;
  elsif new.status = 'declined' then
    v_reason := new.decline_reason;
  end if;

  insert into public.relationship_task_events(
    task_id, relationship_id, actor_id, event_type,
    from_status, to_status, reason, submission_id
  ) values (
    new.id, new.relationship_id, auth.uid(), v_event,
    old.status, new.status, v_reason, v_submission_id
  );
  return new;
end;
$$;

create trigger relationship_tasks_record_event_insert
after insert on public.relationship_tasks
for each row execute function public.record_relationship_task_event();

create trigger relationship_tasks_record_event_update
after update of status on public.relationship_tasks
for each row execute function public.record_relationship_task_event();

create or replace function public.can_review_relationship_task(target_task_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null
    and exists (
      select 1
      from public.relationship_tasks t
      join public.relationships r on r.id = t.relationship_id
      where t.id = target_task_id
        and t.approval_required
        and r.status = 'active'
        and public.can_read_relationship_task_history(r.id)
        and auth.uid() in (r.initiator_id,r.invitee_id)
        and auth.uid() <> t.assigned_to
        and (
          (
            r.initiator_relation_role in ('dominant','undefined')
            and r.invitee_relation_role in ('sub','slave')
            and auth.uid() = r.initiator_id
          )
          or (
            r.invitee_relation_role in ('dominant','undefined')
            and r.initiator_relation_role in ('sub','slave')
            and auth.uid() = r.invitee_id
          )
          or (
            coalesce(r.initiator_relation_role,'undefined') = 'undefined'
            and coalesce(r.invitee_relation_role,'undefined') = 'undefined'
          )
        )
    );
$$;

create or replace function public.submit_relationship_task(
  target_task_id uuid,
  target_submission_text text default null,
  target_evidence_object_path text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_task public.relationship_tasks%rowtype;
  v_submission_id uuid;
  v_relationship_status text;
  v_prefix text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_task from public.relationship_tasks
  where id = target_task_id and assigned_to = auth.uid()
  for update;
  if not found then raise exception 'Task not found or not assigned to this user'; end if;
  if not v_task.approval_required then raise exception 'This task does not use approval workflow'; end if;
  if v_task.status not in ('accepted','revision_requested') then
    raise exception 'Only accepted tasks or tasks requiring revision can be submitted';
  end if;
  select status into v_relationship_status from public.relationships
  where id = v_task.relationship_id;
  if v_relationship_status is distinct from 'active'
     or not public.can_read_relationship_task_evidence(v_task.relationship_id) then
    raise exception 'Task submission is unavailable for this relationship';
  end if;
  if target_submission_text is not null and char_length(target_submission_text) > 3000 then
    raise exception 'Submission text is too long';
  end if;
  if v_task.evidence_required and target_evidence_object_path is null then
    raise exception 'Evidence is required for this task';
  end if;
  if target_evidence_object_path is not null then
    v_prefix := v_task.relationship_id::text || '/' || v_task.id::text || '/' || auth.uid()::text || '/';
    if left(target_evidence_object_path,char_length(v_prefix)) <> v_prefix
       or position('..' in target_evidence_object_path) > 0
       or not exists (
         select 1 from storage.objects o
         where o.bucket_id = 'relationship-task-evidence'
           and o.name = target_evidence_object_path
       ) then
      raise exception 'Evidence reference is invalid or unavailable';
    end if;
  end if;

  insert into public.relationship_task_submissions(
    task_id, relationship_id, submission_number, submitted_by,
    submission_text, evidence_object_path
  ) values (
    v_task.id, v_task.relationship_id, v_task.submission_count + 1,
    auth.uid(), nullif(btrim(target_submission_text),''), target_evidence_object_path
  ) returning id into v_submission_id;

  perform set_config('dominus.task_approval_rpc','on',true);
  update public.relationship_tasks
  set status = 'submitted',
      submission_count = submission_count + 1,
      revision_reason = null
  where id = v_task.id;
  return v_submission_id;
end;
$$;

create or replace function public.request_relationship_task_revision(
  target_task_id uuid,
  target_reason text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_task public.relationship_tasks%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if nullif(btrim(target_reason),'') is null or char_length(target_reason) > 1000 then
    raise exception 'A revision reason is required';
  end if;
  select * into v_task from public.relationship_tasks
  where id = target_task_id for update;
  if not found or v_task.status <> 'submitted' then
    raise exception 'Only a submitted task can be returned for revision';
  end if;
  perform 1 from public.relationships where id=v_task.relationship_id for update;
  if not public.can_review_relationship_task(v_task.id) then
    raise exception 'Only the assigned Top can request a revision';
  end if;
  perform set_config('dominus.task_approval_rpc','on',true);
  update public.relationship_tasks
  set status='revision_requested', revision_reason=btrim(target_reason)
  where id=v_task.id;
  perform set_config('dominus.task_approval_rpc','off',true);
  return true;
end;
$$;

create or replace function public.approve_relationship_task(target_task_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_task public.relationship_tasks%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_task from public.relationship_tasks
  where id = target_task_id for update;
  if not found or v_task.status <> 'submitted' then
    raise exception 'Only a submitted task can be approved';
  end if;
  perform 1 from public.relationships where id=v_task.relationship_id for update;
  if not public.can_review_relationship_task(v_task.id) then
    raise exception 'Only the assigned Top can approve this task';
  end if;
  perform set_config('dominus.task_approval_rpc','on',true);
  update public.relationship_tasks
  set status='approved', approved_at=now()
  where id=v_task.id;
  perform set_config('dominus.task_approval_rpc','off',true);
  return true;
end;
$$;

create policy "participants read task submissions"
on public.relationship_task_submissions
for select to authenticated
using (public.can_read_relationship_task_history(relationship_id));

create policy "participants read task event history"
on public.relationship_task_events
for select to authenticated
using (public.can_read_relationship_task_history(relationship_id));

revoke all on function public.can_read_relationship_task_history(uuid) from public, anon;
revoke all on function public.can_read_relationship_task_evidence(uuid) from public, anon;
revoke all on function public.guard_relationship_task_approval_options() from public, anon, authenticated;
revoke all on function public.guard_relationship_task_history_append_only() from public, anon, authenticated;
revoke all on function public.record_relationship_task_event() from public, anon, authenticated;
revoke all on function public.can_review_relationship_task(uuid) from public, anon;
revoke all on function public.submit_relationship_task(uuid,text,text) from public, anon;
revoke all on function public.request_relationship_task_revision(uuid,text) from public, anon;
revoke all on function public.approve_relationship_task(uuid) from public, anon;
grant execute on function public.can_read_relationship_task_history(uuid) to authenticated;
grant execute on function public.can_read_relationship_task_evidence(uuid) to authenticated;
grant execute on function public.can_review_relationship_task(uuid) to authenticated;
grant execute on function public.submit_relationship_task(uuid,text,text) to authenticated;
grant execute on function public.request_relationship_task_revision(uuid,text) to authenticated;
grant execute on function public.approve_relationship_task(uuid) to authenticated;

-- Private evidence objects use a relationship/task/uploader-prefixed path.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values (
  'relationship-task-evidence','relationship-task-evidence',false,10485760,
  array['image/jpeg','image/png','image/webp','application/pdf']::text[]
)
on conflict (id) do update
set public=false,file_size_limit=10485760,
    allowed_mime_types=array['image/jpeg','image/png','image/webp','application/pdf']::text[];

create or replace function public.can_upload_relationship_task_evidence(target_path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null
    and exists (
      select 1 from public.relationship_tasks t
      where t.relationship_id::text = split_part(target_path,'/',1)
        and t.id::text = split_part(target_path,'/',2)
        and t.assigned_to = auth.uid()
        and t.approval_required
        and t.status in ('accepted','revision_requested')
        and split_part(target_path,'/',3) = auth.uid()::text
        and split_part(target_path,'/',4) <> ''
        and position('..' in target_path) = 0
        and public.can_read_relationship_task_evidence(t.relationship_id)
    );
$$;

create or replace function public.can_read_relationship_task_evidence_object(target_path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null
    and exists (
      select 1
      from public.relationship_task_submissions s
      join public.relationship_tasks t on t.id=s.task_id
      where s.evidence_object_path = target_path
        and public.can_read_relationship_task_evidence(s.relationship_id)
        and auth.uid() in (
          (select r.initiator_id from public.relationships r where r.id=s.relationship_id),
          (select r.invitee_id from public.relationships r where r.id=s.relationship_id)
        )
    );
$$;

revoke all on function public.can_upload_relationship_task_evidence(text) from public, anon;
revoke all on function public.can_read_relationship_task_evidence_object(text) from public, anon;
grant execute on function public.can_upload_relationship_task_evidence(text) to authenticated;
grant execute on function public.can_read_relationship_task_evidence_object(text) to authenticated;

drop policy if exists "Task evidence upload by assignee" on storage.objects;
create policy "Task evidence upload by assignee"
on storage.objects for insert to authenticated
with check (
  bucket_id='relationship-task-evidence'
  and public.can_upload_relationship_task_evidence(name)
);

drop policy if exists "Task evidence read by relationship participants" on storage.objects;
create policy "Task evidence read by relationship participants"
on storage.objects for select to authenticated
using (
  bucket_id='relationship-task-evidence'
  and public.can_read_relationship_task_evidence_object(name)
);

drop policy if exists "Task evidence owner delete" on storage.objects;
create policy "Task evidence owner delete"
on storage.objects for delete to authenticated
using (
  bucket_id='relationship-task-evidence'
  and split_part(name,'/',3)=(select auth.uid())::text
  and not exists (
    select 1 from public.relationship_task_submissions s
    where s.evidence_object_path=storage.objects.name
  )
);

do $migration$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname='supabase_realtime' and schemaname='public'
      and tablename='relationship_task_events'
  ) then
    alter publication supabase_realtime add table public.relationship_task_events;
  end if;
end;
$migration$;

comment on table public.relationship_task_submissions is
  'Append-only task submissions. Evidence references are private Storage object paths scoped to one relationship, task and uploader.';
comment on table public.relationship_task_events is
  'Append-only task state history, including each submission, revision request and approval.';


-- Extend the legacy task state guard without changing legacy task behavior.
alter table public.relationship_tasks
  drop constraint if exists relationship_tasks_state_times;
alter table public.relationship_tasks
  add constraint relationship_tasks_state_times
  check (
    (status = 'proposed' and accepted_at is null and completed_at is null and cancelled_at is null and approved_at is null)
    or (status = 'accepted' and accepted_at is not null and completed_at is null and cancelled_at is null and approved_at is null)
    or (status in ('submitted','revision_requested') and accepted_at is not null and completed_at is null and cancelled_at is null and approved_at is null)
    or (status = 'approved' and accepted_at is not null and completed_at is null and cancelled_at is null and approved_at is not null)
    or (status = 'completed' and accepted_at is not null and completed_at is not null and cancelled_at is null and approved_at is null)
    or (status = 'cancelled' and cancelled_at is not null and completed_at is null and approved_at is null)
    or (status = 'declined' and accepted_at is null and completed_at is null and cancelled_at is null and approved_at is null)
  );

create or replace function public.guard_relationship_task_state()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  creator_role text;
  assignee_role text;
begin
  if tg_op = 'INSERT' then
    if new.created_by <> auth.uid()
       or new.status <> 'proposed'
       or new.accepted_at is not null
       or new.completed_at is not null
       or new.cancelled_at is not null
       or new.response_note is not null then
      raise exception 'Tasks must be created by the sender in proposed state';
    end if;
    select * into rel from public.relationships r
    where r.id=new.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.assigned_to in (r.initiator_id,r.invitee_id)
      and new.assigned_to<>auth.uid();
    if not found then
      raise exception 'Tasks require an active relationship and the other participant as assignee';
    end if;
    if rel.initiator_id=new.created_by then
      creator_role:=coalesce(rel.initiator_relation_role,'undefined');
      assignee_role:=coalesce(rel.invitee_relation_role,'undefined');
    else
      creator_role:=coalesce(rel.invitee_relation_role,'undefined');
      assignee_role:=coalesce(rel.initiator_relation_role,'undefined');
    end if;
    if not (
      (creator_role in ('dominant','undefined') and assignee_role in ('sub','slave'))
      or (creator_role='undefined' and assignee_role='undefined')
    ) then
      raise exception 'Only the relationship Dominant can assign a task to its Sub or Slave';
    end if;
    return new;
  end if;

  if new.id<>old.id or new.relationship_id<>old.relationship_id
     or new.created_by<>old.created_by or new.assigned_to<>old.assigned_to
     or new.title<>old.title or new.description is distinct from old.description
     or new.due_at is distinct from old.due_at or new.mode<>old.mode
     or new.intensity<>old.intensity or new.created_at<>old.created_at then
    raise exception 'Task content is immutable after creation';
  end if;

  if new.response_note is distinct from old.response_note
     and auth.uid()<>old.assigned_to then
    raise exception 'Only the assignee may add a response note';
  end if;

  if new.status in ('accepted','completed','submitted','revision_requested','approved') then
    select * into rel from public.relationships r where r.id=old.relationship_id;
    if not found or rel.status<>'active'
       or not public.can_read_relationship_task_history(old.relationship_id) then
      raise exception 'Task actions require an active eligible relationship';
    end if;
    if old.approval_required and new.status in ('accepted','completed') then
      if new.status='completed' then
        raise exception 'Approval tasks must be submitted and approved before completion';
      end if;
    elsif new.status in ('accepted','completed') then
      if rel.initiator_id=old.created_by then
        creator_role:=coalesce(rel.initiator_relation_role,'undefined');
        assignee_role:=coalesce(rel.invitee_relation_role,'undefined');
      else
        creator_role:=coalesce(rel.invitee_relation_role,'undefined');
        assignee_role:=coalesce(rel.initiator_relation_role,'undefined');
      end if;
      if not (
        (creator_role in ('dominant','undefined') and assignee_role in ('sub','slave'))
        or (creator_role='undefined' and assignee_role='undefined')
      ) then
        raise exception 'The current relationship roles no longer permit this task';
      end if;
    end if;
  end if;

  if new.status=old.status then
    if new.accepted_at is distinct from old.accepted_at
       or new.completed_at is distinct from old.completed_at
       or new.cancelled_at is distinct from old.cancelled_at then
      raise exception 'Task timestamps are system-managed';
    end if;
    return new;
  end if;

  if old.status='proposed' and new.status in ('accepted','declined') then
    if auth.uid()<>old.assigned_to then raise exception 'Only the assignee can accept or decline a task'; end if;
    if new.status='accepted' then new.accepted_at:=now(); end if;
    if old.approval_required and new.status='declined' then
      if current_setting('dominus.task_decline_rpc',true) is distinct from 'on' then
        raise exception 'This task transition requires its authorized RPC';
      end if;
      if nullif(btrim(new.decline_reason),'') is null then
        raise exception 'A decline reason is required';
      end if;
    end if;
  elsif old.status='proposed' and new.status='cancelled' then
    if auth.uid()<>old.created_by then raise exception 'Only the sender can cancel a proposed task'; end if;
    new.cancelled_at:=now();
  elsif old.status='accepted' and new.status='completed' then
    if auth.uid()<>old.assigned_to then raise exception 'Only the assignee can mark a task completed'; end if;
    if old.approval_required then raise exception 'Approval tasks must be submitted and approved before completion'; end if;
    new.completed_at:=now();
  elsif old.status in ('accepted','submitted','revision_requested') and new.status='cancelled' then
    if auth.uid() not in (old.created_by,old.assigned_to) then raise exception 'Only a task participant can cancel an active task'; end if;
    new.cancelled_at:=now();
  elsif old.status in ('accepted','revision_requested') and new.status='submitted' then
    if current_setting('dominus.task_approval_rpc',true) is distinct from 'on'
       or auth.uid()<>old.assigned_to then
      raise exception 'Only the assignee can submit through the task submission RPC';
    end if;
  elsif old.status='submitted' and new.status in ('revision_requested','approved') then
    if current_setting('dominus.task_approval_rpc',true) is distinct from 'on'
       or not public.can_review_relationship_task(old.id) then
      raise exception 'Only the assigned Top can review a submitted task';
    end if;
  else
    raise exception 'Invalid task state transition';
  end if;

  return new;
end;
$$;


-- Decline reasons are participant-authored before the terminal transition only.
revoke update (decline_reason) on public.relationship_tasks from authenticated;

create or replace function public.guard_relationship_task_approval_options()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  creator_role text;
  assignee_role text;
begin
  if tg_op = 'INSERT' then
    if not new.approval_required
       and current_setting('dominus.legacy_task_fixture',true) is distinct from 'on' then
      raise exception 'New tasks must use the approval workflow';
    end if;
    if new.evidence_required and not new.approval_required then
      raise exception 'Evidence requirement needs the approval workflow';
    end if;
    if new.approval_required then
      select * into rel from public.relationships r
      where r.id = new.relationship_id and r.status = 'active'
        and auth.uid() in (r.initiator_id, r.invitee_id)
        and new.assigned_to in (r.initiator_id, r.invitee_id)
        and new.assigned_to <> auth.uid();
      if not found then raise exception 'Approval tasks require an active relationship and the other participant'; end if;
      if rel.initiator_id = new.created_by then
        creator_role := coalesce(rel.initiator_relation_role,'undefined');
        assignee_role := coalesce(rel.invitee_relation_role,'undefined');
      else
        creator_role := coalesce(rel.invitee_relation_role,'undefined');
        assignee_role := coalesce(rel.initiator_relation_role,'undefined');
      end if;
      if not (
        (creator_role in ('dominant','undefined') and assignee_role in ('sub','slave'))
        or (creator_role = 'undefined' and assignee_role = 'undefined')
      ) then raise exception 'Only the relationship Top can create an approval task'; end if;
    end if;
    return new;
  end if;

  if new.approval_required is distinct from old.approval_required
     or new.evidence_required is distinct from old.evidence_required then
    raise exception 'Task approval and evidence requirements are immutable after creation';
  end if;
  if new.status is distinct from old.status then
    if new.status in ('submitted','revision_requested','approved')
       and current_setting('dominus.task_approval_rpc', true) is distinct from 'on' then
      raise exception 'This task transition requires its authorized RPC';
    end if;
    if old.approval_required and old.status = 'accepted' and new.status = 'completed' then
      raise exception 'Approval tasks must be submitted and approved before completion';
    end if;
    if old.approval_required and old.status = 'accepted' and new.status = 'declined'
       and nullif(btrim(new.decline_reason),'') is null then
      raise exception 'A decline reason is required';
    end if;
  end if;

  if current_setting('dominus.task_approval_rpc', true) is distinct from 'on'
     and (
       new.approved_at is distinct from old.approved_at
       or new.revision_reason is distinct from old.revision_reason
     ) then
    raise exception 'Task review metadata is server-managed';
  end if;

  if new.status = 'revision_requested'
     and nullif(btrim(new.revision_reason),'') is null then
    raise exception 'A revision reason is required';
  end if;
  if new.status = 'approved'
     and new.approved_at is null then
    raise exception 'Approval metadata is required';
  end if;
  return new;
end;
$$;

grant select on public.relationship_task_submissions, public.relationship_task_events to authenticated;


-- Revalidate the live role pairing at submission time. A former Sub/Slave
-- cannot submit after a role change, and a former Top cannot review later.
create or replace function public.can_submit_relationship_task(target_task_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null
    and exists (
      select 1
      from public.relationship_tasks t
      join public.relationships r on r.id=t.relationship_id
      where t.id=target_task_id
        and t.assigned_to=auth.uid()
        and t.approval_required
        and t.status in ('accepted','revision_requested')
        and r.status='active'
        and public.can_read_relationship_task_evidence(r.id)
        and (
          (
            r.initiator_id=t.created_by
            and r.initiator_relation_role in ('dominant','undefined')
            and r.invitee_relation_role in ('sub','slave')
          )
          or (
            r.invitee_id=t.created_by
            and r.invitee_relation_role in ('dominant','undefined')
            and r.initiator_relation_role in ('sub','slave')
          )
          or (
            coalesce(r.initiator_relation_role,'undefined')='undefined'
            and coalesce(r.invitee_relation_role,'undefined')='undefined'
          )
        )
    );
$$;

revoke all on function public.can_submit_relationship_task(uuid) from public, anon;
grant execute on function public.can_submit_relationship_task(uuid) to authenticated;

create or replace function public.submit_relationship_task(
  target_task_id uuid,
  target_submission_text text default null,
  target_evidence_object_path text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_task public.relationship_tasks%rowtype;
  v_relationship public.relationships%rowtype;
  v_submission_id uuid;
  v_prefix text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_task from public.relationship_tasks
  where id=target_task_id and assigned_to=auth.uid()
  for update;
  if not found then raise exception 'Task not found or not assigned to this user'; end if;
  if not v_task.approval_required then raise exception 'This task does not use approval workflow'; end if;
  if v_task.status not in ('accepted','revision_requested') then
    raise exception 'Only accepted tasks or tasks requiring revision can be submitted';
  end if;
  select * into v_relationship from public.relationships
  where id=v_task.relationship_id for update;
  if not found or v_relationship.status <> 'active' then
    raise exception 'Task submission is unavailable for this relationship';
  end if;
  if not public.can_submit_relationship_task(v_task.id) then
    raise exception 'The current relationship roles or permissions no longer allow submission';
  end if;
  if target_submission_text is not null and char_length(target_submission_text)>3000 then
    raise exception 'Submission text is too long';
  end if;
  if v_task.evidence_required and target_evidence_object_path is null then
    raise exception 'Evidence is required for this task';
  end if;
  if target_evidence_object_path is not null then
    v_prefix:=v_task.relationship_id::text||'/'||v_task.id::text||'/'||auth.uid()::text||'/';
    if left(target_evidence_object_path,char_length(v_prefix))<>v_prefix
       or position('..' in target_evidence_object_path)>0
       or not exists (
         select 1 from storage.objects o
         where o.bucket_id='relationship-task-evidence'
           and o.name=target_evidence_object_path
       ) then
      raise exception 'Evidence reference is invalid or unavailable';
    end if;
  end if;
  insert into public.relationship_task_submissions(
    task_id,relationship_id,submission_number,submitted_by,submission_text,evidence_object_path
  ) values (
    v_task.id,v_task.relationship_id,v_task.submission_count+1,auth.uid(),
    nullif(btrim(target_submission_text),''),target_evidence_object_path
  ) returning id into v_submission_id;
  perform set_config('dominus.task_approval_rpc','on',true);
  update public.relationship_tasks
  set status='submitted',submission_count=submission_count+1,revision_reason=null
  where id=v_task.id;
  perform set_config('dominus.task_approval_rpc','off',true);
  return v_submission_id;
end;
$$;

revoke all on function public.submit_relationship_task(uuid,text,text) from public, anon;
grant execute on function public.submit_relationship_task(uuid,text,text) to authenticated;


-- Preserve audit history if a task or relationship is deleted. This intentionally
-- blocks hard deletion until a dedicated retention/anonymization workflow exists.
alter table public.relationship_task_submissions
  drop constraint if exists relationship_task_submissions_task_id_fkey,
  drop constraint if exists relationship_task_submissions_relationship_id_fkey;
alter table public.relationship_task_submissions
  add constraint relationship_task_submissions_task_id_fkey
    foreign key (task_id) references public.relationship_tasks(id) on delete restrict,
  add constraint relationship_task_submissions_relationship_id_fkey
    foreign key (relationship_id) references public.relationships(id) on delete restrict;

alter table public.relationship_task_events
  drop constraint if exists relationship_task_events_task_id_fkey,
  drop constraint if exists relationship_task_events_relationship_id_fkey;
alter table public.relationship_task_events
  add constraint relationship_task_events_task_id_fkey
    foreign key (task_id) references public.relationship_tasks(id) on delete restrict,
  add constraint relationship_task_events_relationship_id_fkey
    foreign key (relationship_id) references public.relationships(id) on delete restrict;

-- submission_count and decline_reason are server-managed. Direct table writes
-- cannot forge a submission sequence or alter the reason attached to a decline.
create or replace function public.guard_relationship_task_approval_options()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  creator_role text;
  assignee_role text;
begin
  if tg_op = 'INSERT' then
    if not new.approval_required
       and current_setting('dominus.legacy_task_fixture',true) is distinct from 'on' then
      raise exception 'New tasks must use the approval workflow';
    end if;
    if new.evidence_required and not new.approval_required then
      raise exception 'Evidence requirement needs the approval workflow';
    end if;
    if new.approval_required then
      select * into rel from public.relationships r
      where r.id=new.relationship_id and r.status='active'
        and auth.uid() in (r.initiator_id,r.invitee_id)
        and new.assigned_to in (r.initiator_id,r.invitee_id)
        and new.assigned_to<>auth.uid();
      if not found then raise exception 'Approval tasks require an active relationship and the other participant'; end if;
      if rel.initiator_id=new.created_by then
        creator_role:=coalesce(rel.initiator_relation_role,'undefined');
        assignee_role:=coalesce(rel.invitee_relation_role,'undefined');
      else
        creator_role:=coalesce(rel.invitee_relation_role,'undefined');
        assignee_role:=coalesce(rel.initiator_relation_role,'undefined');
      end if;
      if not (
        (creator_role in ('dominant','undefined') and assignee_role in ('sub','slave'))
        or (creator_role='undefined' and assignee_role='undefined')
      ) then raise exception 'Only the relationship Top can create an approval task'; end if;
    end if;
    return new;
  end if;

  if new.approval_required is distinct from old.approval_required
     or new.evidence_required is distinct from old.evidence_required then
    raise exception 'Task approval and evidence requirements are immutable after creation';
  end if;
  if new.submission_count is distinct from old.submission_count
     and current_setting('dominus.task_approval_rpc',true) is distinct from 'on' then
    raise exception 'Submission count is server-managed';
  end if;
  if new.decline_reason is distinct from old.decline_reason
     and current_setting('dominus.task_decline_rpc',true) is distinct from 'on' then
    raise exception 'Decline reason is server-managed';
  end if;
  if new.status is distinct from old.status then
    if new.status in ('submitted','revision_requested','approved')
       and current_setting('dominus.task_approval_rpc',true) is distinct from 'on' then
      raise exception 'This task transition requires its authorized RPC';
    end if;
    if old.approval_required and old.status='accepted' and new.status='completed' then
      raise exception 'Approval tasks must be submitted and approved before completion';
    end if;
    if old.approval_required and old.status='accepted' and new.status='declined'
       and nullif(btrim(new.decline_reason),'') is null then
      raise exception 'A decline reason is required';
    end if;
  end if;
  if current_setting('dominus.task_approval_rpc',true) is distinct from 'on'
     and (
       new.approved_at is distinct from old.approved_at
       or new.revision_reason is distinct from old.revision_reason
     ) then
    raise exception 'Task review metadata is server-managed';
  end if;
  if new.status='revision_requested' and nullif(btrim(new.revision_reason),'') is null then
    raise exception 'A revision reason is required';
  end if;
  if new.status='approved' and new.approved_at is null then
    raise exception 'Approval metadata is required';
  end if;
  return new;
end;
$$;

-- Revoke all task review writes from direct client table updates. The narrow
-- status/response_note grant from the original migration remains in place.
revoke update (submission_count, approved_at, revision_reason, decline_reason)
  on public.relationship_tasks from authenticated;


create or replace function public.decline_relationship_task(
  target_task_id uuid,
  target_reason text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_task public.relationship_tasks%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if nullif(btrim(target_reason),'') is null or char_length(target_reason)>1000 then
    raise exception 'A decline reason is required';
  end if;
  select * into v_task from public.relationship_tasks
  where id=target_task_id for update;
  if not found or v_task.status<>'proposed' then
    raise exception 'Only a proposed task can be declined';
  end if;
  if auth.uid()<>v_task.assigned_to then
    raise exception 'Only the assignee can decline this task';
  end if;
  perform set_config('dominus.task_decline_rpc','on',true);
  update public.relationship_tasks
  set status='declined', decline_reason=btrim(target_reason)
  where id=v_task.id;
  perform set_config('dominus.task_decline_rpc','off',true);
  return true;
end;
$$;

revoke all on function public.decline_relationship_task(uuid,text) from public, anon;
grant execute on function public.decline_relationship_task(uuid,text) to authenticated;


-- Assignee decline is an explicit RPC and always carries a non-empty reason.
create or replace function public.decline_relationship_task(
  target_task_id uuid,
  target_reason text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_task public.relationship_tasks%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if nullif(btrim(target_reason),'') is null or char_length(target_reason)>1000 then
    raise exception 'A decline reason is required';
  end if;
  select * into v_task from public.relationship_tasks
  where id=target_task_id for update;
  if not found or v_task.status<>'proposed' then
    raise exception 'Only a proposed task can be declined';
  end if;
  if auth.uid()<>v_task.assigned_to then
    raise exception 'Only the assignee can decline this task';
  end if;
  perform set_config('dominus.task_decline_rpc','on',true);
  update public.relationship_tasks
  set status='declined',decline_reason=btrim(target_reason)
  where id=v_task.id;
  perform set_config('dominus.task_decline_rpc','off',true);
  return true;
end;
$$;

revoke all on function public.decline_relationship_task(uuid,text) from public,anon;
grant execute on function public.decline_relationship_task(uuid,text) to authenticated;
create or replace function public.decline_relationship_task(
  target_task_id uuid,
  target_reason text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_task public.relationship_tasks%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if nullif(btrim(target_reason),'') is null or char_length(target_reason)>1000 then
    raise exception 'A decline reason is required';
  end if;
  select * into v_task from public.relationship_tasks
  where id=target_task_id for update;
  if not found or v_task.status<>'proposed' then
    raise exception 'Only a proposed task can be declined';
  end if;
  if auth.uid()<>v_task.assigned_to then
    raise exception 'Only the assignee can decline this task';
  end if;
  perform set_config('dominus.task_decline_rpc','on',true);
  update public.relationship_tasks
  set status='declined', decline_reason=btrim(target_reason)
  where id=v_task.id;
  perform set_config('dominus.task_decline_rpc','off',true);
  return true;
end;
$$;

revoke all on function public.decline_relationship_task(uuid,text) from public, anon;
grant execute on function public.decline_relationship_task(uuid,text) to authenticated;


-- Assignee decline is an explicit RPC and always carries a non-empty reason.
create or replace function public.decline_relationship_task(
  target_task_id uuid,
  target_reason text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_task public.relationship_tasks%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if nullif(btrim(target_reason),'') is null or char_length(target_reason)>1000 then
    raise exception 'A decline reason is required';
  end if;
  select * into v_task from public.relationship_tasks
  where id=target_task_id for update;
  if not found or v_task.status<>'proposed' then
    raise exception 'Only a proposed task can be declined';
  end if;
  if auth.uid()<>v_task.assigned_to then
    raise exception 'Only the assignee can decline this task';
  end if;
  perform set_config('dominus.task_decline_rpc','on',true);
  update public.relationship_tasks
  set status='declined',decline_reason=btrim(target_reason)
  where id=v_task.id;
  perform set_config('dominus.task_decline_rpc','off',true);
  return true;
end;
$$;

revoke all on function public.decline_relationship_task(uuid,text) from public,anon;
grant execute on function public.decline_relationship_task(uuid,text) to authenticated;
