// DOMINUS solo preview: entirely client-side; no account, network writes, or persistence.
(() => {
  const profileTab = document.getElementById("tab-profile");
  document.getElementById("openSoloProfile")?.addEventListener("click", () => {
    profileTab?.click();
    document.getElementById("soloProfileDemo")?.scrollIntoView({ behavior: "smooth", block: "start" });
    document.getElementById("soloProfileHandle")?.focus({ preventScroll: true });
  });
  document.getElementById("openSoloRoulette")?.addEventListener("click", () => {
    if (typeof window.dominusShowTab === "function") window.dominusShowTab("roulette");
    document.getElementById("soloRouletteDemo")?.scrollIntoView({ behavior: "smooth", block: "start" });
    document.getElementById("soloRouletteCategory")?.focus({ preventScroll: true });
  });

  const roleLabels = {
    dominant: "Dominant",
    sub: "Sub",
    slave: "Slave",
    switch: "Switch",
    other: "Andet"
  };
  const profileForm = document.getElementById("soloProfileForm");
  const profileStatus = document.getElementById("soloProfileStatus");
  const profilePreview = document.getElementById("soloProfilePreview");
  const profileClear = document.getElementById("soloProfileClear");
  const adultCheck = document.getElementById("soloProfileAdult");
  if (profileForm && profileStatus && profilePreview) {
    let profileDraft = null;
    const setProfileStatus = (message, kind = "") => {
      profileStatus.textContent = message;
      profileStatus.className = "notice" + (kind ? " " + kind : "");
    };
    const make = (tag, cls, value) => {
      const node = document.createElement(tag);
      if (cls) node.className = cls;
      if (value !== undefined) node.textContent = value;
      return node;
    };
    function renderProfile() {
      profilePreview.replaceChildren();
      if (!profileDraft) {
        profilePreview.append(make("p", "muted small", "Din testprofil vises her, når du har udfyldt formularen."));
        return;
      }
      const card = make("article", "solo-profile-card");
      const hero = make("div", "solo-profile-hero");
      const initials = profileDraft.displayName.trim().split(/\\s+/).slice(0,2).map(part => part[0] || "").join("").toUpperCase();
      hero.append(make("div", "solo-profile-monogram", initials || "D"));
      const content = make("div", "solo-profile-content");
      content.append(make("span", "pill", "PRIVAT TESTVISNING"));
      content.append(make("h3", "", profileDraft.displayName));
      content.append(make("p", "solo-profile-handle", "@" + profileDraft.handle));
      content.append(make("p", "solo-profile-role", roleLabels[profileDraft.role] || "Medlem"));
      if (profileDraft.bio) content.append(make("p", "muted", profileDraft.bio));
      content.append(make("p", "small muted", "Kun en lokal forhåndsvisning. Profilen er ikke oprettet på DOMINUS og kan ikke ses af andre."));
      card.append(hero,content);
      profilePreview.append(card);
    }
    profileForm.addEventListener("submit", event => {
      event.preventDefault();
      if (!adultCheck?.checked) {
        setProfileStatus("Bekræft, at du er fyldt 18 år, for at se den voksne demo. Det er kun en egen-erklæring – ikke aldersverifikation.", "error");
        return;
      }
      if (!profileForm.reportValidity()) return;
      profileDraft = {
        handle: document.getElementById("soloProfileHandle").value.trim(),
        displayName: document.getElementById("soloProfileName").value.trim(),
        role: document.getElementById("soloProfileRole").value,
        bio: document.getElementById("soloProfileBio").value.trim()
      };
      setProfileStatus("Din testprofil er klar. Den findes kun i denne sidevisning og er ikke sendt nogen steder.", "success");
      renderProfile();
    });
    profileClear?.addEventListener("click", () => {
      profileDraft = null;
      profileForm.reset();
      renderProfile();
      setProfileStatus("Testprofilen er ryddet.");
    });
    renderProfile();
  }

  const pool = [
  {
    "title": "Det lille initiativ",
    "category": "challenge",
    "description": "Sub planlægger én fælles aktivitet og opstiller præcis to mulige forslag, som begge frit kan afslå.",
    "completion_criteria": "To konkrete forslag med forventet varighed er skrevet ned og præsenteret. Ingen af forslagene er automatisk accepteret.",
    "duration_minutes": 20,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Fokusprøven",
    "category": "challenge",
    "description": "Sub gennemfører en koncentrationsøvelse i ti minutter med notifikationer slået fra.",
    "completion_criteria": "Ti minutters øvelse er gennemført, eller Sub har stoppet tidligere uden negative konsekvenser.",
    "duration_minutes": 10,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Komfortzone",
    "category": "challenge",
    "description": "Sub vælger én lille, frivillig udfordring fra en på forhånd aftalt liste og gennemfører den i eget tempo.",
    "completion_criteria": "Sub har enten gennemført den valgte udfordring eller aktivt valgt at stoppe. Valget om at stoppe tæller som en gyldig afslutning.",
    "duration_minutes": 15,
    "intensity": "low",
    "mode": "hybrid"
  },
  {
    "title": "Modige ord",
    "category": "challenge",
    "description": "Sub formulerer ét ønske og én grænse tydeligt, mundtligt eller skriftligt. Sub bestemmer selv, om indholdet deles.",
    "completion_criteria": "Ét ønske og én grænse er formuleret. Deling og uddybning er frivillig.",
    "duration_minutes": 15,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Tre forsøg",
    "category": "challenge",
    "description": "Sub øver én ufarlig færdighed tre gange og noterer én ting, der ændrede sig mellem første og tredje forsøg.",
    "completion_criteria": "Tre forsøg er gennemført, og én observation er noteret.",
    "duration_minutes": 20,
    "intensity": "low",
    "mode": "hybrid"
  },
  {
    "title": "Bedst af tre",
    "category": "competition",
    "description": "Sub vælger ét lille, ufarligt spil og gennemfører tre runder. Resultatet registreres som point eller sejre.",
    "completion_criteria": "Præcis tre runder er gennemført, og resultatet er registreret.",
    "duration_minutes": 15,
    "intensity": "low",
    "mode": "hybrid"
  },
  {
    "title": "Hukommelsesduel",
    "category": "competition",
    "description": "Sub observerer fem hverdagsgenstande i 20 sekunder. Derefter nævner Sub så mange som muligt uden at se dem.",
    "completion_criteria": "Sub har forsøgt at nævne alle fem genstande, og antallet af huskede genstande er registreret.",
    "duration_minutes": 10,
    "intensity": "low",
    "mode": "in_person"
  },
  {
    "title": "Kreativ på tid",
    "category": "competition",
    "description": "Sub laver en lille tegning, tekst eller collage på ti minutter. Sub vælger selv format og deler kun resultatet, hvis ønsket.",
    "completion_criteria": "Et kreativt udkast er lavet i op til ti minutter. Kvalitet bedømmes ikke; færdiggørelse eller frivilligt stop afslutter opgaven.",
    "duration_minutes": 15,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Mission mulig",
    "category": "competition",
    "description": "Sub gennemfører én lille, ufarlig praktisk mission, som er beskrevet og afgrænset før start.",
    "completion_criteria": "Den beskrevne mission er afsluttet inden for 15 minutter, eller Sub har stoppet og meldt status.",
    "duration_minutes": 15,
    "intensity": "low",
    "mode": "hybrid"
  },
  {
    "title": "Quizzen",
    "category": "competition",
    "description": "Sub besvarer fem på forhånd valgte spørgsmål om et fælles interesseområde. Hvert svar kan gives eller springes over.",
    "completion_criteria": "Fem spørgsmål er forsøgt besvaret, og antal besvarede spørgsmål er registreret. Det er tilladt at springe over.",
    "duration_minutes": 10,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Dagens struktur",
    "category": "discipline",
    "description": "Sub skriver en plan med præcis tre realistiske mål for dagen og deler den med Dominant.",
    "completion_criteria": "Planen indeholder tre konkrete mål, og Sub har delt den.",
    "duration_minutes": 15,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Den fokuserede time",
    "category": "discipline",
    "description": "Sub gennemfører én på forhånd valgt praktisk opgave med fuld opmærksomhed. Opgavens omfang aftales før start; Dominant følger kun op som observatør, hvis det er ønsket.",
    "completion_criteria": "Den aftalte opgave er udført, og Sub har meldt færdig. Hvis opgaven ikke kan afsluttes inden for 20 minutter, stoppes den og omfanget genforhandles.",
    "duration_minutes": 20,
    "intensity": "low",
    "mode": "hybrid"
  },
  {
    "title": "Orden i detaljen",
    "category": "discipline",
    "description": "Sub organiserer ét lille, på forhånd afgrænset område, fx én skuffe eller én hylde.",
    "completion_criteria": "Det valgte område er organiseret, og Sub har taget stilling til alle genstande i området. Maksimal varighed: 20 minutter.",
    "duration_minutes": 20,
    "intensity": "low",
    "mode": "hybrid"
  },
  {
    "title": "Præcision",
    "category": "discipline",
    "description": "Sub gennemfører en på forhånd aftalt sekvens med fem ufarlige trin i den aftalte rækkefølge.",
    "completion_criteria": "Alle fem trin er gennemført i korrekt rækkefølge, eller Sub har stoppet og meldt, hvilket trin der blev nået.",
    "duration_minutes": 10,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Rolig rutine",
    "category": "discipline",
    "description": "Sub gennemfører én selvvalgt, på forhånd aftalt aftenrutine og sender en kort afslutningsbesked.",
    "completion_criteria": "Rutinen er gennemført, og afslutningsbeskeden er sendt. Rutinen må højst vare 15 minutter.",
    "duration_minutes": 15,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Eftertanke",
    "category": "mental",
    "description": "Sub skriver tre linjer om én positiv oplevelse fra relationen. Sub bestemmer selv, om teksten deles.",
    "completion_criteria": "Tre linjer er skrevet. Deling er frivillig, og teksten kan slettes efter eget ønske.",
    "duration_minutes": 10,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Grænser og ønsker",
    "category": "mental",
    "description": "Sub formulerer ét ønske, én grænse og ét spørgsmål om dynamikken. Sub bestemmer selv, hvad der deles.",
    "completion_criteria": "Ét ønske, én grænse og ét spørgsmål er formuleret. Ingen af punkterne skal forhandles eller accepteres med det samme.",
    "duration_minutes": 20,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Nærvær",
    "category": "mental",
    "description": "Sub vælger én rolig fælles aktivitet uden telefoner, fx musik, te eller en kort gåtur. Begge kan vælge en anden aktivitet.",
    "completion_criteria": "Den valgte aktivitet er gennemført i op til 20 minutter, eller afsluttet tidligere efter ønske.",
    "duration_minutes": 20,
    "intensity": "low",
    "mode": "in_person"
  },
  {
    "title": "Tillidsbarometer",
    "category": "mental",
    "description": "Sub giver dagens dynamik en score fra 1 til 5 og nævner én ting, der kunne løfte oplevelsen ét trin.",
    "completion_criteria": "En score og ét muligt forbedringspunkt er noteret. Der kræves ingen bestemt score eller forklaring.",
    "duration_minutes": 10,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Tre refleksioner",
    "category": "mental",
    "description": "Sub besvarer tre korte spørgsmål: Hvad gav tryghed? Hvad var sjovt? Hvad vil Sub justere næste gang?",
    "completion_criteria": "Alle tre spørgsmål er besvaret privat eller delt efter eget valg. Maksimal varighed: 15 minutter.",
    "duration_minutes": 15,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Anerkendelse",
    "category": "reward",
    "description": "Sub skriver eller fortæller tre konkrete ting, som Sub er stolt af. Sub vælger selv, hvad der deles; Dominant lytter og anerkender.",
    "completion_criteria": "Tre konkrete punkter er delt, eller Sub har valgt at holde dem private. Aktiviteten afsluttes efter højst 10 minutter.",
    "duration_minutes": 10,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Dagens privilegium",
    "category": "reward",
    "description": "Sub vælger frit én belønning fra en liste med tre muligheder, som begge allerede har godkendt, og modtager den.",
    "completion_criteria": "Sub har valgt og modtaget én af de tre forhåndsgodkendte belønninger. Ingen valgmulighed må indebære pres eller økonomiske forpligtelser.",
    "duration_minutes": 10,
    "intensity": "low",
    "mode": "hybrid"
  },
  {
    "title": "En lille overraskelse",
    "category": "reward",
    "description": "Sub vælger og gennemfører én lille positiv overraskelse for sig selv inden for et på forhånd aftalt budget på nul kroner.",
    "completion_criteria": "Én overraskelse er valgt og gennemført. Der må ikke opstå køb, gæld eller økonomisk pres.",
    "duration_minutes": 20,
    "intensity": "low",
    "mode": "hybrid"
  },
  {
    "title": "Personlig playlist",
    "category": "reward",
    "description": "Sub sammensætter en playlist med præcis fem numre til en ønsket stemning og deler den, hvis Sub har lyst.",
    "completion_criteria": "Playlisten indeholder fem numre. Deling er frivillig og er ikke et krav for at afslutte opgaven.",
    "duration_minutes": 15,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Sanselig pause",
    "category": "reward",
    "description": "Sub vælger én behagelig, ikke-seksuel pauseaktivitet fra en fælles forhåndsgodkendt liste og modtager pausen.",
    "completion_criteria": "Sub har valgt og gennemført én aktivitet i 15 minutter eller afsluttet tidligere efter eget ønske.",
    "duration_minutes": 15,
    "intensity": "low",
    "mode": "hybrid"
  },
  {
    "title": "En lille tjeneste",
    "category": "service",
    "description": "Sub udfører én praktisk tjeneste for Dominant, som på forhånd er ønsket, afgrænset og godkendt af Sub.",
    "completion_criteria": "Den aftalte tjeneste er udført inden for 15 minutter. Hvis den viser sig større end aftalt, stoppes den og genforhandles.",
    "duration_minutes": 15,
    "intensity": "low",
    "mode": "hybrid"
  },
  {
    "title": "Et hjælpsomt øjeblik",
    "category": "service",
    "description": "Sub vælger én lille praktisk opgave, som Sub frivilligt vil udføre for Dominant, og aftaler omfanget først.",
    "completion_criteria": "Den afgrænsede opgave er udført inden for 10 minutter, eller Sub har meldt fra før start.",
    "duration_minutes": 10,
    "intensity": "low",
    "mode": "hybrid"
  },
  {
    "title": "Omsorg i praksis",
    "category": "service",
    "description": "Sub vælger og forbereder én lille gestus, fx en kop te eller kaffe, som Sub selv har lyst til at tilbyde.",
    "completion_criteria": "Én gestus er forberedt og tilbudt. Modtageren kan frit takke nej, og Sub har ingen pligt til at gentage den.",
    "duration_minutes": 10,
    "intensity": "low",
    "mode": "in_person"
  },
  {
    "title": "Planlæg oplevelsen",
    "category": "service",
    "description": "Sub finder to konkrete forslag til en fælles oplevelse. Hvert forslag skal have en kort beskrivelse, varighed og forventet pris.",
    "completion_criteria": "To forslag med beskrivelse, varighed og pris er skrevet ned. Ingen booking eller betaling foretages.",
    "duration_minutes": 20,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Taknemmelighed",
    "category": "service",
    "description": "Sub skriver tre konkrete ting, Sub værdsætter ved relationen, og deler dem kun, hvis Sub ønsker det.",
    "completion_criteria": "Tre punkter er skrevet. Deling er frivillig; opgaven kan afsluttes privat.",
    "duration_minutes": 10,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Hemmelig detalje",
    "category": "surprise",
    "description": "Sub forbereder én lille, ufarlig detalje til næste møde, fx en seddel eller en playliste, uden at afsløre indholdet.",
    "completion_criteria": "Én detalje er forberedt, og Sub har oplyst den forventede forberedelsestid. Ingen udgift er nødvendig.",
    "duration_minutes": 15,
    "intensity": "low",
    "mode": "hybrid"
  },
  {
    "title": "Mini-eventyr",
    "category": "surprise",
    "description": "Sub foreslår én kort gåtur eller hjemmeaktivitet med to mulige ruter eller temaer.",
    "completion_criteria": "To konkrete muligheder er beskrevet med forventet varighed. Aktiviteten gennemføres kun, hvis begge vælger den.",
    "duration_minutes": 20,
    "intensity": "low",
    "mode": "in_person"
  },
  {
    "title": "Overraskelsesmoment",
    "category": "surprise",
    "description": "Sub finder på én lille positiv overraskelse til Dominant inden for de fælles aftaler og uden køb eller økonomisk pres.",
    "completion_criteria": "Én overraskelse er forberedt og tilbudt. Modtageren kan frit takke nej.",
    "duration_minutes": 20,
    "intensity": "low",
    "mode": "hybrid"
  },
  {
    "title": "Uventet spørgsmål",
    "category": "surprise",
    "description": "Sub stiller ét åbent spørgsmål, som kan starte en ny samtale. Begge må springe over eller svare senere.",
    "completion_criteria": "Ét spørgsmål er stillet. Et svar er frivilligt og er ikke en betingelse for at afslutte aktiviteten.",
    "duration_minutes": 10,
    "intensity": "low",
    "mode": "remote"
  },
  {
    "title": "Vælg en stemning",
    "category": "surprise",
    "description": "Sub vælger én af tre fælles stemninger: rolig, legende eller fokuseret, og beskriver én aktivitet, der passer til valget.",
    "completion_criteria": "Én stemning og én konkret aktivitet er valgt. Valget forpligter ikke den anden deltager.",
    "duration_minutes": 10,
    "intensity": "low",
    "mode": "remote"
  }
];
  const categoryNames = {
    discipline: "Disciplin",
    reward: "Belønning",
    challenge: "Udfordring",
    service: "Service",
    mental: "Mental",
    competition: "Konkurrence",
    surprise: "Overraskelse"
  };
  const categorySelect = document.getElementById("soloRouletteCategory");
  const contextSelect = document.getElementById("soloRouletteContext");
  const spinButton = document.getElementById("soloRouletteSpin");
  const status = document.getElementById("soloRouletteStatus");
  const result = document.getElementById("soloRouletteResult");
  if (!categorySelect || !contextSelect || !status || !result) return;

  let currentActivity = null;
  let previousTitle = "";
  let state = "idle";
  const setStatus = (message, kind = "") => {
    status.textContent = message;
    status.className = "notice" + (kind ? " " + kind : "");
  };
  const make = (tag, cls, value) => {
    const node = document.createElement(tag);
    if (cls) node.className = cls;
    if (value !== undefined) node.textContent = value;
    return node;
  };
  function renderActivity() {
    result.replaceChildren();
    if (!currentActivity) {
      result.append(make("p", "muted small", "Vælg en kategori og spin for at trække en aktivitet."));
      return;
    }
    const card = make("article", "solo-activity-card");
    card.append(make("span", "pill", categoryNames[currentActivity.category].toUpperCase() + " · SOLO DEMO"));
    card.append(make("h2", "", currentActivity.title));
    card.append(make("p", "", currentActivity.description));
    card.append(make("div", "notice", "Afslutningskriterium: " + currentActivity.completion_criteria));
    card.append(make("p", "small muted", "Ca. " + currentActivity.duration_minutes + " min · " + (currentActivity.intensity === "low" ? "Lav intensitet" : "Moderat intensitet") + " · " + (currentActivity.mode === "in_person" ? "Fysisk" : currentActivity.mode === "remote" ? "Online" : "Online eller fysisk")));
    if (state === "revealed") {
      const actions = make("div", "solo-actions");
      const accept = make("button", "", "Acceptér i demo");
      const decline = make("button", "secondary", "Afslå");
      accept.type = decline.type = "button";
      accept.addEventListener("click", () => {
        state = "accepted";
        setStatus("Du har accepteret aktiviteten i demoen. I den rigtige Roulette kræves den anden deltagers separate accept.", "success");
        renderActivity();
      });
      decline.addEventListener("click", () => {
        state = "declined";
        setStatus("Du har afslået aktiviteten. Et nej er altid en gyldig afslutning – ingen konsekvens.", "success");
        renderActivity();
      });
      actions.append(accept, decline);
      card.append(actions);
    } else if (state === "accepted") {
      card.append(make("div", "notice", "Demoaktivitet accepteret – intet er startet eller sendt til en anden person."));
      const actions = make("div", "solo-actions");
      const complete = make("button", "", "Markér som gennemført");
      const stop = make("button", "secondary", "Stop aktivitet");
      complete.type = stop.type = "button";
      complete.addEventListener("click", () => {
        state = "completed";
        setStatus("Demoaktiviteten er markeret som gennemført.", "success");
        renderActivity();
      });
      stop.addEventListener("click", () => {
        state = "stopped";
        setStatus("Demoaktiviteten er stoppet. Stop er altid tilladt.", "success");
        renderActivity();
      });
      actions.append(complete, stop);
      card.append(actions);
    } else {
      const note = state === "declined" ? "Afslået i demoen." : state === "stopped" ? "Stoppet i demoen." : "Markeret som gennemført i demoen.";
      card.append(make("p", "small muted", note));
      const again = make("button", "", "Spin igen");
      again.type = "button";
      again.addEventListener("click", spin);
      card.append(again);
    }
    result.append(card);
  }
  function spin() {
    const category = categorySelect.value;
    const context = contextSelect.value;
    const choices = pool.filter(item => item.category === category && (item.mode === context || item.mode === "hybrid"));
    if (!choices.length) {
      currentActivity = null;
      state = "idle";
      renderActivity();
      return setStatus("Der er ingen aktiviteter i denne kategori og kontekst endnu.", "error");
    }
    let next = choices.filter(item => item.title !== previousTitle);
    if (!next.length) next = choices;
    const wheel = document.getElementById("wheel");
    if (wheel) { wheel.classList.remove("spinning"); void wheel.offsetWidth; wheel.classList.add("spinning"); }
    currentActivity = next[Math.floor(Math.random() * next.length)];
    previousTitle = currentActivity.title;
    state = "revealed";
    setStatus("Resultatet er trukket. Læs aktiviteten, og vælg selv accept eller afslag.", "success");
    renderActivity();
  }
  spinButton?.addEventListener("click", spin);
  const soloWheel = document.getElementById("soloRouletteWheel");
  soloWheel?.addEventListener("click", spin);
  soloWheel?.addEventListener("keydown", event => {
    if (event.key === "Enter" || event.key === " ") {
      event.preventDefault();
      spin();
    }
  });
  renderActivity();
  setStatus("Solo-demoen er klar. Den bruger den kuraterede aktivitetsliste, men opretter ingen rigtig runde.");
})();
