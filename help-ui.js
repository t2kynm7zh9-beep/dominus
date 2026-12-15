(() => {
  const destinations = [
    ["helpOpenDynamic", "dynamic", "#dynamicContent"],
    ["helpOpenConnect", "connect", "#connect"],
    ["helpOpenProfile", "profile", "#profileEditorCard"],
    ["helpOpenIntelligence", "intelligence", "#intelligenceConsentStatus"]
  ];

  for (const [buttonId, tabId, targetSelector] of destinations) {
    const button = document.getElementById(buttonId);
    if (!button) continue;
    button.addEventListener("click", () => {
      if (typeof window.dominusShowTab !== "function") return;
      window.dominusShowTab(tabId);
      if (tabId === "connect") {
        const searchDetails = document.querySelector(".connect-search-details");
        if (searchDetails) searchDetails.open = true;
      }
      window.setTimeout(() => {
        const target = document.querySelector(targetSelector) || document.getElementById(tabId);
        target?.scrollIntoView({
          behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth",
          block: "start"
        });
      }, 80);
    });
  }

  const client = window.dominusSupabase;
  const status = document.getElementById("helpSafetyPauseStatus");
  const list = document.getElementById("helpSafetyPauseList");
  if (!client || !status || !list) return;

  let currentUserId = null;
  let channel = null;
  let loadSequence = 0;

  const node = (tag, className, value) => {
    const element = document.createElement(tag);
    if (className) element.className = className;
    if (value !== undefined) element.textContent = value;
    return element;
  };

  function setStatus(message, kind = "") {
    status.textContent = message;
    status.className = "notice" + (kind ? " " + kind : "");
  }

  async function performAction(button, rpc, relationshipId, successMessage) {
    button.disabled = true;
    try {
      const { error } = await client.rpc(rpc, { target_relationship_id: relationshipId });
      if (error) throw error;
      setStatus(successMessage, "success");
      await loadSafetyPauses();
    } catch (error) {
      setStatus(error?.message || "Handlingen kunne ikke gennemføres. Prøv igen.", "error");
      button.disabled = false;
    }
  }

  async function loadSafetyPauses() {
    const requestId = ++loadSequence;
    list.replaceChildren();
    try {
      const { data: sessionData, error: sessionError } = await client.auth.getSession();
      if (sessionError) throw sessionError;
      const user = sessionData.session?.user;
      const nextUserId = user?.id || null;
      if (nextUserId !== currentUserId) {
        currentUserId = nextUserId;
        syncChannel(nextUserId);
      }
      if (!user) {
        setStatus("Log ind for at administrere sikkerhedspauser i dine relationer.");
        list.append(node("p", "muted small", "Dine relationer vises her, når du er logget ind."));
        return;
      }

      const { data, error } = await client.from("relationships")
        .select("id,initiator_id,invitee_id,status,safety_pause_by,safety_pause_resume_requested_by,initiator_relation_role,invitee_relation_role")
        .in("status", ["active", "paused"])
        .order("created_at", { ascending: false })
        .limit(50);
      if (error) throw error;
      if (requestId !== loadSequence) return;
      const { data: latestSession, error: latestSessionError } = await client.auth.getSession();
      if (latestSessionError) throw latestSessionError;
      if (requestId !== loadSequence || latestSession.session?.user?.id !== user.id) return;

      const relationships = (data || []).filter(row =>
        row.initiator_id === user.id || row.invitee_id === user.id
      );
      if (!relationships.length) {
        setStatus("Der er ingen aktive relationer med mulighed for sikkerhedspause.");
        list.append(node("p", "muted small", "Når du har en aktiv relation, kan du sætte den på sikkerhedspause her."));
        return;
      }

      setStatus("En sikkerhedspause stopper relationens aktiviteter med det samme. Genoptagelse kræver begge deltageres aktive godkendelse.");
      for (const relationship of relationships) {
        const card = node("article", "card help-safety-pause-item");
        const title = node("h4", "", "Relation · " + relationship.id.slice(0, 8).toUpperCase());
        const description = node("p", "muted small", "");
        const actions = node("div", "auth-actions");
        card.append(title, description, actions);

        if (relationship.status === "active") {
          description.textContent = "Relationen er aktiv. Begge deltagere kan sætte den på sikkerhedspause – uanset rolle.";
          const button = node("button", "secondary", "Aktivér sikkerhedspause");
          button.type = "button";
          button.addEventListener("click", () => performAction(
            button, "activate_relationship_safety_pause", relationship.id,
            "Sikkerhedspausen er aktiveret. Relationens aktiviteter er sat på pause."
          ));
          actions.append(button);
        } else if (relationship.safety_pause_by) {
          const requestedBy = relationship.safety_pause_resume_requested_by;
          description.textContent = requestedBy
            ? "En deltager har foreslået at genoptage relationen. Den anden deltager skal godkende."
            : "Sikkerhedspausen er aktiv. Ingen kan genoptage relationen alene.";
          if (!requestedBy) {
            const button = node("button", "secondary", "Foreslå genoptagelse");
            button.type = "button";
            button.addEventListener("click", () => performAction(
              button, "request_relationship_safety_resume", relationship.id,
              "Dit forslag er sendt. Den anden deltager skal godkende, før relationen genoptages."
            ));
            actions.append(button);
          } else if (requestedBy === user.id) {
            const waiting = node("span", "muted small", "Afventer den anden deltagers godkendelse");
            const cancel = node("button", "secondary", "Træk forslag tilbage");
            cancel.type = "button";
            cancel.addEventListener("click", () => performAction(
              cancel, "cancel_relationship_safety_resume_request", relationship.id,
              "Dit forslag om genoptagelse er trukket tilbage. Relationens sikkerhedspause fortsætter."
            ));
            actions.append(waiting, cancel);
          } else {
            const button = node("button", "", "Godkend genoptagelse");
            button.type = "button";
            button.addEventListener("click", () => performAction(
              button, "confirm_relationship_safety_resume", relationship.id,
              "Begge deltagere har godkendt. Relationens aktive status er genoptaget."
            ));
            actions.append(button);
          }
        } else {
          description.textContent = "Relationen er på almindelig pause. Den pause følger den eksisterende rollebaserede styring. Du kan altid afslutte relationen eller trække samtykke tilbage.";
          const note = node("span", "muted small", "Almindelig pause");
          actions.append(note);
        }
        list.append(card);
      }
    } catch (error) {
      if (requestId === loadSequence) setStatus(error?.message || "Sikkerhedsstatus kunne ikke hentes.", "error");
    }
  }

  function syncChannel(userId) {
    if (channel) {
      client.removeChannel(channel);
      channel = null;
    }
    if (!userId) return;
    channel = client.channel("help-safety-pause-" + userId)
      .on("postgres_changes", { event: "*", schema: "public", table: "relationships" }, () => {
        loadSafetyPauses();
      })
      .subscribe();
  }

  client.auth.onAuthStateChange((_event, session) => {
    const nextUserId = session?.user?.id || null;
    if (nextUserId !== currentUserId) {
      currentUserId = nextUserId;
      syncChannel(nextUserId);
      loadSequence++;
      window.setTimeout(() => loadSafetyPauses(), 0);
    }
  });

  document.getElementById("tab-help")?.addEventListener("click", loadSafetyPauses);
  loadSafetyPauses();
})();
