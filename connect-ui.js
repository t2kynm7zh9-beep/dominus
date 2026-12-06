(() => {
  const client = window.dominusSupabase;
  const status = document.getElementById("connectStatus");
  const profilesHost = document.getElementById("profiles");
  const matchesHost = document.getElementById("matches");
  const search = document.getElementById("connectSearch");
  const roleFilter = document.getElementById("connectRoleFilter");
  const cityFilter = document.getElementById("connectCityFilter");
  const sortFilter = document.getElementById("connectSort");
  const hideLikedFilter = document.getElementById("connectHideLiked");
  const resultsCount = document.getElementById("connectResultsCount");
  const reportDialog = document.getElementById("reportDialog");
  const reportForm = document.getElementById("reportForm");
  const reportCategory = document.getElementById("reportCategory");
  const reportDetails = document.getElementById("reportDetails");
  const reportCancel = document.getElementById("reportCancel");
  const saveProfileBtn = document.getElementById("saveProfileBtn");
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
      say("Opret en konto eller log ind øverst på CONNECT for at bruge funktionerne.");
      cardMessage(profilesHost,"Log ind for at se profiler.");
      cardMessage(matchesHost,"Log ind for at se matches.");
      return;
    }

    say("Kontrollerer aldersverifikation…");
    const {data: eligible,error: eligibilityError} = await client.rpc("can_submit_profile_consent");
    if (eligibilityError || eligible !== true) {
      say("CONNECT er låst. Adgang til CONNECT kræver uafhængig aldersverifikation. Offentlig profilvisning kræver desuden profilens ejers aktive samtykke. En 18+-erklæring er ikke tilstrækkelig.");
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
    const role = roleFilter?.value || "";
    const city = (cityFilter?.value || "").trim().toLocaleLowerCase("da");
    let rows = profiles.filter(p => {
      const haystack = [p.handle,p.display_name,p.role,p.city,p.bio].filter(Boolean).join(" ").toLocaleLowerCase("da");
      return (!term || haystack.includes(term))
        && (!role || p.role === role)
        && (!city || (p.city || "").toLocaleLowerCase("da").includes(city))
        && (!hideLikedFilter?.checked || !liked.has(p.id));
    });
    if (sortFilter?.value === "name") {
      rows.sort((a,b) => (a.display_name || a.handle || "").localeCompare(b.display_name || b.handle || "", "da"));
    } else {
      rows.sort((a,b) => new Date(b.created_at || 0) - new Date(a.created_at || 0));
    }
    if (resultsCount) resultsCount.textContent = rows.length + (rows.length === 1 ? " profil" : " profiler") + " matcher dine filtre.";
    if (!rows.length) {
      cardMessage(profilesHost, profiles.length ? "Ingen profiler matcher dine filtre." : "Der er endnu ingen profiler, som er synlige for dig.");
      return;
    }
    // One prominent discovery card at a time: profile first, actions at the bottom.
    let index = 0;
    const renderCurrent = () => {
      profilesHost.replaceChildren();
      const p = rows[index];
      if (!p) {
        cardMessage(profilesHost,"Du har set alle profiler i dette udvalg. Justér filtrene for at se flere.");
        return;
      }
      const card = node("article","discover-profile-card");
      const hero = node("div","discover-profile-hero");
      const initials = (p.display_name || p.handle || "D").trim().split(/\\s+/).slice(0,2).map(part=>part[0] || "").join("").toUpperCase();
      const portrait = node("div","discover-profile-monogram",initials);
      hero.append(portrait);
      const roleTag = node("span","discover-profile-role",roleName(p.role));
      hero.append(roleTag);
      const body = node("div","discover-profile-body");
      const identity = node("div","discover-profile-title");
      identity.append(node("h2","",p.display_name || p.handle));
      identity.append(node("span","discover-profile-handle","@" + p.handle + (p.city ? " · " + p.city : "")));
      body.append(identity);
      if (p.bio) body.append(node("p","discover-profile-bio",p.bio));
      const meta = node("div","discover-profile-meta","Profil " + (index + 1) + " af " + rows.length);
      body.append(meta);
      const actions = node("div","discover-profile-actions");
      const pass = button("×","discover-action discover-action-pass",()=>{index++;renderCurrent();});
      pass.setAttribute("aria-label","Vis ikke interesse");
      pass.title="Videre";
      const like = button(liked.has(p.id) ? "✓" : "♡","discover-action discover-action-like",()=>sendLike(p.id));
      like.setAttribute("aria-label",liked.has(p.id)?"Interesse allerede sendt":"Vis interesse");
      like.title=liked.has(p.id)?"Interesse sendt":"Vis interesse";
      like.disabled=liked.has(p.id)||busy;
      const connect = button("↗","discover-action discover-action-connect",()=>sendConnectInvitation(p.id));
      connect.setAttribute("aria-label","Send Connect-anmodning");
      connect.title="Connect";
      actions.append(pass,like,connect);
      const safety = node("details","discover-profile-safety");
      safety.append(node("summary","","Sikkerhed og rapportering"));
      const safetyActions=node("div","discover-profile-safety-actions");
      safetyActions.append(button("Bloker","secondary",()=>blockUser(p.id)),button("Rapportér","secondary",()=>reportUser(p.id)));
      safety.append(safetyActions);
      card.append(hero,body,actions,safety);
      profilesHost.append(card);
    };
    renderCurrent();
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

  async function sendConnectInvitation(id) {
    if (!user || busy) return;
    if (!window.confirm("Send en Connect-anmodning til denne profil? Personen skal selv acceptere, før en relation bliver aktiv.")) return;
    busy = true;
    const {error} = await client.from("relationships").insert({initiator_id:user.id,invitee_id:id});
    busy = false;
    if (error) {
      say(error.code === "23505" ? "Der findes allerede en afventende eller aktiv relation til profilen." : "Connect-anmodningen kunne ikke sendes. Kontrollér aldersverifikation og profilens synlighed.", "error");
      return;
    }
    say("Connect-anmodningen er sendt. Der opstår først en relation, hvis den anden person accepterer.", "success");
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

  function reportUser(id) {
    if (!user || busy || !reportDialog?.showModal) {
      say("Rapportering er ikke tilgængelig i denne browser.","error");
      return;
    }
    reportTarget = id;
    reportForm.reset();
    reportDialog.showModal();
  }

  reportCancel?.addEventListener("click", () => reportDialog.close());
  reportForm?.addEventListener("submit", async event => {
    event.preventDefault();
    if (!user || !reportTarget || busy || !reportForm.reportValidity()) return;
    const details = reportDetails.value.trim();
    busy = true;
    const {error} = await client.from("reports").insert({
      reporter_id:user.id,
      reported_user_id:reportTarget,
      category:reportCategory.value,
      details:details || null
    });
    busy = false;
    if (error) {
      say("Rapporten kunne ikke sendes.","error");
      return;
    }
    reportDialog.close();
    reportTarget = null;
    say("Tak. Din rapport er sendt til gennemgang.","success");
  });

  search?.addEventListener("input",renderProfiles);
  roleFilter?.addEventListener("change",renderProfiles);
  cityFilter?.addEventListener("input",renderProfiles);
  sortFilter?.addEventListener("change",renderProfiles);
  hideLikedFilter?.addEventListener("change",renderProfiles);
  client?.auth.onAuthStateChange((_event,session) => {
    user = session?.user || null;
    window.setTimeout(() => { refresh(); setupProfileEditor(); },0);
  });
  refresh();

  const editorForm = document.getElementById("profileEditorForm");
  const editorStatus = document.getElementById("profileEditorStatus");
  const withdrawConsentBtn = document.getElementById("withdrawProfileConsentBtn");
  const editorSay = (message, kind = "") => {
    if (!editorStatus) return;
    editorStatus.textContent = message;
    editorStatus.className = "notice" + (kind ? " " + kind : "");
  };

  async function setupProfileEditor() {
    if (!editorForm || !client) return;
    const { data: sessionData } = await client.auth.getSession();
    const activeUser = sessionData.session?.user;
    if (!activeUser) {
      editorSay("Log ind for at oprette eller redigere din profil.");
      editorForm.querySelectorAll("input,select,textarea,button").forEach(control => control.disabled = true);
      return;
    }

    // Always check the user's own consent first. Withdrawal must remain available
    // even if age assurance later expires or the verification provider is offline.
    const { data: consentRows, error: consentError } = await client.from("profile_consents")
      .select("id,withdrawn_at,consent_text_version")
      .eq("user_id", activeUser.id)
      .eq("purpose", "sensitive_profile")
      .is("withdrawn_at", null)
      .order("granted_at", { ascending: false })
      .limit(1);
    if (consentError) {
      editorSay("Samtykkestatus kunne ikke kontrolleres. Profilændringer er derfor lukket.", "error");
      editorForm.querySelectorAll("input,select,textarea,button").forEach(control => control.disabled = true);
      return;
    }
    const activeConsent = consentRows?.[0] || null;

    if (activeConsent && !document.getElementById("withdrawProfileConsentBtn")) {
      const withdraw = document.createElement("button");
      withdraw.id = "withdrawProfileConsentBtn";
      withdraw.type = "button";
      withdraw.className = "secondary full";
      withdraw.textContent = "Træk samtykke tilbage og skjul profil";
      editorForm.after(withdraw);
      withdraw.addEventListener("click", withdrawProfileConsent);
    }

    const { data: ageAllowed, error: ageError } = await client.rpc("can_submit_profile_consent");
    if (ageError || ageAllowed !== true) {
      editorSay(activeConsent
        ? "Aldersverifikation er ikke længere aktiv. Profilændringer er låst, men du kan stadig trække dit samtykke tilbage nedenfor."
        : "Profiloprettelse er låst, indtil en uafhængig aldersverifikation er gennemført. En 18+-erklæring er ikke nok.");
      editorForm.querySelectorAll("input,select,textarea,button").forEach(control => control.disabled = true);
      return;
    }

    editorForm.querySelectorAll("input,select,textarea,button").forEach(control => control.disabled = false);
    const { data: ownProfile, error: profileError } = await client.from("profiles")
      .select("handle,display_name,role,city,bio,is_visible")
      .eq("id", activeUser.id)
      .maybeSingle();
    if (profileError) {
      editorSay("Din profil kunne ikke indlæses. Profilændringer er lukket.", "error");
      editorForm.querySelectorAll("input,select,textarea,button").forEach(control => control.disabled = true);
      return;
    }
    if (ownProfile) {
      document.getElementById("profileHandle").value = ownProfile.handle || "";
      document.getElementById("profileDisplayName").value = ownProfile.display_name || "";
      document.getElementById("profileRole").value = ownProfile.role || "";
      document.getElementById("profileCity").value = ownProfile.city || "";
      document.getElementById("profileBio").value = ownProfile.bio || "";
      document.getElementById("profilePublish").checked = !!ownProfile.is_visible;
    }
    document.getElementById("profileConsent").checked = !!activeConsent;
    document.getElementById("profileConsent").disabled = !!activeConsent;
    editorSay(activeConsent
      ? "Aldersverifikation er godkendt, og dit samtykke er aktivt. Du kan oprette eller redigere din profil."
      : "Aldersverifikation er godkendt. Læs og acceptér samtykket for at oprette din profil.");
  }

  async function withdrawProfileConsent() {
    const { data: sessionData } = await client.auth.getSession();
    const activeUser = sessionData.session?.user;
    if (!activeUser || !window.confirm("Træk dit samtykke tilbage? Din profil skjules, og offentlig adgang til den ophører.")) return;
    saveProfileBtn.disabled = true;
    const { error: hideError } = await client.from("profiles")
      .update({ is_visible: false })
      .eq("id", activeUser.id);
    if (hideError && hideError.code !== "PGRST116") {
      editorSay("Profilen kunne ikke skjules. Samtykket er ikke ændret.", "error");
      saveProfileBtn.disabled = false;
      return;
    }
    const { data: withdrawn, error } = await client.from("profile_consents")
      .update({ withdrawn_at: new Date().toISOString() })
      .eq("user_id", activeUser.id)
      .eq("purpose", "sensitive_profile")
      .is("withdrawn_at", null)
      .select("id")
      .maybeSingle();
    saveProfileBtn.disabled = false;
    if (error || !withdrawn) {
      editorSay("Samtykket kunne ikke bekræftes trukket tilbage. Kontakt support, og kontrollér din profils synlighed.", "error");
      return;
    }
    editorSay("Samtykket er trukket tilbage, og profilen er skjult.", "success");
    await setupProfileEditor();
    await refresh();
  }

  editorForm?.addEventListener("submit", async event => {
    event.preventDefault();
    if (!editorForm.reportValidity()) return;
    const { data: sessionData } = await client.auth.getSession();
    const activeUser = sessionData.session?.user;
    if (!activeUser) return editorSay("Log ind igen for at fortsætte.", "error");
    const { data: ageAllowed, error: ageError } = await client.rpc("can_submit_profile_consent");
    if (ageError || ageAllowed !== true) return editorSay("Aldersverifikation mangler. Profilen blev ikke gemt.", "error");

    const consentBox = document.getElementById("profileConsent");
    const { data: currentConsents, error: currentConsentError } = await client.from("profile_consents")
      .select("id")
      .eq("user_id", activeUser.id)
      .eq("purpose", "sensitive_profile")
      .is("withdrawn_at", null)
      .limit(1);
    if (currentConsentError) return editorSay("Samtykkestatus kunne ikke kontrolleres.", "error");
    if (!currentConsents?.length) {
      if (!consentBox.checked) return editorSay("Du skal give samtykke, før profilen kan oprettes.", "error");
      const { error: consentInsertError } = await client.from("profile_consents").insert({
        user_id: activeUser.id,
        purpose: "sensitive_profile",
        consent_text_version: "dominus-profile-consent-2026-12-v1"
      });
      if (consentInsertError) return editorSay("Samtykket kunne ikke registreres. Profilen blev ikke gemt.", "error");
    }

    const { data: publishAllowed, error: publishError } = await client.rpc("can_publish_own_profile");
    const wantsPublic = document.getElementById("profilePublish").checked;
    if (wantsPublic && (publishError || publishAllowed !== true)) {
      return editorSay("Offentlig synlighed kræver aktuel aldersverifikation og aktivt samtykke.", "error");
    }

    const payload = {
      id: activeUser.id,
      handle: document.getElementById("profileHandle").value.trim(),
      display_name: document.getElementById("profileDisplayName").value.trim(),
      role: document.getElementById("profileRole").value,
      city: document.getElementById("profileCity").value.trim() || null,
      bio: document.getElementById("profileBio").value.trim() || null,
      is_visible: wantsPublic
    };
    saveProfileBtn.disabled = true;
    const { data: existing, error: lookupError } = await client.from("profiles")
      .select("id")
      .eq("id", activeUser.id)
      .maybeSingle();
    if (lookupError) {
      saveProfileBtn.disabled = false;
      return editorSay("Din profil kunne ikke kontrolleres. Ingen ændringer blev gemt.", "error");
    }
    const result = existing
      ? await client.from("profiles").update(payload).eq("id", activeUser.id)
      : await client.from("profiles").insert(payload);
    saveProfileBtn.disabled = false;
    if (result.error) {
      const message = result.error.code === "23505"
        ? "Aliaset er allerede i brug. Vælg et andet."
        : "Profilen kunne ikke gemmes. Kontrollér felterne og prøv igen.";
      return editorSay(message, "error");
    }
    editorSay(wantsPublic ? "Profilen er gemt og synlig for andre godkendte voksne." : "Profilen er gemt privat. Du kan senere vælge at gøre den synlig.", "success");
    await refresh();
  });

  setupProfileEditor();
})();

// CI syntax validation: this module uses DOM text nodes only for untrusted profile data.
