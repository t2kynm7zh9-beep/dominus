# DOMINUS Beta 0 – styrende strategi og status

Sidst opdateret: 19. december 2026

Dette er den eneste autoritative statusfil for Beta 0. Historiske noter i andre dokumenter er ikke gældende, hvis de strider mod beslutningerne nedenfor.

## Mål
En privat, installerbar og sammenhængende DOMINUS Beta 0 med alle hidtil aftalte kernefunktioner, gratis drift og udelukkende syntetiske testdata. Beta 0 er ikke en offentlig eller produktionsklar release.

## Ufravigelige rammer
- Ingen betaling eller Supabase-opgradering.
- Ingen ændringer i `main`, produktion eller det gamle staging-projekt.
- PR #22 forbliver Draft og må ikke flettes uden særskilt godkendelse.
- Intelligence forbliver slukket.
- Arbejdet foregår på den godkendte kandidatgren og det nye staging-projekt.
- Én fase ad gangen; ingen procenttal.
- Ingen dashboardhandlinger, betalingsvalg eller ændringer, der overskrider Free-grænser, uden Kevins godkendelse.
- Migrationer og historik må ikke fabrikeres eller omskrives.

## Godkendte produktbeslutninger
### Pause og sikkerhedsudgange
- Kun Top kan aktivere og genoptage en sikkerhedspause.
- Hvis begge relationens roller er ubestemte, kan begge deltagere aktivere og genoptage.
- Fast rolle som Bund kan hverken aktivere eller genoptage sikkerhedspausen.
- Pause stopper fælles aktiviteter og automatiske konsekvenser.
- Bund kan altid afslå en opgave, blokere, rapportere, trække samtykke tilbage og afslutte relationen.
- Pause må aldrig blokere disse udgange.
- En afsluttet relation er terminal.

### Galleri
- Top bestemmer, hvornår Tops galleri er åbent for Bund, og kan låse det igen.
- Bund kan ikke ændre Tops tilladelse.
- Top har adgang til Bunds galleri efter den aftalte asymmetriske model.
- Bund har ikke automatisk adgang til Tops galleri.

### Connect, match og chat
- Gensidig interesse skaber et Match, som vises i matchoversigten/indbakken.
- Match skaber hverken relation eller chat.
- Roller aftales efterfølgende og kræver begge deltageres accept.
- Når relationen er etableret, oprettes relationens chat automatisk.
- Der er ingen separat chatinvitation som produktfunktion. Eventuelle rester af den gamle invitationstilstand må ikke fjernes, før Kevin har godkendt en oprydningsplan.

### Øvrige kernefunktioner
Connect, almindelige matches, rollebaseret interesse, DOMINUS-ID-søgning, profiler, relationer, chat, kontrolrum, galleri, grænser, regelsæt, Roulette, opgaver, point, rapportering, blokering, samtykke og afslutning er alle en del af målet for Beta 0. Produktet må ikke reduceres til en opgaveapp.

## Faseplan
- **A – Eksisterende kerne:** kandidatens sikkerhed, migrationsparitet, privat hosting, iPhone og testmatrix med tre konti.
- **B – Opgavegodkendelse:** foreslået, accepteret, indsendt, revision, godkendt; privat historik og sikre afvisninger.
- **C – Dagligt spørgsmål:** først manuel version, derefter automatisk bedømmelse ved indsendt svar.
- **D – Teknisk prøve:** Supabase Free-grænser, pg_cron/pg_net, Edge Function, iPhone Web Push og service worker. Fallback ved upålidelig push er påmindelser i appen og e-mail; stop og spørg Kevin, om funktionerne fortsat giver mening.
- **E – Rutiner:** Husk mig, godmorgen/godnat og automatiske daglige spørgsmål på bevist infrastruktur.
- **F – Invitationer:** sikker tokenbaseret invitation; specifikation forelægges Kevin før implementering.
- **G – Regression og overlevering:** samlet iPhone-/browser-test, rapport og ZIP fra samme grønne commit.

Hver fase har højst én sides kravspecifikation. Alle funktioner kræver databasehåndhævede rettigheder, positive og negative pgTAP-tests, to-bruger-browsertests og regression af berørte funktioner.

