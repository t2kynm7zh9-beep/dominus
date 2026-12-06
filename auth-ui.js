(() => {
  const config = window.DOMINUS_SUPABASE_CONFIG;
  const sdk = window.supabase;
  const statusEl = document.getElementById("authStatus");
  if (!statusEl) return;

  const setStatus = (message, kind = "") => {
    statusEl.textContent = message;
    statusEl.className = "notice" + (kind ? " " + kind : "");
  };

  const sessionBadge = document.getElementById("appSessionStatus");
  const form = document.getElementById("authForm");
  const emailInput = document.getElementById("authEmail");
  const passwordInput = document.getElementById("authPassword");
  const ageCheck = document.getElementById("ageDeclaration");
  const dateOfBirthInput = document.getElementById("dateOfBirth");
  const declareAgeBtn = document.getElementById("declareAgeBtn");
  const signupBtn = document.getElementById("signupBtn");
  const loginBtn = document.getElementById("loginBtn");
  const logoutBtn = document.getElementById("logoutBtn");
  const resetBtn = document.getElementById("resetPasswordBtn");
  const recoveryPanel = document.getElementById("passwordRecoveryPanel");
  const recoveryForm = document.getElementById("passwordRecoveryForm");
  const newPassword = document.getElementById("newPassword");
  const confirmNewPassword = document.getElementById("confirmNewPassword");
  const saveNewPasswordBtn = document.getElementById("saveNewPasswordBtn");
  if (dateOfBirthInput) {
    const now = new Date();
    const latestBirthDate = new Date(now.getFullYear() - 18, now.getMonth(), now.getDate());
    const yyyy = latestBirthDate.getFullYear();
    const mm = String(latestBirthDate.getMonth() + 1).padStart(2, "0");
    const dd = String(latestBirthDate.getDate()).padStart(2, "0");
    dateOfBirthInput.max = yyyy + "-" + mm + "-" + dd;
  }

  if (!form || !emailInput || !passwordInput || !ageCheck || !dateOfBirthInput || !declareAgeBtn || !signupBtn || !loginBtn || !logoutBtn || !resetBtn || !recoveryPanel || !recoveryForm || !newPassword || !confirmNewPassword || !saveNewPasswordBtn) {
    setStatus("Loginformularen kunne ikke indlæses korrekt. Genindlæs siden.", "error");
    return;
  }

  if (!config?.url || !config?.publishableKey || !sdk?.createClient) {
    setStatus("Forbindelsen er ikke konfigureret. Kontakt DOMINUS-administratoren.", "error");
    if (sessionBadge) sessionBadge.textContent = "Offline";
    return;
  }

  const client = sdk.createClient(config.url, config.publishableKey, {
    auth: { autoRefreshToken: true, persistSession: true, detectSessionInUrl: true }
  });
  window.dominusSupabase = client;

  let busy = false;
  const setBusy = value => {
    busy = value;
    loginBtn.disabled = value;
    signupBtn.disabled = value;
    resetBtn.disabled = value;
    logoutBtn.disabled = value;
    saveNewPasswordBtn.disabled = value;
  };

  const credentials = () => ({
    email: emailInput.value.trim(),
    password: passwordInput.value
  });

  const showRecovery = () => {
    recoveryPanel.classList.remove("hidden");
    form.classList.add("hidden");
    resetBtn.classList.add("hidden");
    newPassword.focus();
    setStatus("Linket er godkendt. Vælg en ny adgangskode.", "success");
  };

  const hideRecovery = () => {
    recoveryPanel.classList.add("hidden");
    form.classList.remove("hidden");
    resetBtn.classList.remove("hidden");
    newPassword.value = "";
    confirmNewPassword.value = "";
  };

  const showSession = session => {
    const signedIn = Boolean(session?.user);
    if (sessionBadge) sessionBadge.textContent = signedIn ? "Logget ind" : "Ikke logget ind";
    logoutBtn.classList.toggle("hidden", !signedIn);
    loginBtn.disabled = signedIn || busy;
    signupBtn.disabled = signedIn || busy;
    if (signedIn) {
      setStatus("Du er logget ind. Hvis du endnu ikke har bekræftet 18+, kan du gøre det her. Profiloplysninger kræver desuden særskilt samtykke.", "success");
      passwordInput.value = "";
    } else {
      setStatus("Forbindelse til Supabase oprettet. Du er ikke logget ind.");
    }
  };

  client.auth.getSession().then(({ data, error }) => {
    if (error) {
      setStatus("Loginstatus kunne ikke kontrolleres. Prøv at genindlæse siden.", "error");
      if (sessionBadge) sessionBadge.textContent = "Ukendt status";
      return;
    }
    showSession(data.session);
  }).catch(() => {
    setStatus("Forbindelsen kunne ikke kontrolleres. Kontrollér din internetforbindelse.", "error");
  });

  client.auth.onAuthStateChange((event, session) => {
    showSession(session);
    if (event === "PASSWORD_RECOVERY") showRecovery();
  });

  // Sign-in deliberately does not require the sign-up-only 18+ self-declaration.
  form.addEventListener("submit", async event => {
    event.preventDefault();
    if (busy || !form.reportValidity()) return;
    const { email, password } = credentials();
    if (password.length < 12) return setStatus("Adgangskoden skal være mindst 12 tegn.", "error");

    setBusy(true);
    setStatus("Logger ind…");
    try {
      const { error } = await client.auth.signInWithPassword({ email, password });
      if (error) setStatus("Login mislykkedes. Kontrollér e-mail og adgangskode, og prøv igen.", "error");
    } catch {
      setStatus("Login kunne ikke gennemføres. Kontrollér forbindelsen, og prøv igen.", "error");
    } finally {
      setBusy(false);
      client.auth.getSession().then(({ data }) => showSession(data.session)).catch(() => {});
    }
  });

  signupBtn.addEventListener("click", async () => {
    if (busy || !form.reportValidity()) return;
    if (!ageCheck.checked) return setStatus("Bekræft, at du er fyldt 18 år, før du opretter en konto.", "error");
    const birthDate = dateOfBirthInput.value;
    if (!birthDate) return setStatus("Indtast din fødselsdato for at fortsætte.", "error");
    const birth = new Date(birthDate + "T00:00:00");
    const today = new Date();
    const cutoff = new Date(today.getFullYear() - 18, today.getMonth(), today.getDate());
    if (!Number.isFinite(birth.getTime()) || birth > cutoff) return setStatus("Du skal være fyldt 18 år for at oprette en DOMINUS-konto.", "error");
    const { email, password } = credentials();
    if (password.length < 12) return setStatus("Adgangskoden skal være mindst 12 tegn.", "error");

    setBusy(true);
    setStatus("Opretter konto…");
    try {
      const { data, error } = await client.auth.signUp({
        email,
        password,
        options: { emailRedirectTo: window.location.origin + window.location.pathname, data: { age_declaration: "true", date_of_birth: birthDate } }
      });
      if (error) {
        setStatus("Kontoen kunne ikke oprettes. Kontrollér oplysningerne, og prøv igen.", "error");
      } else if (data.session) {
        showSession(data.session);
      } else {
        setStatus("Konto oprettet. Tjek din e-mail og bekræft adressen, før du logger ind.", "success");
      }
    } catch {
      setStatus("Kontoen kunne ikke oprettes på grund af en forbindelsesfejl. Prøv igen.", "error");
    } finally {
      setBusy(false);
    }
  });

  declareAgeBtn.addEventListener("click", async () => {
    if (busy) return;
    const birthDate = dateOfBirthInput.value;
    if (!ageCheck.checked) return setStatus("Markér bekræftelsen af, at du er fyldt 18 år.", "error");
    if (!birthDate) return setStatus("Indtast din fødselsdato.", "error");
    const birth = new Date(birthDate + "T00:00:00");
    const today = new Date();
    const cutoff = new Date(today.getFullYear() - 18, today.getMonth(), today.getDate());
    if (!Number.isFinite(birth.getTime()) || birth > cutoff) return setStatus("Du skal være fyldt 18 år for at bruge DOMINUS.", "error");
    const { data: sessionData, error: sessionError } = await client.auth.getSession();
    if (sessionError || !sessionData.session?.user) return setStatus("Log ind på din konto først.", "error");
    setBusy(true);
    setStatus("Registrerer din 18+-erklæring…");
    try {
      const { data, error } = await client.rpc("declare_adult", { p_date_of_birth: birthDate });
      if (error || data !== true) {
        setStatus("Aldersbekræftelsen kunne ikke gemmes. Kontrollér datoen, og prøv igen.", "error");
      } else {
        setStatus("Din 18+-erklæring er registreret. Fødselsdatoen er privat.", "success");
        window.dispatchEvent(new CustomEvent("dominus:age-declaration-updated"));
      }
    } catch {
      setStatus("Aldersbekræftelsen kunne ikke gemmes på grund af en forbindelsesfejl.", "error");
    } finally {
      setBusy(false);
    }
  });

  logoutBtn.addEventListener("click", async () => {
    if (busy) return;
    setBusy(true);
    try {
      const { error } = await client.auth.signOut();
      if (error) setStatus("Kunne ikke logge ud. Prøv igen.", "error");
      else {
        passwordInput.value = "";
        setStatus("Du er logget ud.");
      }
    } catch {
      setStatus("Logout kunne ikke gennemføres. Kontrollér forbindelsen.", "error");
    } finally {
      setBusy(false);
      client.auth.getSession().then(({ data }) => showSession(data.session)).catch(() => {});
    }
  });

  resetBtn.addEventListener("click", async () => {
    if (busy) return;
    const email = emailInput.value.trim();
    if (!email) {
      setStatus("Skriv din e-mailadresse først, og tryk derefter på Glemt adgangskode.", "error");
      emailInput.focus();
      return;
    }
    setBusy(true);
    setStatus("Sender nulstillingslink…");
    try {
      const { error } = await client.auth.resetPasswordForEmail(email, {
        redirectTo: window.location.origin + window.location.pathname
      });
      if (error) setStatus("Kunne ikke sende nulstillingsmail. Prøv igen senere.", "error");
      else setStatus("Hvis adressen findes, er der sendt en e-mail med link til nulstilling.", "success");
    } catch {
      setStatus("Nulstillingsmailen kunne ikke sendes. Kontrollér forbindelsen.", "error");
    } finally {
      setBusy(false);
    }
  });

  recoveryForm.addEventListener("submit", async event => {
    event.preventDefault();
    if (busy || !recoveryForm.reportValidity()) return;
    if (newPassword.value.length < 12) return setStatus("Adgangskoden skal være mindst 12 tegn.", "error");
    if (newPassword.value !== confirmNewPassword.value) {
      setStatus("Adgangskoderne er ikke ens.", "error");
      confirmNewPassword.focus();
      return;
    }
    setBusy(true);
    setStatus("Gemmer ny adgangskode…");
    try {
      const { error } = await client.auth.updateUser({ password: newPassword.value });
      if (error) {
        setStatus("Adgangskoden kunne ikke ændres. Åbn det nyeste nulstillingslink igen, og prøv på ny.", "error");
      } else {
        hideRecovery();
        window.history.replaceState({}, document.title, window.location.pathname);
        setStatus("Din adgangskode er ændret. Du er logget ind.", "success");
        const { data } = await client.auth.getSession();
        showSession(data.session);
      }
    } catch {
      setStatus("Adgangskoden kunne ikke ændres på grund af en forbindelsesfejl.", "error");
    } finally {
      setBusy(false);
    }
  });
})();