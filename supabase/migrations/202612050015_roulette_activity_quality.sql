-- DOMINUS Roulette activity quality standard.
-- Apply after 202612040012_shared_roulette.sql. Safe for existing development data.

alter table public.roulette_activity_pool
  add column completion_criteria text;

alter table public.roulette_sessions
  add column completion_criteria text;

update public.roulette_activity_pool p
set
  description = v.description,
  completion_criteria = v.completion_criteria
from (values
  ('Den fokuserede time',
   'Sub gennemfører én på forhånd valgt praktisk opgave med fuld opmærksomhed. Opgavens omfang aftales før start; Dominant følger kun op som observatør, hvis det er ønsket.',
   'Den aftalte opgave er udført, og Sub har meldt færdig. Hvis opgaven ikke kan afsluttes inden for 20 minutter, stoppes den og omfanget genforhandles.'),
  ('Dagens struktur',
   'Sub skriver en plan med præcis tre realistiske mål for dagen og deler den med Dominant.',
   'Planen indeholder tre konkrete mål, og Sub har delt den.'),
  ('Orden i detaljen',
   'Sub organiserer ét lille, på forhånd afgrænset område, fx én skuffe eller én hylde.',
   'Det valgte område er organiseret, og Sub har taget stilling til alle genstande i området. Maksimal varighed: 20 minutter.'),
  ('Præcision',
   'Sub gennemfører en på forhånd aftalt sekvens med fem ufarlige trin i den aftalte rækkefølge.',
   'Alle fem trin er gennemført i korrekt rækkefølge, eller Sub har stoppet og meldt, hvilket trin der blev nået.'),
  ('Rolig rutine',
   'Sub gennemfører én selvvalgt, på forhånd aftalt aftenrutine og sender en kort afslutningsbesked.',
   'Rutinen er gennemført, og afslutningsbeskeden er sendt. Rutinen må højst vare 15 minutter.'),
  ('Dagens privilegium',
   'Sub vælger frit én belønning fra en liste med tre muligheder, som begge allerede har godkendt, og modtager den.',
   'Sub har valgt og modtaget én af de tre forhåndsgodkendte belønninger. Ingen valgmulighed må indebære pres eller økonomiske forpligtelser.'),
  ('Anerkendelse',
   'Sub skriver eller fortæller tre konkrete ting, som Sub er stolt af. Sub vælger selv, hvad der deles; Dominant lytter og anerkender.',
   'Tre konkrete punkter er delt, eller Sub har valgt at holde dem private. Aktiviteten afsluttes efter højst 10 minutter.'),
  ('Sanselig pause',
   'Sub vælger én behagelig, ikke-seksuel pauseaktivitet fra en fælles forhåndsgodkendt liste og modtager pausen.',
   'Sub har valgt og gennemført én aktivitet i 15 minutter eller afsluttet tidligere efter eget ønske.'),
  ('Personlig playlist',
   'Sub sammensætter en playlist med præcis fem numre til en ønsket stemning og deler den, hvis Sub har lyst.',
   'Playlisten indeholder fem numre. Deling er frivillig og er ikke et krav for at afslutte opgaven.'),
  ('En lille overraskelse',
   'Sub vælger og gennemfører én lille positiv overraskelse for sig selv inden for et på forhånd aftalt budget på nul kroner.',
   'Én overraskelse er valgt og gennemført. Der må ikke opstå køb, gæld eller økonomisk pres.'),
  ('Komfortzone',
   'Sub vælger én lille, frivillig udfordring fra en på forhånd aftalt liste og gennemfører den i eget tempo.',
   'Sub har enten gennemført den valgte udfordring eller aktivt valgt at stoppe. Valget om at stoppe tæller som en gyldig afslutning.'),
  ('Fokusprøven',
   'Sub gennemfører en koncentrationsøvelse i ti minutter med notifikationer slået fra.',
   'Ti minutters øvelse er gennemført, eller Sub har stoppet tidligere uden negative konsekvenser.'),
  ('Modige ord',
   'Sub formulerer ét ønske og én grænse tydeligt, mundtligt eller skriftligt. Sub bestemmer selv, om indholdet deles.',
   'Ét ønske og én grænse er formuleret. Deling og uddybning er frivillig.'),
  ('Tre forsøg',
   'Sub øver én ufarlig færdighed tre gange og noterer én ting, der ændrede sig mellem første og tredje forsøg.',
   'Tre forsøg er gennemført, og én observation er noteret.'),
  ('Det lille initiativ',
   'Sub planlægger én fælles aktivitet og opstiller præcis to mulige forslag, som begge frit kan afslå.',
   'To konkrete forslag med forventet varighed er skrevet ned og præsenteret. Ingen af forslagene er automatisk accepteret.'),
  ('En lille tjeneste',
   'Sub udfører én praktisk tjeneste for Dominant, som på forhånd er ønsket, afgrænset og godkendt af Sub.',
   'Den aftalte tjeneste er udført inden for 15 minutter. Hvis den viser sig større end aftalt, stoppes den og genforhandles.'),
  ('Omsorg i praksis',
   'Sub vælger og forbereder én lille gestus, fx en kop te eller kaffe, som Sub selv har lyst til at tilbyde.',
   'Én gestus er forberedt og tilbudt. Modtageren kan frit takke nej, og Sub har ingen pligt til at gentage den.'),
  ('Planlæg oplevelsen',
   'Sub finder to konkrete forslag til en fælles oplevelse. Hvert forslag skal have en kort beskrivelse, varighed og forventet pris.',
   'To forslag med beskrivelse, varighed og pris er skrevet ned. Ingen booking eller betaling foretages.'),
  ('Et hjælpsomt øjeblik',
   'Sub vælger én lille praktisk opgave, som Sub frivilligt vil udføre for Dominant, og aftaler omfanget først.',
   'Den afgrænsede opgave er udført inden for 10 minutter, eller Sub har meldt fra før start.'),
  ('Taknemmelighed',
   'Sub skriver tre konkrete ting, Sub værdsætter ved relationen, og deler dem kun, hvis Sub ønsker det.',
   'Tre punkter er skrevet. Deling er frivillig; opgaven kan afsluttes privat.'),
  ('Tre refleksioner',
   'Sub besvarer tre korte spørgsmål: Hvad gav tryghed? Hvad var sjovt? Hvad vil Sub justere næste gang?',
   'Alle tre spørgsmål er besvaret privat eller delt efter eget valg. Maksimal varighed: 15 minutter.'),
  ('Grænser og ønsker',
   'Sub formulerer ét ønske, én grænse og ét spørgsmål om dynamikken. Sub bestemmer selv, hvad der deles.',
   'Ét ønske, én grænse og ét spørgsmål er formuleret. Ingen af punkterne skal forhandles eller accepteres med det samme.'),
  ('Tillidsbarometer',
   'Sub giver dagens dynamik en score fra 1 til 5 og nævner én ting, der kunne løfte oplevelsen ét trin.',
   'En score og ét muligt forbedringspunkt er noteret. Der kræves ingen bestemt score eller forklaring.'),
  ('Nærvær',
   'Sub vælger én rolig fælles aktivitet uden telefoner, fx musik, te eller en kort gåtur. Begge kan vælge en anden aktivitet.',
   'Den valgte aktivitet er gennemført i op til 20 minutter, eller afsluttet tidligere efter ønske.'),
  ('Eftertanke',
   'Sub skriver tre linjer om én positiv oplevelse fra relationen. Sub bestemmer selv, om teksten deles.',
   'Tre linjer er skrevet. Deling er frivillig, og teksten kan slettes efter eget ønske.'),
  ('Bedst af tre',
   'Sub vælger ét lille, ufarligt spil og gennemfører tre runder. Resultatet registreres som point eller sejre.',
   'Præcis tre runder er gennemført, og resultatet er registreret.'),
  ('Hukommelsesduel',
   'Sub observerer fem hverdagsgenstande i 20 sekunder. Derefter nævner Sub så mange som muligt uden at se dem.',
   'Sub har forsøgt at nævne alle fem genstande, og antallet af huskede genstande er registreret.'),
  ('Kreativ på tid',
   'Sub laver en lille tegning, tekst eller collage på ti minutter. Sub vælger selv format og deler kun resultatet, hvis ønsket.',
   'Et kreativt udkast er lavet i op til ti minutter. Kvalitet bedømmes ikke; færdiggørelse eller frivilligt stop afslutter opgaven.'),
  ('Quizzen',
   'Sub besvarer fem på forhånd valgte spørgsmål om et fælles interesseområde. Hvert svar kan gives eller springes over.',
   'Fem spørgsmål er forsøgt besvaret, og antal besvarede spørgsmål er registreret. Det er tilladt at springe over.'),
  ('Mission mulig',
   'Sub gennemfører én lille, ufarlig praktisk mission, som er beskrevet og afgrænset før start.',
   'Den beskrevne mission er afsluttet inden for 15 minutter, eller Sub har stoppet og meldt status.'),
  ('Overraskelsesmoment',
   'Sub finder på én lille positiv overraskelse til Dominant inden for de fælles aftaler og uden køb eller økonomisk pres.',
   'Én overraskelse er forberedt og tilbudt. Modtageren kan frit takke nej.'),
  ('Vælg en stemning',
   'Sub vælger én af tre fælles stemninger: rolig, legende eller fokuseret, og beskriver én aktivitet, der passer til valget.',
   'Én stemning og én konkret aktivitet er valgt. Valget forpligter ikke den anden deltager.'),
  ('Hemmelig detalje',
   'Sub forbereder én lille, ufarlig detalje til næste møde, fx en seddel eller en playliste, uden at afsløre indholdet.',
   'Én detalje er forberedt, og Sub har oplyst den forventede forberedelsestid. Ingen udgift er nødvendig.'),
  ('Uventet spørgsmål',
   'Sub stiller ét åbent spørgsmål, som kan starte en ny samtale. Begge må springe over eller svare senere.',
   'Ét spørgsmål er stillet. Et svar er frivilligt og er ikke en betingelse for at afslutte aktiviteten.'),
  ('Mini-eventyr',
   'Sub foreslår én kort gåtur eller hjemmeaktivitet med to mulige ruter eller temaer.',
   'To konkrete muligheder er beskrevet med forventet varighed. Aktiviteten gennemføres kun, hvis begge vælger den.')
) as v(title, description, completion_criteria)
where p.title = v.title;

update public.roulette_sessions s
set completion_criteria = p.completion_criteria
from public.roulette_activity_pool p
where s.activity_id = p.id
  and s.completion_criteria is null;

alter table public.roulette_activity_pool
  alter column completion_criteria set not null,
  add constraint roulette_activity_completion_length
    check (char_length(completion_criteria) between 10 and 500);

alter table public.roulette_sessions
  add constraint roulette_session_completion_check
  check (
    (status = 'waiting' and completion_criteria is null)
    or
    (status in ('revealed','accepted','declined') and completion_criteria is not null)
    or status = 'cancelled'
  );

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
      completion_criteria=chosen.completion_criteria,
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

comment on column public.roulette_activity_pool.completion_criteria is
  'Concrete, measurable end condition for the submissive participant; must not require action by the Dominant.';
comment on column public.roulette_sessions.completion_criteria is
  'Snapshot of the activity completion criterion revealed to both participants.';
