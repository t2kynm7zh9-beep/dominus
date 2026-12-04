(() => {
  const client = window.dominusSupabase;
  const status = document.getElementById("connectStatus");
  const profilesHost = document.getElementById("profiles");
  const matchesHost = document.getElementById("matches");
  const search = document.getElementById("connectSearch");
  if (!status || !profilesHost || !matchesHost) return;

  let user = null, profiles = [], liked = new Set(), busy = false, reportTarget = null;
  const node = (tag, cls, value) => {
    const item = document.createElement(tag);
    if (cls) item.className = cls;
    if (value !== undefined) item.textContent = value;
    return item;
  };
  const button = (label, cls, fn) => {
    const item = node("button", cls, label);
    item.type = "button";
    item.addEventListener("click", fn);
    return item;
  };
  const say = (message, kind = "") => {
    status.textContent = message;
    status.className = "notice" + (kind ? " " + kind : "");
  };
  const roleName = role => ({dominant:"Dominant",sub:"Sub",slave:"Slave",switch:"Switch",other:"Andet"}[role] || "Andet");
  const cardMessage = (host, message) => host.append(node("div","card muted",message));

  async function refresh() {
    profilesHost.replaceChildren();
    matchesHost.replaceChildren();
    if (!client) {
      say("Supabase-forbindelsen mangler. CONNECT er lukket.", "error");
      cardMessage(profilesHost,"Forbindelsen er ikke tilgængelig.");
      return;
    }
    const {data: sessionData,error: sessionError} = await client.auth.getSession();
    if (sessionError) {
      say("Loginstatus kunne ikke kontrolleres.", "error");
      return;
    }
    user = sessionData.session?.user || null;
    if (!user) {
      say("Log ind under Profil for at bruge CONNECT.");
      cardMessage(profilesHost,"Log ind for at se profiler.");
      cardMessage(matchesHost,"Log ind for at se matches.");
      return;
    }

    say("Kontrollerer aldersverifikation og samtykke…");
    const {data: eligible,error: eligibilityError} = await client.rpc("can_create_own_profile");
    if (eligibilityError || eligible !== true) {
      say("CONNECT er låst. Offentlig adgang kræver uafhængig aldersverifikation og aktivt samtykke. En 18+-erklæring er ikke tilstrækkelig.");
      cardMessage(profilesHost,"Profiler vises først, når din konto er aldersverificeret og har givet det nødvendige samtykke.");
      cardMessage(matchesHost,"Matches vises, når din konto opfylder sikkerhedskravene.");
      return;
    }

    say("Henter godkendte profiler og matches…");
    const [p,l,m] = await Promise.all([
      client.from("profiles").select("id,handle,display_name,role,city,bio,created_at").neq("id",user.id).eq("is_visible",true).order("created_at",{ascending:false}).limit(100),
      client.from("likes").select("recipient_id").eq("sender_id",user.id),
      client.from("matches").select("match_user_id,matched_at,handle,display_name,role,city,bio").order("matched_at",{ascending:false}).limit(100)
    ]);
    const err = p.error || l.error || m.error;
    if (err) {
      say("CONNECT kunne ikke hente data. Adgangen er lukket, indtil fejlen er løst.", "error");
      cardMessage(profilesHost,"Profiler kunne ikke indlæses.");
      cardMessage(matchesHost,"Matches kunne ikke indlæses.");
      return;
    }
    profiles = p.data || [];
    liked = new Set((l.data || []).map(x => x.recipient_id));
    renderProfiles();
    renderMatches(m.data || []);
    say("CONNECT er klar. Et like er kun et udtryk for interesse.");
  }

  function renderProfiles() {
    profilesHost.replaceChildren();
    const term = (search?.value || "").trim().toLocaleLowerCase("da");
    const rows = profiles.filter(p => [p.handle,p.display_name,p.role,p.city,p.bio].filter(Boolean).join(" ").toLocaleLowerCase("da").includes(term));
    if (!rows.length) {
      cardMessage(profilesHost, profiles.length ? "Ingen profiler matcher din søgning." : "Der er endnu ingen profiler, som er synlige for dig.");
      return;
    }
    for (const p of rows) {
      const card = node("article","card");
      card.append(node("h3","",p.display_name || p.handle));
      card.append(node("div","small muted","@" + p.handle + " · " + roleName(p.role) + (p.city ? " · " + p.city : "")));
      if (p.bio) card.append(node("p","muted",p.bio));
      const actions = node("div","row");
      const like = button(liked.has(p.id) ? "Interesse sendt" : "♡ Vis interesse",liked.has(p.id) ? "secondary" : "",() => sendLike(p.id));
      like.disabled = liked.has(p.id) || busy;
      actions.append(like,button("Bloker","secondary",() => blockUser(p.id)),button("Rapportér","secondary",() => reportUser(p.id)));
      card.append(actions);
      profilesHost.append(card);
    }
  }

  function renderMatches(rows) {
    matchesHost.replaceChildren();
    if (!rows.length) {
      cardMessage(matchesHost,"Dine gensidige likes vises her, når begge har vist interesse.");
      return;
    }
    for (const m of rows) {
      const card = node("article","card");
      card.append(node("h3","",m.display_name || m.handle));
      card.append(node("div","small muted","@" + m.handle + " · " + roleName(m.role) + (m.city ? " · " + m.city : "")));
      if (m.bio) card.append(node("p","muted",m.bio));
      card.append(node("p","notice","I har vist gensidig interesse. Et match er ikke samtykke til chat eller aktiviteter."));
      card.append(button("Bloker","secondary",() => blockUser(m.match_user_id)));
      matchesHost.append(card);
    }
  }

  async function sendLike(id) {
    if (!user || busy || liked.has(id)) return;
    busy = true;
    const {error} = await client.from("likes").insert({sender_id:user.id,recipient_id:id});
    busy = false;
    if (error) {
      say(error.code === "23505" ? "Du har allerede vist interesse." : "Interessen kunne ikke sendes.",error.code === "23505" ? "" : "error");
      return;
    }
    liked.add(id);
    renderProfiles();
    say("Interessen er registreret. Et match opstår kun, hvis den anden også viser interesse.","success");
    await refresh();
  }

  async function blockUser(id) {
    if (!user || busy || !window.confirm("Blokér profilen? I skjules for hinanden, og eventuelle matches forsvinder.")) return;
    busy = true;
    const {error} = await client.from("blocks").insert({blocker_id:user.id,blocked_id:id});
    busy = false;
    if (error && error.code !== "23505") {
      say("Profilen kunne ikke blokeres.","error");
      return;
    }
    say("Profilen er blokeret.","success");
    await refresh();
  }

  async function reportUser(id) {
    if (!user || busy) return;
    const category = window.prompt("Vælg rapportkategori: fake_profile, harassment, underage_concern, non_consensual_content, spam eller other","other");
    const allowed = ["fake_profile","harassment","underage_concern","non_consensual_content","spam","other"];
    if (!category || !allowed.includes(category)) {
      say("Rapportering blev annulleret. Brug en af de viste kategorier.");
      return;
    }
    const details = window.prompt("Beskriv kort problemet (valgfrit, maks. 3.000 tegn):","") || "";
    if (details.length > 3000) {
      say("Beskrivelsen må højst være 3.000 tegn.","error");
      return;
    }
    busy = true;
    const {error} = await client.from("reports").insert({reporter_id:user.id,reported_user_id:id,category,details:details.trim() || null});
    busy = false;
    if (error) say("Rapporten kunne ikke sendes.","error");
    else say("Tak. Din rapport er sendt til gennemgang.","success");
  }

  search?.addEventListener("input",renderProfiles);
  client?.auth.onAuthStateChange((_event,session) => {
    user = session?.user || null;
    window.setTimeout(refresh,0);
  });
  refresh();
})();