## Fase A – aktuel status
### Kandidat før Phase A-korrektion
- Repository: `t2kynm7zh9-beep/dominus`
- PR: #22, Draft, ikke flettet.
- Branch: `release-candidate/staging-clean-2026-12-13`
- Sidst fuldt verificerede commit før korrektion: `9c2430cec5f9d093c4ae86ed2f11f052d51291ea`.
- Push workflow: `50404710898`, alle fire jobs bestået.
- PR workflow: `50404717283`, alle fire jobs bestået.
- Disse CI-resultater gælder den tidligere commit; Phase A-korrektionens nye CI skal kontrolleres særskilt.

### Nyt staging-projekt
- Project ref: `qrsclfgxynyvehsvyqtz`.
- 42 offentlige tabeller.
- 174 registrerede migrationer før den nye sikkerhedspause-migration.
- Ingen ændringer i det gamle staging-projekt eller produktion.

### Sikkerhedsfund
- 76 authenticated-callable SECURITY DEFINER-funktioner er i den eksplicitte allowlist.
- Den seneste strukturelle kontrol viste 0 af disse callable funktioner med anon EXECUTE, 76 med tom search_path og 76 med en auth.uid-reference.
- Ingen RLS-tabeller uden policies havde direkte anon/authenticated table grants i den seneste kontrol.
- Ingen offentlige Storage-buckets i den seneste kontrol.
- Disse strukturelle kontroller erstatter ikke semantisk gennemgang af objektadgang.
- Gitleaks-historikscanningen bestod på den tidligere kandidatcommit.

### Gap-analyse
- **Pause:** Kandidaten havde en separat Help-sikkerhedspause, hvor begge faste roller kunne aktivere, og genoptagelse krævede gensidig godkendelse. Det modsiger nu den godkendte regel. Phase A-korrektionen indfører Top/ubestemt-autoritet, fjerner den gamle gensidige genoptagelsessti og opdaterer UI og tests. CI og staging-migration afventer.
- **Galleri:** Den eksisterende asymmetriske model stemmer med den godkendte beslutning. Top styrer adgang til eget galleri; Bund kan ikke åbne Tops galleri.
- **Match/chat:** Connect- og relationsflowet følger den godkendte adskillelse mellem Match og relation. Relationens chat oprettes ved etablering af relationen.
- **Chatinvitation:** `chat_conversations` har fortsat en `status`-kolonne, og `chat-ui.js` indeholder stadig pending/accept/decline-logik. Der var 0 pending-rækker i staging ved seneste kontrol. Der findes ingen særskilte chat-invitation-RPC'er i den aktuelle databaseforespørgsel. Oprydning er ikke udført; der skal først fremlægges et forslag til Kevin.
- **Privat hosting/iPhone:** En privat staging-preview og en reel iPhone-gennemgang er endnu ikke dokumenteret. Browser-CI bruger Chromium; det er ikke en fysisk iPhone-test. Den eksisterende produktionshosting er ikke ændret. Ingen Vercel-projektforbindelse er etableret.
- **Service worker:** Den nuværende service worker håndterer cache/offline, ikke Web Push. Push er Fase D og må ikke blandes ind i Fase A.

### Hvad mangler for at lukke Fase A
1. Grøn CI på den nye Phase A-commit.
2. Migrationen til sikkerhedspause anvendt på det nye staging-projekt og fuld migrationsparitet bekræftet.
3. Gentaget read-only staging-sikkerhedsaudit.
4. Privat staging-hosting/preview etableret uden at røre produktion.
5. Reel iPhone Safari-/hjemmeskærmstest.
6. Samlet testmatrix med tre konti og dokumenterede resultater.
7. ZIP fra præcis samme grønne kandidatcommit.

### Handlinger, der kræver Kevin
- Godkendelse af en separat privat hosting-/preview-forbindelse, hvis den kræver en ny tjeneste eller dashboardopsætning.
- Godkendelse af forslag til fjernelse/forenkling af den gamle chatinvitationstilstand.
- Enhver dashboardhandling eller betaling.

## Fase B–G
Ikke påbegyndt. Ingen senere fase må startes, før Fase A er godkendt.
