(() => {
  const config = window.DOMINUS_SUPABASE_CONFIG;
  const sdk = window.supabase;
  const statusEl = document.getElementById("authStatus");
  if (!statusEl) return;

  const setStatus = (message, kind = "") => {
    statusEl.textContent = message;
    statusEl.className = "notice" + (kind ? " " + kind : "");
  };

  if (!config?.url || !config?.publishableKey || !sdk?.createClient) {
    setStatus("Forbindelsen er ikke konfigureret. Kontakt DOMINUS-administratoren.", "error");
    return;
  }

  const client = sdk.createClient(config.url, config.publishableKey, {
    auth: { autoRefreshToken: true, persistSession: true, detectSessionInUrl: true }
  });
  window.dominusSupabase = client;

  const form = document.getElementById("authForm");
  const emailInput = document.getElementById("authEmail");
  const passwordInput = document.getElementById("authPassword");
  const ageCheck = document.getElementById("ageDeclaration");
  const signupBtn = document.getElementById("signupBtn");
  const loginBtn = document.getElementById("loginBtn");
  const logoutBtn = document.getElementById("logoutBtn");
  const resetBtn = document.getElementById("resetPasswordBtn");

  const showSession = (session) => {
    if (session?.user) {
      setStatus("Logget ind som " + (session.user.email || "Konto") + ". Login virker. Profiloprettelse og offentlig synlighed er fortsat låst, indtil aldersverifikation og samtykke er implementeret.", "success");
      logoutBtn.classList.remove("hidden");
      loginBtn.disabled = true;
      signupBtn.disabled = true;
      passwordInput.value = "";
    } else {
      setStatus("Forbindelse til Supabase oprettet. Du er ikke logget ind.");
      logoutBtn.classList.add("hidden");
      loginBtn.disabled = false;
      signupBtn.disabled = false;
    }
  };

  client.auth.getSession().then(({ data, error }) => {
    if (error) setStatus("Kunne ikke hente loginstatus: " + error.message, "error");
    else showSession(data.session);
  });
  client.auth.onAuthStateChange((_event, session) => showSession(session));

  const credentials = () => ({ email: emailInput.value.trim(), password: passwordInput.value });

  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    if (!form.reportValidity()) return;
    if (!ageCheck.checked) return setStatus("Bekræft, at du er fyldt 18 år, før du fortsætter.", "error");
    const { email, password } = credentials();
    if (password.length < 12) return setStatus("Adgangskoden skal være mindst 12 tegn.", "error");
    loginBtn.disabled = true; signupBtn.disabled = true; setStatus("Logger ind…");
    const { error } = await client.auth.signInWithPassword({ email, password });
    if (error) setStatus("Login mislykkedes: " + error.message, "error");
    loginBtn.disabled = false; signupBtn.disabled = false;
  });

  signupBtn.addEventListener("click", async () => {
    if (!form.reportValidity()) return;
    if (!ageCheck.checked) return setStatus("Bekræft, at du er fyldt 18 år, før du opretter en konto.", "error");
    const { email, password } = credentials();
    if (password.length < 12) return setStatus("Adgangskoden skal være mindst 12 tegn.", "error");
    loginBtn.disabled = true; signupBtn.disabled = true; setStatus("Opretter konto…");
    const { data, error } = await client.auth.signUp({
      email, password,
      options: { emailRedirectTo: window.location.origin + window.location.pathname }
    });
    if (error) setStatus("Kontoen kunne ikke oprettes: " + error.message, "error");
    else if (data.session) setStatus("Konto oprettet og logget ind. Profilfunktioner er fortsat låst, indtil aldersverifikation og samtykke er implementeret.", "success");
    else setStatus("Konto oprettet. Tjek din e-mail og bekræft adressen, før du logger ind.");
    loginBtn.disabled = false; signupBtn.disabled = false;
  });

  logoutBtn.addEventListener("click", async () => {
    const { error } = await client.auth.signOut();
    if (error) setStatus("Kunne ikke logge ud: " + error.message, "error");
    else setStatus("Du er logget ud.");
  });

  resetBtn.addEventListener("click", async () => {
    const email = emailInput.value.trim();
    if (!email) { setStatus("Skriv din e-mailadresse først, og tryk derefter på Glemt adgangskode.", "error"); emailInput.focus(); return; }
    const { error } = await client.auth.resetPasswordForEmail(email, { redirectTo: window.location.origin + window.location.pathname });
    if (error) setStatus("Kunne ikke sende nulstillingsmail: " + error.message, "error");
    else setStatus("Hvis adressen findes, er der sendt en e-mail med link til nulstilling.");
  });
})();
