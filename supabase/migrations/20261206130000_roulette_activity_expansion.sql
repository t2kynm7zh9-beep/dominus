-- Expand the curated Roulette pool from five to seven reviewed activities per category.
-- Every activity keeps the submissive participant as the central actor/recipient.
-- Activities are low intensity, bounded, and have a measurable completion criterion.

insert into public.roulette_activity_pool
  (category,title,description,duration_minutes,intensity,mode,completion_criteria)
values
  ('discipline','Fem minutters overblik',
   'Sub gennemgår ét aftalt område i fem minutter og skriver de tre vigtigste næste handlinger ned. Området vælges af Sub inden start.',
   10,'low','remote',
   'Tre konkrete næste handlinger er skrevet ned. Sub kan afslutte tidligere eller springe over uden negative konsekvenser.'),
  ('discipline','Den lille afslutning',
   'Sub vælger én påbegyndt, ufarlig hverdagsopgave og arbejder på den i højst 15 minutter. Opgaven må ikke kræve køb eller kontakt til andre.',
   15,'low','hybrid',
   'Sub har arbejdet på den valgte opgave i op til 15 minutter og meldt status; opgaven behøver ikke være færdig.'),
  ('reward','Vælg din pause',
   'Sub vælger frit én pause blandt tre på forhånd godkendte, gratis muligheder og holder pausen i eget tempo.',
   15,'low','hybrid',
   'Sub har valgt og holdt en pause i op til 15 minutter eller afsluttet tidligere efter eget ønske.'),
  ('reward','Et øjeblik til dig',
   'Sub vælger én lille, behagelig aktivitet, som kun er for Sub, og gennemfører den uden krav om at dokumentere oplevelsen.',
   15,'low','Sub har gennemført eller frivilligt afsluttet den valgte aktivitet. Ingen dokumentation eller deling kræves.'),
  ('challenge','Skift perspektiv',
   'Sub vælger én mindre hverdagssituation og skriver to alternative måder at anskue den på. Indholdet kan holdes privat.',
   10,'low','To alternative perspektiver er skrevet ned. Sub bestemmer selv, om noget deles.'),
  ('challenge','Den rolige udfordring',
   'Sub vælger én ufarlig opgave, der normalt bliver udskudt, og tager det første lille skridt i højst ti minutter.',
   10,'low','Sub har taget ét konkret første skridt eller valgt at stoppe. Begge udfald afslutter aktiviteten gyldigt.'),
  ('service','Gør klar til i morgen',
   'Sub vælger én lille forberedelse til næste dag, fx at lægge egne ting frem eller skrive en kort huskeliste.',
   10,'low','Én forberedelse er gennemført, eller huskelisten er skrevet. Opgaven må ikke skabe udgifter.'),
  ('service','Den aftalte detalje',
   'Sub udfører én lille, på forhånd afgrænset praktisk detalje, som begge har godkendt, og giver en kort status bagefter.',
   10,'low','Den aftalte detalje er udført inden for ti minutter, eller Sub har meldt tilbage, hvorfor den blev stoppet.'),
  ('mental','Dagens temperatur',
   'Sub vurderer egen energi og trivsel på en skala fra 1 til 5 og vælger ét behov, der kan gøre resten af dagen lettere.',
   5,'low','En score og ét muligt behov er noteret. Sub behøver ikke forklare eller dele svaret.'),
  ('mental','Det gode øjeblik',
   'Sub tænker på én positiv oplevelse fra dagen og noterer, hvad der gjorde den god. Deling er frivillig.',
   5,'low','Én oplevelse og én konkret detalje er noteret privat eller delt efter Sub’s eget valg.'),
  ('competition','Hurtig ordleg',
   'Sub finder fem ord inden for et fælles, ufarligt emne på to minutter. Sub kan vælge emnet eller springe aktiviteten over.',
   5,'low','Fem ord er fundet, eller Sub har afsluttet forsøget efter to minutter. Resultatet bedømmes ikke.'),
  ('competition','Mønsterjagten',
   'Sub finder tre fælles træk ved fem hverdagsgenstande eller billeder, som er tilgængelige uden særligt udstyr.',
   10,'low','Tre fælles træk er identificeret. Der er ingen tidsstraf eller konsekvens ved at springe over.'),
  ('surprise','Et venligt valg',
   'Sub vælger én lille, gratis og positiv ting at gøre for sig selv i dag. Valget skal kunne gennemføres uden at ændre andre personers planer.',
   10,'low','Sub har valgt og gennemført handlingen eller besluttet, at i dag ikke er dagen. Begge valg er gyldige.'),
  ('surprise','Tre muligheder',
   'Sub finder på tre korte forslag til en fælles aktivitet, som begge frit kan acceptere, ændre eller afslå.',
   10,'low','Tre forslag med en kort beskrivelse er skrevet ned. Ingen aktivitet er automatisk accepteret.');

comment on table public.roulette_activity_pool is
  'Curated low-intensity Roulette activities. Additions require a migration, a concrete completion criterion, and Sub as the central actor or recipient.';
