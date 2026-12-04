(() => {
  const client = window.dominusSupabase;
  const profileHost = document.getElementById("profiles");
  const matchesHost = document.getElementById("matches");
  const status = document.getElementById("connectStatus");
  const search = document.getElementById("connectSearch");
  if (!client || !profileHost || !matchesHost || !status) return;

  let currentUserId = null;
  let profiles = [];

  const el = (tag, className, value) => {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (value !== undefined) node.textContent = value;
    return node;
  };
  const setStatus = (message, kind = "") => {
    status.textContent = message;
    status.className = "notice" + (kind ? " " + kind : "");
  };
  const roleLabel = role => ({
    dominant: "Dominant",
    sub: "Sub",
    slave: "Slave",
    switch: "Switch",
    other: "Andet"
  }[role] || "Andet");

  function renderProfiles() {
    profileHost.replaceChildren();
    const term = (search?.value || "").trim().toLocaleLowerCase("da");
    const visible = profiles.filter(profile =>
      [profile.handle, profile.display_name, profile.role, profile.city, profile.bio]
        .filter(Boolean).join(" ").toLocaleLowerCase("da").includes(term)
    );

    if (!visible.length) {
      profileHost.append(el("div", "card muted", profiles.length
        ? "Ingen profiler matcher din søgning."
        : "Der er ingen profiler, som er synlige for din konto endnu. Offentlig visning kræver aktuel aldersverifikation og aktivt samtykke."));
      return;
    }

    for (const profile of visible) {
      const card = el("div", "card");
      const heading = el("h3", "", profile.display_name || profile.handle);
      const meta = el("div", "small", "@" + profile.handle + " · " + roleLabel(profile.role) + (profile.city ? " · " + profile.city : ""));
      const bio = el("p", "muted", profile.bio || "Ingen profiltekst.");
      const button = el("button", "", "♡ Vis interesse");
      button.type = "button";
      button.addEventListener("click", async () => {
        button.disabled = true;
        const { error } = await client.from("likes").insert({
          sender_id: currentUserId,
          recipient_id: profile.id
        });
        if (error?.code === "23505") {
          button.textContent = "Interesse allerede sendt";
          setStatus("Du har allerede vist interesse for denne profil.");
        } else if (error) {
          button.disabled = false;
          setStatus("Kunne ikke sende interesse. Profilen kan være blevet utilgængelig.", "error");
        } else {
          button.textContent = "Interesse sendt";
          setStatus("Din interesse er sendt. En gensidig interesse opretter et match.");
          await loadMatches();
        }
      });
      card.append(heading, meta, bio, button);
      profileHost.append(card);
    }
  }

  async function loadProfiles() {
    profileHost.replaceChildren();
    if (!currentUserId) {
      setStatus("Log ind for at bruge CONNECT.");
      profileHost.append(el("div", "card muted", "Log ind for at se profiler."));
      return;
    }
    setStatus("Henter profiler…");
    const { data, error } = await client
      .from("profiles")
      .select("id,handle,display_name,role,city,bio")
      .neq("id", currentUserId)
      .eq("is_visible", true)
      .order("created_at", { ascending: false })
      .limit(50);
    if (error) {
      profiles = [];
      setStatus("Profiler kunne ikke hentes. Kontrollér login og kontoadgang.", "error");
      renderProfiles();
      return;
    }
    profiles = data || [];
    if (profiles.length) setStatus("Viser profiler, som du har adgang til.");
    else setStatus("Ingen profiler er synlige for din konto endnu. Det kræver aktuel aldersverifikation og aktivt samtykke.");
    renderProfiles();
  }

  async function loadMatches() {
    matchesHost.replaceChildren();
    if (!currentUserId) {
      matchesHost.append(el("div", "card muted", "Log ind for at se matches."));
      return;
    }
    const { data, error } = await client
      .from("matches")
      .select("match_user_id,matched_at,handle,display_name,role,city,bio")
      .order("matched_at", { ascending: false })
      .limit(50);
    if (error) {
      matchesHost.append(el("div", "card muted", "Matchlisten er endnu ikke tilgængelig."));
      return;
    }
    if (!data?.length) {
      matchesHost.append(el("div", "card muted", "Dine gensidige likes vises her."));
      return;
    }
    for (const match of data) {
      const card = el("div", "card");
      card.append(
        el("h3", "", match.display_name || match.handle),
        el("div", "small", "@" + match.handle + " · " + roleLabel(match.role) + (match.city ? " · " + match.city : "")),
        el("p", "muted", match.bio || "Ingen profiltekst."),
        el("p", "small muted", "I har vist gensidig interesse.")
      );
      matchesHost.append(card);
    }
  }

  async function refreshSession(session) {
    currentUserId = session?.user?.id || null;
    if (!currentUserId) {
      profiles = [];
      renderProfiles();
      await loadMatches();
      setStatus("Log ind for at bruge CONNECT.");
      return;
    }
    await Promise.all([loadProfiles(), loadMatches()]);
  }

  if (search) search.addEventListener("input", renderProfiles);
  client.auth.getSession().then(({ data, error }) => {
    if (error) setStatus("Kunne ikke kontrollere loginstatus.", "error");
    else refreshSession(data.session);
  });
  client.auth.onAuthStateChange((_event, session) => {
    refreshSession(session);
  });
})();
