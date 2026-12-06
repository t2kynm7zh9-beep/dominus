(() => {
  const client = window.dominusSupabase;
  const status = document.getElementById("intelligenceConsentStatus");
  const formStatus = document.getElementById("intelligenceFormStatus");
  const consentCheck = document.getElementById("intelligenceConsentCheck");
  const grantButton = document.getElementById("grantIntelligenceConsent");
  const withdrawButton = document.getElementById("withdrawIntelligenceConsent");
  const form = document.getElementById("scenarioForm");
  const resultHost = document.getElementById("scenarioResult");
  const participants = document.getElementById("scenarioParticipants");
  const scenarioMode = document.getElementById("scenarioMode");
  const rolesHost = document.getElementById("scenarioRoles");
  const generateButton = document.getElementById("generateScenario");
  if (!status || !form || !rolesHost) return;

  const POLICY_VERSION = "intelligence-ai-v1";
  let currentUser = null;
  let activeConsent = null;
  let busy = false;

  const node = (tag, cls, value) => {
    const item = document.createElement(tag);
    if (cls) item.className = cls;
    if (value !== undefined) item.textContent = value;
    return item;
  };
  const setStatus = (target, message, kind = "") => {
    target.textContent = message;
    target.className = "notice" + (kind ? " " + kind : "");
  };

  function updateRoleFields() {
    const count = Number(participants.value);
    [...rolesHost.querySelectorAll("label")].forEach((label, index) => {
      label.classList.toggle("hidden", index >= count);
      const select = label.querySelector("select");
      select.disabled = index >= count;
    });
  }

  const roleLabel = role => ({Dominant:"Hersker/herskerinde",Sub:"Sub",Slave:"Slave",Switch:"Switch",Andet:"Andet"}[role] || role);

  function renderScenario(scenario) {
    resultHost.replaceChildren();
    const card = node("article", "card scenario-result");
    card.append(node("span", "pill", "AI-FORSLAG · KRÆVER SEPARAT ACCEPT"));
    card.append(node("h3", "", scenario.title));
    card.append(node("p", "muted", scenario.concept));
    const listSection = (heading, values) => {
      card.append(node("h4", "section", heading));
      const list = document.createElement("ul");
      values.forEach(value => list.append(node("li", "", value)));
      card.append(list);
    };
    listSection("Roller", scenario.roles.map(roleLabel));
    listSection("Forberedelse", scenario.preparation);
    listSection("Forløb", scenario.steps);
    card.append(node("h4", "section", "Afslutningskriterium"));
    card.append(node("p", "", scenario.completion_criteria || "Afslut aktiviteten, når det aftalte forløb er gennemført. Stop eller pause er altid gyldigt."));
    card.append(node("p", "small muted", "Ramme: " + ({remote:"Remote",in_person:"Fysisk",hybrid:"Hybrid"}[scenario.mode] || "Hybrid") + " · Varighed: " + scenario.duration + " · Intensitet: " + scenario.intensity));
    card.append(node("h4", "section", "Samtykke og grænser"));
    card.append(node("p", "", scenario.consent_check));
    card.append(node("h4", "section", "Stopregel"));
    card.append(node("p", "", scenario.stop_rule));
    card.append(node("h4", "section", "Afrunding"));
    card.append(node("p", "", scenario.debrief));
    card.append(node("p", "notice", "Forslaget er ikke en ordre eller et samtykke. Alle deltagere skal gennemgå det og frit acceptere, ændre eller afslå det."));
    resultHost.append(card);
  }

  async function refresh() {
    resultHost.replaceChildren();
    generateButton.disabled = true;
    if (!client) {
      setStatus(status, "Supabase-forbindelsen mangler.", "error");
      setStatus(formStatus, "AI er ikke tilgængelig.");
      return;
    }
    const { data: sessionData, error: sessionError } = await client.auth.getSession();
    if (sessionError) {
      setStatus(status, "Loginstatus kunne ikke kontrolleres.", "error");
      return;
    }
    currentUser = sessionData.session?.user || null;
    activeConsent = null;
    if (!currentUser) {
      setStatus(status, "Log ind for at kontrollere AI-samtykke.");
      setStatus(formStatus, "Log ind for at bruge Scenario Creator.");
      grantButton.disabled = true;
      withdrawButton.classList.add("hidden");
      return;
    }

    const { data: consents, error: consentError } = await client.from("ai_processing_consents")
      .select("id,policy_version,granted_at")
      .eq("user_id", currentUser.id)
      .is("withdrawn_at", null)
      .order("granted_at", { ascending: false })
      .limit(1);
    if (consentError) {
      setStatus(status, "AI-samtykke kunne ikke kontrolleres. AI er derfor låst.", "error");
      setStatus(formStatus, "AI er låst, indtil samtykkestatus kan kontrolleres.", "error");
      grantButton.disabled = true;
      withdrawButton.classList.add("hidden");
      return;
    }
    activeConsent = consents?.[0] || null;
    const { data: ageAllowed, error: ageError } = await client.rpc("can_submit_profile_consent");
    if (ageError || ageAllowed !== true) {
      consentCheck.checked = !!activeConsent;
      consentCheck.disabled = !!activeConsent;
      grantButton.disabled = true;
      if (activeConsent) {
        withdrawButton.classList.remove("hidden");
        setStatus(status, "Din 18+-erklæring er ikke længere aktiv. AI er låst, men du kan stadig trække dit samtykke tilbage.");
      } else {
        withdrawButton.classList.add("hidden");
        setStatus(status, "AI kræver 18+-bekræftelse. Bekræft din fødselsdato og 18+-erklæring for at fortsætte.");
      }
      setStatus(formStatus, "Scenario Creator er låst, indtil du har bekræftet, at du er fyldt 18 år.");
      return;
    }

    if (activeConsent) {
      consentCheck.checked = true;
      consentCheck.disabled = true;
      grantButton.disabled = true;
      withdrawButton.classList.remove("hidden");
      setStatus(status, "18+-bekræftelsen er aktiv, og AI-samtykke er registreret (" + activeConsent.policy_version + ").");
      setStatus(formStatus, "Du kan generere et scenarie. Dine indtastninger sendes til AI-tjenesten og gemmes ikke i DOMINUS-databasen.");
      generateButton.disabled = false;
    } else {
      consentCheck.checked = false;
      consentCheck.disabled = false;
      grantButton.disabled = false;
      withdrawButton.classList.add("hidden");
      setStatus(status, "Du er aldersverificeret, men har endnu ikke givet særskilt AI-samtykke.");
      setStatus(formStatus, "Giv AI-samtykke ovenfor for at låse Scenario Creator op.");
    }
  }

  grantButton?.addEventListener("click", async () => {
    if (!currentUser || !consentCheck.checked || busy) {
      setStatus(status, "Læs informationen og markér AI-samtykke, før du fortsætter.");
      return;
    }
    busy = true;
    grantButton.disabled = true;
    const { error } = await client.from("ai_processing_consents").insert({
      user_id: currentUser.id,
      policy_version: POLICY_VERSION
    });
    busy = false;
    if (error) {
      setStatus(status, "AI-samtykket kunne ikke registreres. AI er fortsat låst.", "error");
      grantButton.disabled = false;
      return;
    }
    setStatus(status, "AI-samtykke er registreret.", "success");
    await refresh();
  });

  withdrawButton?.addEventListener("click", async () => {
    if (!currentUser || !activeConsent || busy) return;
    if (!window.confirm("Træk dit AI-samtykke tilbage? Du kan ikke længere bruge AI, før du giver et nyt samtykke.")) return;
    busy = true;
    withdrawButton.disabled = true;
    const { data, error } = await client.from("ai_processing_consents")
      .update({ withdrawn_at: new Date().toISOString() })
      .eq("id", activeConsent.id)
      .eq("user_id", currentUser.id)
      .is("withdrawn_at", null)
      .select("id")
      .maybeSingle();
    busy = false;
    withdrawButton.disabled = false;
    if (error || !data) {
      setStatus(status, "Tilbagetrækningen kunne ikke bekræftes. Kontakt support.", "error");
      return;
    }
    setStatus(status, "AI-samtykke er trukket tilbage.", "success");
    await refresh();
  });

  participants?.addEventListener("change", updateRoleFields);
  form?.addEventListener("submit", async event => {
    event.preventDefault();
    if (!currentUser || !activeConsent || busy || !form.reportValidity()) return;
    const roleLabels = [...rolesHost.querySelectorAll("label")].filter(label => !label.classList.contains("hidden"));
    const roles = roleLabels.map(label => label.querySelector("select").value);
    const payload = {
      topic: document.getElementById("scenarioTopic").value.trim(),
      mode: scenarioMode.value,
      participants: Number(participants.value),
      roles,
      duration: document.getElementById("scenarioDuration").value,
      intensity: document.getElementById("scenarioIntensity").value,
      vibe: document.getElementById("scenarioVibe").value.trim()
    };
    busy = true;
    generateButton.disabled = true;
    setStatus(formStatus, "Skaber et scenarie…");
    resultHost.replaceChildren();
    try {
      const { data, error } = await client.functions.invoke("intelligence-scenario", { body: payload });
      if (error || !data?.scenario) {
        setStatus(formStatus, data?.error || "Scenariet kunne ikke genereres. Kontrollér serveropsætningen.", "error");
      } else {
        renderScenario(data.scenario);
        setStatus(formStatus, "Scenariet er genereret. Gennemgå det sammen, og husk at alle kan afslå eller stoppe.", "success");
      }
    } catch {
      setStatus(formStatus, "AI-tjenesten er ikke tilgængelig lige nu.", "error");
    }
    busy = false;
    generateButton.disabled = !activeConsent;
  });

  updateRoleFields();
  client?.auth.onAuthStateChange(() => window.setTimeout(refresh, 0));
  refresh();
})();
