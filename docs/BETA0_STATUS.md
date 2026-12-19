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
- Arbejdet foregår på kandidatgrenen og det nye staging-projekt.
- Én fase ad gangen. Fase A skal være afsluttet og privat preview tilgængeligt, før UX-fasen må begynde.
- UX-fasen er afgrænset og time-boxed; designspecifikation forelægges Kevin til godkendelse før implementering.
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

## Faseplan og rækkefølge
- **A – Eksisterende kerne (først):** kandidatens sikkerhed, migrationsparitet, privat hosting/preview, iPhone-adgang og testmatrix med tre konti. Ingen UX-ombygning oven på en uafklaret kandidat.
- **Tidlig Kevin-test:** Når det private preview er tilgængeligt og Fase A's adgangs-/sikkerhedsgates er bestået, får Kevin adgang til at afprøve den eksisterende kandidat på iPhone og give tidlig feedback. Dette er en afgrænset feedbackrunde, ikke en godkendelse af senere UX-ændringer.
- **UX – afgrænset fase efter tidlig test:** Først udarbejdes en designspecifikation på højst én side til Kevins godkendelse. Referencen er Connect-udkastet: stort profilbillede; små runde handlinger (fortryd, spring over, rollevalg, like, besked); segmentskift mellem Alle og Vil være din slave; bundmenu med kun Chat, Connect og Profil. Ingen nye produktfunktioner og ingen ændring af adgangsregler. Roller og rettigheder styrer visningen; databasen håndhæver fortsat autorisationen.
- UX-implementeringen omfatter kun de aftalte skærme: Connect, matchoversigt, chat, profil og kontrolrum. Mobile-first: iPhone safe-area, `100dvh`, touch-mål mindst 44 px, tydelige `aria-label`-værdier, `prefers-reduced-motion`, swipe med knapper som fallback, afrundet afstand (ca.) uden præcis geolokation. PWA: appikon, standalone/fullscreen-oplevelse og service worker, der håndterer nye versioner.
- Browsertests skal bruge stabile `data-testid`-markører eller tilsvarende, ikke synlig tekst/layout. Eksisterende tests må ikke svækkes eller fjernes for at få ændringer til at bestå.
- Før Kevin ser UX-resultatet: regression af alle berørte funktioner med to syntetiske brugere og én moderator; før/efter-skærmbilleder for Connect, matchoversigt, chat, profil og kontrolrum; ZIP genereret fra præcis det testede commit.
- **B – Opgavegodkendelse:** foreslået, accepteret, indsendt, revision, godkendt; privat historik og sikre afvisninger.
- **C – Dagligt spørgsmål:** først manuel version, derefter automatisk bedømmelse ved indsendt svar.
- **D – Teknisk prøve:** Supabase Free-grænser, pg_cron/pg_net, Edge Function, iPhone Web Push og service worker. Fallback ved upålidelig push er påmindelser i appen og e-mail; stop og spørg Kevin, om funktionerne fortsat giver mening.
- **E – Rutiner:** Husk mig, godmorgen/godnat og automatiske daglige spørgsmål på bevist infrastruktur.
- **F – Invitationer:** sikker tokenbaseret invitation; specifikation forelægges Kevin før implementering.
- **G – Regression og overlevering:** samlet iPhone-/browser-test, rapport og ZIP fra samme grønne commit.

Hver fase har højst én sides kravspecifikation. Alle funktioner kræver databasehåndhævede rettigheder, positive og negative pgTAP-tests, to-bruger-browsertests og regression af berørte funktioner.

## Fase A – status

### Kandidat og CI
- Repository: `t2kynm7zh9-beep/dominus`.
- PR #22: Draft, åben, ikke flettet; base `staging`.
- Branch: `release-candidate/staging-clean-2026-12-13`.
- Kandidatbranchens aktuelle head ved denne opdatering: `ce3d911e8371659a850e8728fcfd43a7be928609`.
- Seneste ændring er dokumentation; seneste kendte fuldt grønne kode-/CI-kandidat er fortsat `9ef8e4d1973eecf39460566b518129c6b7fbaf42`. Den aktuelle dokumentationscommit må ikke forveksles med en ny fuld browser-/database-regression.
- Databasejobbet gennemførte pgTAP, generated-bootstrap-kontrol og browserprøver for galleriisolering (to brugere), opgaveforløb (to brugere) samt Connect discovery/swipe/rolleinteresse (tre browserkonti).
- CI pakker nu den nøjagtige push-commit som ZIP-artifact til uafhængig gennemgang.
- Moderatorflow har database-/pgTAP-dækning, men der er endnu ikke en særskilt moderator-browsertest.
- Den read-only staging-audit afspejler allowlisten på 74 RPC'er og bestod særskilt.

