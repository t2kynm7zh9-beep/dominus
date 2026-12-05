-- DOMINUS shared Roulette: simultaneous reveal and explicit two-person acceptance.
-- Development migration. Apply incrementally; do not rerun the empty-project bootstrap.

create table public.roulette_activity_pool (
  id uuid primary key default gen_random_uuid(),
  category text not null check (category in ('discipline','reward','challenge','service','mental','competition','surprise')),
  title text not null check (char_length(title) between 3 and 120),
  description text not null check (char_length(description) between 10 and 800),
  duration_minutes integer not null check (duration_minutes between 5 and 90),
  intensity text not null check (intensity in ('low','moderate')),
  mode text not null check (mode in ('remote','in_person','hybrid')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.roulette_sessions (
  id uuid primary key default gen_random_uuid(),
  relationship_id uuid not null references public.relationships(id) on delete cascade,
  created_by uuid not null references auth.users(id) on delete cascade,
  category text not null check (category in ('discipline','reward','challenge','service','mental','competition','surprise')),
  status text not null default 'waiting' check (status in ('waiting','revealed','accepted','declined','cancelled')),
  activity_id uuid references public.roulette_activity_pool(id),
  title text,
  description text,
  duration_minutes integer,
  intensity text,
  mode text,
  created_at timestamptz not null default now(),
  revealed_at timestamptz,
  resolved_at timestamptz,
  constraint roulette_reveal_fields check (
    (status = 'waiting' and activity_id is null and title is null and revealed_at is null)
    or
    (status <> 'waiting' and activity_id is not null and title is not null and revealed_at is not null)
    or status = 'cancelled'
  )
);

create unique index roulette_one_open_session_per_relationship
  on public.roulette_sessions(relationship_id)
  where status in ('waiting','revealed');

create table public.roulette_ready (
  session_id uuid not null references public.roulette_sessions(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  ready_at timestamptz not null default now(),
  primary key (session_id,user_id)
);

create table public.roulette_responses (
  session_id uuid not null references public.roulette_sessions(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  decision text not null check (decision in ('accepted','declined')),
  responded_at timestamptz not null default now(),
  primary key (session_id,user_id)
);

create index roulette_sessions_relationship_idx
  on public.roulette_sessions(relationship_id,created_at desc);

-- A curated low-risk starter pool. Add and review activities through migrations.
insert into public.roulette_activity_pool
(category,title,description,duration_minutes,intensity,mode) values
('discipline','Den fokuserede time','Sub vælger én aftalt praktisk opgave og gennemfører den med fuld opmærksomhed. Dominant aftaler på forhånd, hvad der tæller som færdigt.',20,'low','hybrid'),
('discipline','Dagens struktur','Sub udarbejder en realistisk plan med tre mål og deler den med Dominant til en fælles gennemgang.',15,'low','remote'),
('discipline','Orden i detaljen','Sub organiserer et lille, på forhånd aftalt område og afslutter med en kort status.',20,'low','hybrid'),
('discipline','Præcision','Sub følger en fælles aftalt sekvens på fem ufarlige trin. Begge gennemgår bagefter, hvad der fungerede.',10,'low','remote'),
('discipline','Rolig rutine','Sub gennemfører en aftalt aftenrutine og giver besked, når den er afsluttet.',15,'low','remote'),
('reward','Dagens privilegium','Dominant vælger mellem tre forkælelser, som Sub på forhånd har godkendt. Sub vælger frit én af dem.',10,'low','hybrid'),
('reward','Anerkendelse','Sub deler tre ting, vedkommende er stolt af. Dominant giver konkret og oprigtig anerkendelse.',10,'low','remote'),
('reward','Sanselig pause','Sub vælger en behagelig, ikke-seksuel pauseaktivitet fra en fælles forhåndsgodkendt liste.',15,'low','hybrid'),
('reward','Personlig playlist','Sub sammensætter fem numre til en fælles stemning og fortæller, hvorfor de er valgt.',15,'low','remote'),
('reward','En lille overraskelse','Sub vælger en lille positiv overraskelse til sig selv inden for et på forhånd aftalt budget og deler oplevelsen.',20,'low','hybrid'),
('challenge','Komfortzone','Sub vælger en lille, frivillig udfordring, som føles spændende og overskuelig. Dominant støtter og følger op.',15,'low','hybrid'),
('challenge','Fokusprøven','Sub gennemfører en koncentrationsøvelse i ti minutter uden digitale forstyrrelser.',10,'low','remote'),
('challenge','Modige ord','Sub formulerer ét ønske og én grænse tydeligt. Dominant lytter og gengiver, hvad der blev hørt.',15,'low','remote'),
('challenge','Tre forsøg','Sub prøver en ufarlig færdighed tre gange og noterer, hvad der blev bedre fra forsøg til forsøg.',20,'low','hybrid'),
('challenge','Det lille initiativ','Sub planlægger en fælles aktivitet med to valgmuligheder, som begge kan sige ja eller nej til.',20,'low','remote'),
('service','En lille tjeneste','Sub udfører en på forhånd aftalt, praktisk tjeneste, som gør hverdagen lettere for Dominant.',15,'low','hybrid'),
('service','Omsorg i praksis','Sub forbereder en kop te eller kaffe eller en anden lille gestus, som modtageren ønsker.',10,'low','in_person'),
('service','Planlæg oplevelsen','Sub finder to forslag til en fælles, budgetvenlig oplevelse og præsenterer dem.',20,'low','remote'),
('service','Et hjælpsomt øjeblik','Sub spørger, hvilken lille praktisk opgave der vil være mest hjælpsom i dag, og aftaler omfanget først.',10,'low','hybrid'),
('service','Taknemmelighed','Sub skriver en kort besked med tre konkrete ting, der værdsættes ved relationen.',10,'low','remote'),
('mental','Tre refleksioner','Sub svarer på tre spørgsmål: Hvad gav tryghed? Hvad var sjovt? Hvad vil Sub justere næste gang? Dominant lytter og følger op.',15,'low','remote'),
('mental','Grænser og ønsker','Sub beskriver ét ønske, én grænse og ét spørgsmål. Dominant lytter og gengiver forståelsen.',20,'low','remote'),
('mental','Tillidsbarometer','Sub giver dagens dynamik en score fra 1 til 5 og forklarer, hvad der kan løfte den ét trin. Dominant lytter og følger op.',10,'low','remote'),
('mental','Nærvær','Sub vælger en rolig fælles aktivitet uden telefoner. Begge kan vælge en anden aktivitet eller stoppe.',20,'low','in_person'),
('mental','Eftertanke','Sub skriver tre linjer om en positiv oplevelse fra relationen og deler kun det, vedkommende ønsker.',10,'low','remote'),
('competition','Bedst af tre','Sub vælger et lille spil. Spil tre runder; vinderen vælger næste fælles, ufarlige aktivitet.',15,'low','hybrid'),
('competition','Hukommelsesduel','Dominant lægger fem hverdagsgenstande frem. Sub observerer dem i 20 sekunder og nævner så mange som muligt.',10,'low','in_person'),
('competition','Kreativ på tid','Sub laver en lille tegning, tekst eller collage på ti minutter. Resultatet bedømmes på kreativitet, ikke perfektion.',15,'low','remote'),
('competition','Quizzen','Dominant laver fem spørgsmål om et fælles interesseområde. Sub får ét point per rigtigt svar.',10,'low','remote'),
('competition','Mission mulig','Sub løser en lille praktisk mission inden for 15 minutter. Opgaven aftales konkret og kan altid afvises.',15,'low','hybrid'),
('surprise','Overraskelsesmoment','Sub finder på en lille positiv overraskelse til Dominant. Den skal være inden for jeres aftaler og uden økonomisk pres.',20,'low','hybrid'),
('surprise','Vælg en stemning','Sub vælger én af tre fælles stemninger: rolig, legende eller fokuseret. Dominant vælger en aktivitet inden for den.',10,'low','remote'),
('surprise','Hemmelig detalje','Sub forbereder en lille, ufarlig detalje til næste møde og fortæller kun, hvor længe forberedelsen tager.',15,'low','hybrid'),
('surprise','Uventet spørgsmål','Sub stiller Dominant et spørgsmål, som kan åbne en ny samtale. Begge må springe over.',10,'low','remote'),
('surprise','Mini-eventyr','Sub foreslår en kort gåtur eller hjemmeaktivitet med to mulige ruter eller temaer.',20,'low','in_person');

alter table public.roulette_activity_pool enable row level security;
alter table public.roulette_sessions enable row level security;
alter table public.roulette_ready enable row level security;
alter table public.roulette_responses enable row level security;

revoke all on public.roulette_activity_pool, public.roulette_sessions, public.roulette_ready, public.roulette_responses from public, anon, authenticated;
grant select on public.roulette_sessions to authenticated;

create policy "participants read their roulette sessions"
on public.roulette_sessions for select to authenticated
using (public.is_relationship_participant(relationship_id));

create or replace function public.create_roulette_session(target_relationship_id uuid, target_category text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_session_id uuid;
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise') then
    raise exception 'Invalid roulette category';
  end if;
  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;
  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  insert into public.roulette_sessions(relationship_id,created_by,category)
  values(target_relationship_id,auth.uid(),target_category)
  returning id into new_session_id;
  return new_session_id;
end;
$$;

create or replace function public.mark_roulette_ready(target_session_id uuid)
returns table(session_status text, activity_title text, activity_description text, activity_duration integer, activity_intensity text, activity_mode text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  ready_count integer;
  chosen public.roulette_activity_pool%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id = target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  select * into relationship_row from public.relationships r
  where r.id = session_row.relationship_id for update;
  if not found or relationship_row.status <> 'active'
     or not public.is_age_verified(relationship_row.initiator_id)
     or not public.is_age_verified(relationship_row.invitee_id) then
    raise exception 'Both verified adults must remain in an active relationship';
  end if;
  if session_row.status <> 'waiting' then
    return query select session_row.status,
      case when session_row.status in ('revealed','accepted','declined') then session_row.title else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.description else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.duration_minutes else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.intensity else null end,
      case when session_row.status in ('revealed','accepted','declined') then session_row.mode else null end;
    return;
  end if;
  insert into public.roulette_ready(session_id,user_id)
  values(target_session_id,auth.uid()) on conflict do nothing;
  select count(*) into ready_count from public.roulette_ready rr where rr.session_id = target_session_id;
  if ready_count = 2 then
    select * into chosen from public.roulette_activity_pool p
    where p.category = session_row.category and p.active = true
    order by random() limit 1;
    if not found then raise exception 'No active roulette activities in this category'; end if;
    update public.roulette_sessions s set
      status='revealed',activity_id=chosen.id,title=chosen.title,description=chosen.description,
      duration_minutes=chosen.duration_minutes,intensity=chosen.intensity,mode=chosen.mode,
      revealed_at=now()
    where s.id=target_session_id returning * into session_row;
  end if;
  return query select session_row.status,
    case when session_row.status='revealed' then session_row.title else null end,
    case when session_row.status='revealed' then session_row.description else null end,
    case when session_row.status='revealed' then session_row.duration_minutes else null end,
    case when session_row.status='revealed' then session_row.intensity else null end,
    case when session_row.status='revealed' then session_row.mode else null end;
end;
$$;

create or replace function public.respond_roulette(target_session_id uuid, target_decision text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
  relationship_row public.relationships%rowtype;
  accepted_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_decision not in ('accepted','declined') then raise exception 'Invalid response'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if session_row.status <> 'revealed' then raise exception 'Roulette result is not awaiting a response'; end if;
  if target_decision = 'accepted' then
    select * into relationship_row from public.relationships r
    where r.id = session_row.relationship_id for update;
    if not found or relationship_row.status <> 'active'
       or not public.is_age_verified(relationship_row.initiator_id)
       or not public.is_age_verified(relationship_row.invitee_id) then
      raise exception 'Both verified adults must remain in an active relationship';
    end if;
  end if;
  insert into public.roulette_responses(session_id,user_id,decision)
  values(target_session_id,auth.uid(),target_decision);
  if target_decision='declined' then
    update public.roulette_sessions set status='declined',resolved_at=now() where id=target_session_id;
    return 'declined';
  end if;
  select count(*) into accepted_count from public.roulette_responses rr
  where rr.session_id=target_session_id and rr.decision='accepted';
  if accepted_count=2 then
    update public.roulette_sessions set status='accepted',resolved_at=now() where id=target_session_id;
    return 'accepted';
  end if;
  return 'awaiting_other';
end;
$$;

create or replace function public.cancel_roulette_session(target_session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_row public.roulette_sessions%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into session_row from public.roulette_sessions s
  where s.id=target_session_id for update;
  if not found or not public.is_relationship_participant(session_row.relationship_id) then
    raise exception 'Roulette session not found';
  end if;
  if session_row.status not in ('waiting','revealed') then return false; end if;
  update public.roulette_sessions set status='cancelled',resolved_at=now() where id=target_session_id;
  return true;
end;
$$;

revoke all on function public.create_roulette_session(uuid,text) from public,anon;
revoke all on function public.mark_roulette_ready(uuid) from public,anon;
revoke all on function public.respond_roulette(uuid,text) from public,anon;
revoke all on function public.cancel_roulette_session(uuid) from public,anon;
grant execute on function public.create_roulette_session(uuid,text) to authenticated;
grant execute on function public.mark_roulette_ready(uuid) to authenticated;
grant execute on function public.respond_roulette(uuid,text) to authenticated;
grant execute on function public.cancel_roulette_session(uuid) to authenticated;


-- A participant can inspect only their own readiness/decision; the other party's
-- private response is never exposed through direct table access.
create or replace function public.get_my_roulette_state(target_session_id uuid)
returns table(is_ready boolean, my_decision text)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.roulette_sessions s
    where s.id = target_session_id
      and public.is_relationship_participant(s.relationship_id)
  ) then
    raise exception 'Roulette session not found';
  end if;
  return query
    select
      exists(select 1 from public.roulette_ready rr where rr.session_id = target_session_id and rr.user_id = auth.uid()),
      (select rp.decision from public.roulette_responses rp where rp.session_id = target_session_id and rp.user_id = auth.uid());
end;
$$;

revoke all on function public.get_my_roulette_state(uuid) from public,anon;
grant execute on function public.get_my_roulette_state(uuid) to authenticated;


-- Publish session state changes so both participants see the reveal and decisions live.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'roulette_sessions'
  ) then
    alter publication supabase_realtime add table public.roulette_sessions;
  end if;
end;
$$;

comment on table public.roulette_sessions is
  'Shared two-person Roulette. The activity is not selected or exposed until both participants explicitly mark themselves ready; each participant must then accept the revealed activity.';
