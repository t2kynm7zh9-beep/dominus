(() => {
  const client = window.dominusSupabase;
  const status = document.getElementById("privatePreferencesStatus");
  const consentCheck = document.getElementById("privatePreferencesConsentCheck");
  const grantButton = document.getElementById("grantPrivatePreferencesConsent");
  const form = document.getElementById("privatePreferencesForm");
  const withdrawButton = document.getElementById("withdrawPrivatePreferencesConsent");
  if (!status || !form) return;

  const CONSENT_VERSION = "dominus-private-preferences-2026-12-v1";
  let busy = false;
  let activeConsent = null;
  let ageVerified = false;

  const say = (message, kind = "") => {
    status.textContent = message;
    status.className = "notice" + (kind ? " " + kind : "");
  };
  const formControls = () => [...form.querySelectorAll("input,select,button")];
  const setFormEnabled = enabled => formControls().forEach(control => {
    if (control !== withdrawButton) control.disabled = !enabled;
  });
  const clearForm = () => {
    form.querySelectorAll('input[type="checkbox"]').forEach(input => input.checked = false);
    const communication = document.getElementById("preferenceCommunication");
    if (communication) communication.value = "not_set";
  };
  const checkedValues = name => [...form.querySelectorAll('input[name="' + name + '"]:checked')].map(input => input.value);
  const setValues = (name, values) => form.querySelectorAll('input[name="' + name + '"]').forEach(input => input.checked = values.includes(input.value));

  async function currentUser() {
    if (!client) return null;
    const { data, error } = await client.auth.getSession();
    if (error) throw error;
    return data.session?.user || null;
  }

  async function refresh() {
    setFormEnabled(false);
    clearForm();
    activeConsent = null;
    ageVerified = false;
    consentCheck.checked = false;
    consentCheck.disabled = true;
    grantButton.disabled = true;
    withdrawButton.disabled = true;

    if (!client) {
      say("Supabase-forbindelsen mangler. Private præferencer er lukket.", "error");
      return;
    }
    let user;
    try { user = await currentUser(); }
    catch {
      say("Loginstatus kunne ikke kontrolleres. Præferencer er lukket.", "error");
      return;
    }
    if (!user) {
      say("Log ind for at administrere dine private præferencer.");
      return;
    }

    // Read existing consent before checking age. A person must always be able
    // to withdraw consent and delete sensitive data, even if age assurance expires.
    const { data: consents, error: consentError } = await client.from("profile_preference_consents")
      .select("id,consent_text_version,granted_at")
      .eq("user_id", user.id)
      .eq("purpose", "private_profile_preferences")
      .is("withdrawn_at", null)
      .order("granted_at", { ascending: false })
      .limit(1);
    if (consentError) {
      say("Samtykkestatus kunne ikke kontrolleres. Præferencer er derfor lukket.", "error");
      return;
    }
    activeConsent = consents?.[0] || null;

    const { data: ageAllowed, error: ageError } = await client.rpc("can_submit_profile_consent");
    ageVerified = !ageError && ageAllowed === true;

    if (!ageVerified) {
      if (activeConsent) {
        withdrawButton.disabled = false;
        say("Din 18+-erklæring er ikke længere aktiv. Præferencerne er låst, men du kan stadig trække samtykket tilbage og slette dem.");
      } else {
        say("Private præferencer er låst, indtil du har gennemført 18+-erklæringen på din konto. Gå til DOMINUS-konto for at bekræfte, at du er fyldt 18 år.");
      }
      return;
    }

    if (!activeConsent) {
      consentCheck.disabled = false;
      grantButton.disabled = false;
      say("Du har ikke givet samtykke. Ingen private præferencer er gemt.");
      return;
    }

    consentCheck.checked = true;
    consentCheck.disabled = true;
    setFormEnabled(true);
    withdrawButton.disabled = false;

    const { data: prefs, error: prefsError } = await client.from("profile_preferences")
      .select("connection_goals,interaction_modes,interest_themes,communication_style")
      .eq("user_id", user.id)
      .maybeSingle();
    if (prefsError) {
      setFormEnabled(false);
      withdrawButton.disabled = false;
      say("Dine præferencer kunne ikke indlæses. Ændringer er lukket, men du kan stadig trække samtykket tilbage.", "error");
      return;
    }
    if (prefs) {
      setValues("connection_goals", prefs.connection_goals || []);
      setValues("interaction_modes", prefs.interaction_modes || []);
      setValues("interest_themes", prefs.interest_themes || []);
      document.getElementById("preferenceCommunication").value = prefs.communication_style || "not_set";
    }
    say("Dine private præferencer er kun synlige for dig. De bruges ikke til matching eller AI i denne version.");
  }

  grantButton?.addEventListener("click", async () => {
    if (busy || !consentCheck.checked) {
      say("Læs og markér samtykket, før du fortsætter.");
      return;
    }
    let user;
    try { user = await currentUser(); }
    catch { return say("Loginstatus kunne ikke kontrolleres.", "error"); }
    if (!user) return say("Log ind igen for at fortsætte.", "error");
    busy = true;
    grantButton.disabled = true;
    try {
      const { data: ageAllowed, error: ageError } = await client.rpc("can_submit_profile_consent");
      if (ageError || ageAllowed !== true) {
        say("18+-bekræftelse mangler. Samtykket blev ikke registreret.", "error");
        return;
      }
      const { error } = await client.from("profile_preference_consents").insert({
        user_id: user.id,
        purpose: "private_profile_preferences",
        consent_text_version: CONSENT_VERSION
      });
      if (error) {
        say("Samtykket kunne ikke registreres. Prøv igen senere.", "error");
        return;
      }
      say("Samtykket er registreret. Du kan nu gemme private præferencer.", "success");
    } catch {
      say("Samtykket kunne ikke registreres på grund af en forbindelsesfejl.", "error");
    } finally {
      busy = false;
      await refresh();
    }
  });

  form?.addEventListener("submit", async event => {
    event.preventDefault();
    if (busy) return;
    let user;
    try { user = await currentUser(); }
    catch { return say("Loginstatus kunne ikke kontrolleres.", "error"); }
    if (!user) return say("Log ind igen for at fortsætte.", "error");
    const goals = checkedValues("connection_goals");
    const modes = checkedValues("interaction_modes");
    const themes = checkedValues("interest_themes");
    if (goals.length > 6 || modes.length > 3 || themes.length > 8) return say("Du har valgt for mange muligheder.", "error");

    busy = true;
    setFormEnabled(false);
    try {
      const { data: ageAllowed, error: ageError } = await client.rpc("can_submit_profile_consent");
      if (ageError || ageAllowed !== true) {
        say("Din 18+-erklæring er ikke længere aktiv. Ingen ændringer blev gemt.", "error");
        return;
      }
      const { data: active, error: consentError } = await client.from("profile_preference_consents")
        .select("id")
        .eq("user_id", user.id)
        .eq("purpose", "private_profile_preferences")
        .is("withdrawn_at", null)
        .limit(1);
      if (consentError || !active?.length) {
        say("Der er ikke et aktivt samtykke. Ingen ændringer blev gemt.", "error");
        return;
      }
      const payload = {
        user_id: user.id,
        connection_goals: goals,
        interaction_modes: modes,
        interest_themes: themes,
        communication_style: document.getElementById("preferenceCommunication").value
      };
      const { error } = await client.from("profile_preferences").upsert(payload, { onConflict: "user_id" });
      if (error) {
        say("Præferencerne kunne ikke gemmes. Kontrollér valgene og prøv igen.", "error");
        return;
      }
      say("Dine private præferencer er gemt.", "success");
    } catch {
      say("Præferencerne kunne ikke gemmes på grund af en forbindelsesfejl.", "error");
    } finally {
      busy = false;
      await refresh();
    }
  });

  withdrawButton?.addEventListener("click", async () => {
    if (busy || !activeConsent || !window.confirm("Træk samtykket tilbage? Dine private præferencer slettes automatisk og kan ikke genskabes.")) return;
    let user;
    try { user = await currentUser(); }
    catch { return say("Loginstatus kunne ikke kontrolleres.", "error"); }
    if (!user) return say("Log ind igen for at fortsætte.", "error");
    busy = true;
    withdrawButton.disabled = true;
    setFormEnabled(false);
    try {
      const { data, error } = await client.from("profile_preference_consents")
        .update({ withdrawn_at: new Date().toISOString() })
        .eq("id", activeConsent.id)
        .eq("user_id", user.id)
        .is("withdrawn_at", null)
        .select("id")
        .maybeSingle();
      if (error || !data) {
        say("Samtykket kunne ikke bekræftes trukket tilbage. Kontakt support, hvis problemet fortsætter.", "error");
        return;
      }
      activeConsent = null;
      clearForm();
      say("Samtykket er trukket tilbage, og præferencerne er slettet.", "success");
    } catch {
      say("Samtykket kunne ikke trækkes tilbage på grund af en forbindelsesfejl.", "error");
    } finally {
      busy = false;
      await refresh();
    }
  });

  client?.auth.onAuthStateChange(() => window.setTimeout(refresh, 0));
  refresh();
})();