### Pausekorrektion
- Kandidaten håndhæver nu, at kun Top kan aktivere/genoptage sikkerhedspausen, eller begge deltagere hvis begge roller er ubestemte.
- Fast rolle som Bund kan hverken aktivere eller genoptage. UI-teksten og knapperne følger samme regel.
- Database- og browserprøverne tester både tilladte og afviste handlinger.
- De gamle gensidige genoptagelses-RPC'er og kolonnen `safety_pause_resume_requested_by` er fraværende i det nye staging-projekt.
- Bunds blokering, rapportering, samtykketrækning, afslag og relationsafslutning er fortsat særskilte sikkerhedsudgange; de må ikke afhænge af pauseadgang.

### Nyt staging-projekt og migrationer
- Project ref: `qrsclfgxynyvehsvyqtz`, Free-plan, aktivt.
- 42 offentlige tabeller.
- Kandidatgrenen har 175 migrationsfiler; staging-ledger har 175 rækker.
- Migrationernes navne matcher, når versionspræfikset ignoreres. **Der er dog én reel versionsforskel:** staging-ledger registrerer `enforce_top_governed_help_safety_pause` som version `20261218234723`, mens kandidatfilen hedder `20261219100000_enforce_top_governed_help_safety_pause.sql`. Skemaet og pausefunktionerne er allerede i den korrigerede tilstand, men versionshistorikken er ikke identisk. Dette må ikke skjules ved at omskrive historik; det skal afklares før Fase A kan erklæres helt lukket.
- Ingen ændringer i det gamle staging-projekt eller produktion.

### Sikkerhedsaudit på staging
- Read-only audit: `audit_pass=true`.
- 74 authenticated-callable SECURITY DEFINER-funktioner; 74 på allowlisten; 0 allowlistafvigelser.
- 0 af de 74 kan kaldes af anon; 0 har offentlig EXECUTE; alle 74 har tom `search_path` og `auth.uid`-reference.
- 0 offentlige Storage-buckets.
- 0 RLS-tabeller uden policies havde direkte browserrolle-grants.
- 42 public-tabeller.
- Supabase Security Advisor viser fortsat 74 advarsler om authenticated-callable SECURITY DEFINER-funktioner. De er tilsigtede, allowlistede RPC'er, men advarslerne forsvinder ikke af den grund; strukturel allowlisting erstatter ikke semantisk kontrol af hver funktions objektadgang.
- Gitleaks-historikscanningen bestod på den seneste fuldt testede kodecommit. Det betyder, at Gitleaks ikke fandt genkendelige lækkede credentials i den tilgængelige Git-historik – ikke et matematisk bevis på, at ingen hemmelighed nogensinde har eksisteret.

### Produkt-gap og uafklarede rester
- **Galleri:** Den asymmetriske model stemmer med beslutningen. Top styrer adgangen til Tops galleri; Bund kan ikke åbne det.
- **Match/chat:** Connect-flowet adskiller Match fra relation. Chat oprettes automatisk, når relationen etableres.
- **Chatinvitation:** Den gamle invitationstilstand findes stadig i `chat-ui.js` og `chat_conversations`: UI kan vise/udsende pending-invitationer og acceptere, afslå eller trække dem tilbage. Tabellen har `requester_id`, `recipient_id`, `status`, tidsstempler og `relationship_id`. Der var 0 rækker i staging. Oprydning er ikke udført. Forslag: fjern invitationstekster, knapper og pending/declined/withdraw UI-flow; behold relationens chat og dens aktive/lukkede livscyklus. Behold databasekolonner, constraints og historiske migrationer indtil en særskilt afhængighedsanalyse viser, hvad der sikkert kan fjernes. Kræver Kevins godkendelse.
- **Moderator:** Moderation har databaseprøver, men mangler særskilt browserprøve med en tredje moderatoridentitet.
- **Staging-data:** Det nye staging-projekt er tomt: 0 auth-brugere, profiler, relationer, rapporter og Storage-objekter. CI bruger syntetiske fixtures; der er endnu ikke gennemført en live stagingtest med to testkonti og moderator.
- **Privat hosting:** Et separat Vercel Hobby-projekt `dominus-beta0-preview` er oprettet (`prj_bbGHxJjMZgno9doO5ydrjmmbF0fU`). Vercel Authentication er aktiveret for **All Deployments**. Projektet har ingen Git-forbindelse, ingen domæner, ingen miljøvariabler og ingen deployment. Derfor er der ingen automatiske branch-/main-deployments eller produktionsudgivelser. Selve kandidatdeploymenten afventer fortsat bekræftelse på, at offentlig kontooprettelse er deaktiveret i Supabase Auth, samt afsluttet CI på noindex-kandidaten. Netlify-produktion og `main` er urørte.
- **iPhone/PWA:** Manifestet har `display: standalone`, Apple touch icon og appmetadata; service worker understøtter cache/offline. Der er ikke Web Push-understøttelse endnu (det hører til Fase D). Reel Safari-/hjemmeskærmstest på iPhone er ikke udført.
- **Intelligence:** Fortsat slukket; CI kontrollerer funktionen.

