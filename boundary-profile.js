(() => {
  const client = window.dominusSupabase;
  const root = document.getElementById("boundaryProfileCard");
  if (!root) return;

  const status = root.querySelector("#boundaryProfileStatus");
  const consentCheck = root.querySelector("#boundaryConsentCheck");
  const consentButton = root.querySelector("#grantBoundaryConsent");
  const fields = root.querySelector("#boundaryProfileFields");
  const saveDraft = root.querySelector("#saveBoundaryDraft");
  const activate = root.querySelector("#activateBoundaryProfile");
  const withdraw = root.querySelector("#withdrawBoundaryConsent");
  const CONSENT_VERSION = "dominus-boundaries-2026-12-v1";
  let busy = false;
  let activeConsent = null;
  let catalog = [];
  let ageVerified = false;
  let currentProfile = null;

  const labels = {
    physical_contact: "Fysisk kontakt",
    public_setting: "Offentlige rammer",
    body_exposure: "Kropslig eksponering",
    pain: "Smerte",
    restraint: "Fastholdelse",
    humiliation: "Ydmygelse",
    financial_commitment: "Økonomisk forpligtelse"
  };
  const valueLabels = {
    none: "Ingen",
    non_intimate: "Ikke-intim",
    intimate: "Intim",
    private: "Privat",
    public: "Offentlig",
    partial: "Delvis",
    full: "Fuld",
    mild: "Lav",
    high: "Høj",
    light: "Let",
    restrictive: "Begrænsende",
    low: "Lav"
  };
  const say = (message, kind = "") => {
    status.textContent = message;
    status.className = "notice" + (kind ? " " + kind : "");
  };
  const controls = () => [...root.querySelectorAll("button,select,input")];
  const setBusy = value => {
    busy = value;
    [consentButton, saveDraft, activate, withdraw].forEach(button => {
      if (button) button.disabled = value;
    });
  };
  const userNow = async () => {
    if (!client) return null;
    const { data, error } = await client.auth.getSession();
    if (error) throw error;
    return data.session?.user || null;
  };
  const setEditor = enabled => {
    fields.hidden = !enabled;
    saveDraft.hidden = !enabled;
    activate.hidden = !enabled;
    fields.querySelectorAll("select").forEach(control => control.disabled = !enabled);
  };
  const renderCatalog = (items, saved = []) => {
    fields.replaceChildren();
    const savedByKey = new Map(saved.map(item => [item.attribute_key, item]));
    items.forEach(attribute => {
      const row = document.createElement("fieldset");
      row.className = "boundary-attribute";
      const legend = document.createElement("legend");
      legend.textContent = labels[attribute.attribute_key] || attribute.attribute_key.replaceAll("_", " ");
      row.append(legend);

      const valueLabel = document.createElement("label");
      valueLabel.textContent = "Højeste tilladte niveau";
      const value = document.createElement("select");
      value.dataset.attribute = attribute.attribute_key;
      value.required = true;
      const empty = document.createElement("option");
      empty.value = "";
      empty.textContent = "Vælg niveau";
      value.append(empty);
      attribute.allowed_values.forEach(optionValue => {
        const option = document.createElement("option");
        option.value = optionValue;
        option.textContent = valueLabels[optionValue] || optionValue;
        value.append(option);
      });
      const previous = savedByKey.get(attribute.attribute_key);
      if (previous) value.value = previous.attribute_value;
      valueLabel.append(value);

      const severityLabel = document.createElement("label");
      severityLabel.textContent = "Betydning";
      const severity = document.createElement("select");
      severity.dataset.severity = attribute.attribute_key;
      severity.required = true;
      [["hard","Hård grænse – må ikke overskrides"],["soft","Blød grænse – kræver særskilt afklaring"]].forEach(([v,t]) => {
        const option = document.createElement("option");
        option.value = v;
        option.textContent = t;
        severity.append(option);
      });
      if (previous) severity.value = previous.severity;
      else severity.value = "hard";
      severityLabel.append(severity);
      row.append(valueLabel, severityLabel);
      fields.append(row);
    });
  };
  const collectItems = () => {
    const result = [];
    for (const attribute of catalog) {
      const value = fields.querySelector('[data-attribute="' + attribute.attribute_key + '"]')?.value;
      const severity = fields.querySelector('[data-severity="' + attribute.attribute_key + '"]')?.value;
      if (!value || !severity) throw new Error("Vælg et niveau for alle grænsekategorier.");
      result.push({ attribute_key: attribute.attribute_key, value, severity });
    }
    return result;
  };

  async function refresh() {
    setEditor(false);
    fields.replaceChildren();
    consentCheck.checked = false;
    consentCheck.disabled = true;
    consentButton.disabled = true;
    saveDraft.hidden = true;
    activate.hidden = true;
    withdraw.disabled = true;
    currentProfile = null;
    activeConsent = null;
    ageVerified = false;

    if (!client) return say("Supabase-forbindelsen mangler. Grænseprofilen er lukket.", "error");
    let user;
    try { user = await userNow(); } catch { return say("Loginstatus kunne ikke kontrolleres.", "error"); }
    if (!user) return say("Log ind for at administrere din private grænseprofil.");

    const { data: consents, error: consentError } = await client.from("participant_boundary_consents")
      .select("id,consent_text_version,granted_at")
      .eq("user_id", user.id).is("withdrawn_at", null)
      .order("granted_at", { ascending: false }).limit(1);
    if (consentError) return say("Samtykkestatus kunne ikke kontrolleres. Grænseprofilen er lukket.", "error");
    activeConsent = consents?.[0] || null;

    const { data: allowed, error: ageError } = await client.rpc("can_submit_profile_consent");
    ageVerified = !ageError && allowed === true;
    if (activeConsent) withdraw.disabled = false;
    if (!ageVerified) {
      if (activeConsent) say("Din 18+-bekræftelse er ikke længere aktiv. Profilen er låst, men du kan stadig trække samtykket tilbage.");
      else say("Grænseprofilen kræver login og aktiv 18+-bekræftelse. Ingen grænsevalg er gemt.");
      return;
    }
    if (!activeConsent) {
      consentCheck.disabled = false;
      consentButton.disabled = false;
      return say("Giv særskilt samtykke, før du registrerer personlige grænser. Ingen valg er gemt.");
    }

    consentCheck.checked = true;
    consentCheck.disabled = true;
    const [catalogResult, profileResult, itemResult] = await Promise.all([
      client.from("boundary_attribute_catalog").select("catalog_version,attribute_key,allowed_values").eq("is_active", true).order("catalog_version").order("attribute_key"),
      client.from("participant_boundary_profiles").select("user_id,version,catalog_version,status,updated_at,withdrawn_at").eq("user_id", user.id).maybeSingle(),
      client.from("participant_boundary_items").select("attribute_key,attribute_value,severity,catalog_version").eq("profile_user_id", user.id)
    ]);
    if (catalogResult.error || profileResult.error || itemResult.error) {
      withdraw.disabled = false;
      return say("Grænseprofilen kunne ikke indlæses. Dine valg er låst, men du kan trække samtykket tilbage.", "error");
    }
    const latestVersion = Math.max(0, ...catalogResult.data.map(x => x.catalog_version));
    catalog = catalogResult.data.filter(x => x.catalog_version === latestVersion);
    if (!catalog.length) return say("Det godkendte grænsekatalog er endnu ikke tilgængeligt. Du kan ikke aktivere en profil endnu.", "error");
    currentProfile = profileResult.data;
    const items = (itemResult.data || []).filter(x => x.catalog_version === latestVersion)
      .map(x => ({ attribute_key: x.attribute_key, attribute_value: x.attribute_value, severity: x.severity }));
    renderCatalog(catalog, items);
    setEditor(true);
    withdraw.disabled = false;
    const profileState = currentProfile ? "Status: " + currentProfile.status + " · version " + currentProfile.version + "." : "Du har endnu ikke gemt en grænseprofil.";
    say(profileState + " Grænsevalgene er private og vises ikke til din relation. Bløde grænser er også blokerende i Roulette, indtil særskilt afklaringsflow er implementeret.");
    saveDraft.disabled = false;
    activate.disabled = false;
  }

  consentButton.addEventListener("click", async () => {
    if (busy || !consentCheck.checked) return say("Læs og markér samtykket, før du fortsætter.");
    let user;
    try { user = await userNow(); } catch { return say("Loginstatus kunne ikke kontrolleres.", "error"); }
    if (!user) return say("Log ind igen for at fortsætte.", "error");
    setBusy(true);
    try {
      const { data: allowed, error: ageError } = await client.rpc("can_submit_profile_consent");
      if (ageError || allowed !== true) throw new Error("Aktiv 18+-bekræftelse mangler.");
      const { error } = await client.from("participant_boundary_consents").insert({
        user_id: user.id, consent_text_version: CONSENT_VERSION
      });
      if (error) throw error;
      say("Dit særskilte samtykke er registreret.", "success");
    } catch (error) {
      say(error.message === "Aktiv 18+-bekræftelse mangler." ? error.message : "Samtykket kunne ikke registreres. Kontrollér status og prøv igen.", "error");
    } finally { setBusy(false); await refresh(); }
  });

  async function save(activateProfile) {
    if (busy) return;
    let items;
    try { items = collectItems(); } catch (error) { return say(error.message, "error"); }
    setBusy(true);
    try {
      const { data, error } = await client.rpc("save_my_boundary_profile", {
        p_items: items, p_activate: activateProfile
      });
      if (error) throw error;
      say((activateProfile ? "Grænseprofilen er aktiveret." : "Grænseprofilen er gemt som kladde.") + " Version " + data + ".", "success");
    } catch {
      say("Grænseprofilen kunne ikke gemmes. Kontrollér dine valg, samtykke og 18+-status.", "error");
    } finally { setBusy(false); await refresh(); }
  }
  saveDraft.addEventListener("click", () => save(false));
  activate.addEventListener("click", () => save(true));

  withdraw.addEventListener("click", async () => {
    if (busy || !activeConsent) return;
    if (!window.confirm("Træk samtykket til grænseprofilen tilbage? Profilen deaktiveres, dine grænsevalg slettes, og åbne Roulette-sessioner annulleres.")) return;
    let user;
    try { user = await userNow(); } catch { return say("Loginstatus kunne ikke kontrolleres.", "error"); }
    if (!user) return say("Log ind igen for at fortsætte.", "error");
    setBusy(true);
    try {
      const { data, error } = await client.from("participant_boundary_consents")
        .update({ withdrawn_at: new Date().toISOString() })
        .eq("id", activeConsent.id).eq("user_id", user.id).is("withdrawn_at", null)
        .select("id").maybeSingle();
      if (error || !data) throw error || new Error("Consent withdrawal not confirmed");
      say("Samtykket er trukket tilbage. Profilen er deaktiveret, og grænsevalgene er slettet.", "success");
    } catch {
      say("Samtykket kunne ikke bekræftes trukket tilbage. Prøv igen senere.", "error");
    } finally { setBusy(false); await refresh(); }
  });

  client?.auth.onAuthStateChange(() => window.setTimeout(refresh, 0));
  refresh();
})();