### Hvad mangler for at lukke Fase A
1. Afklare den ene forskel i migrationsversion uden at omskrive eller fabrikere historik.
2. Etablere privat preview/hosting for kandidaten uden at berøre produktion.
3. Oprette/klargøre de tre syntetiske stagingidentiteter (to testbrugere og moderator) og gennemføre live stagingmatrix.
4. Gennemføre fysisk iPhone Safari-/hjemmeskærmstest.
5. Gennemføre en særskilt moderator-browsertest og samle den endelige Fase A-matrix.

### Privat Vercel-preview – deployment oprettet, adgangskontrol skal verificeres
- Teamplan: Hobby (gratis). Ingen opgradering, betalt domæne eller tilkøb.
- Projekt: `dominus-beta0-preview`; ID `prj_bbGHxJjMZgno9doO5ydrjmmbF0fU`.
- Adgang: Vercel Authentication `enabled=true`, scope `all` (alle deployment-URL'er).
- Projektet er oprettet uden Git-repository-link. Ingen automatiske deployments er konfigureret.
- En manuel staging-target deployment findes: `dpl_7PH6ShdqqsearE3GLKWNh2T1gV4Y`, status `READY`, `live=false`. Preview-URL: `https://dominus-beta0-preview-8yl5xjv4v-t2kynm7zh9-beep.vercel.app`.
- Der er ingen produktionshemmeligheder kopieret. HTTP-status 200 og `READY` dokumenterer deployment, men ikke at SSO-login/adgangsvæggen fungerer for en almindelig bruger. Den kontrol skal udføres før iPhone-test.
- Kandidatens `index.html` indeholder `noindex, nofollow, noarchive`, og `vercel.json` sender `X-Robots-Tag: noindex, nofollow, noarchive`.
- Sletning: Vercel Dashboard → projektet `dominus-beta0-preview` → Settings → General → Delete Project → gennemgå og bekræft. Direkte sektion: https://vercel.com/d?to=%2Ft2kynm7zh9-beep%2Fdominus-beta0-preview%2Fsettings%2Fgeneral%23delete-project&title=Review+in+Vercel. Sletning kræver ejerens bekræftelse i Vercel.
- Når Beta 0 er afsluttet, slettes projektet kun efter Kevins udtrykkelige anmodning.

### ZIP til uafhængig gennemgang
- Candidate source ZIP er genereret af GitHub Actions på push-commit `9ef8e4d1973eecf39460566b518129c6b7fbaf42`, efter begge workflows bestod. Artifact ID `17304465463`, workflow run `50473073824`; artifact-run `head_sha` er præcis `9ef8e4d1973eecf39460566b518129c6b7fbaf42`.
- GitHub-artifactens SHA-256 er `5a2c05466ddf39961f1f098e4749cf2803ccf2ddbff5502276dea9e6af8519ce`. Artifact-wrapperen indeholder kandidatens `git archive`-ZIP; den indre ZIP er udtrukket og indeholder 303 filer. Dens SHA-256 er `7e8a28b9db41e588c72110c158154a721d53fef3906fcc752fa233f21758d271`. Workflow-kilden bruger `git archive "$GITHUB_SHA"`, og workflow-runens `head_sha` matcher præcist 9ef8e4d.
- Artifact retention: 7 dage fra 19. december 2026.

### Handlinger, der kræver Kevin
- Godkendelse af privat preview/hostingopsætning, hvis det kræver dashboard- eller kontoændringer.
- Godkendelse af chatinvitation-oprydning efter ovenstående forslag.
- Godkendelse af enhver dashboardhandling, betaling eller ændring, der overskrider Free-grænser.

## Fase B–G
Ikke påbegyndt. Ingen senere fase må startes, før Fase A er godkendt.


## Preview-sikkerhedsopdatering — 19. december 2026

- Kevin har godkendt en afgrænset noindex-ændring på kandidatgrenen.
- `index.html` har meta robots `noindex, nofollow, noarchive`.
- `vercel.json` tilføjer HTTP-headeren `X-Robots-Tag: noindex, nofollow, noarchive` for alle stier.
- Ændringen er alene en preview-/indekseringsbeskyttelse; ingen Connect-, relation-, chat-, Roulette- eller databasefunktioner er ændret i denne ændring.
- Kandidatcommit for Vercel-headeren: `318072eb15acca742d92170f95591ebdcc1330e4` (den tilhørende HTML-ændring ligger tidligere på samme kandidatgren).
- På seneste kontrol var frontend-syntaks, Intelligence-typekontrol og secret-history-scan bestået; databasejobbet kørte fortsat, herunder lokal Supabase, pgTAP og browserprøver.
- Kevin har bekræftet, at `Allow new users to sign up` er slået fra i det nye Supabase-stagingprojekt.
- En staging-target deployment er oprettet og står som `READY`; SSO-adgang er endnu ikke dokumenteret browserverificeret.
- Vercel Authentication er aktiveret for alle deployments. Projektet har ingen Git-forbindelse og ingen automatiske deployments.
