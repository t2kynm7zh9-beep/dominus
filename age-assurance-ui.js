(() => {
  const panel = document.getElementById("ageAssurancePanel");
  const status = document.getElementById("ageAssuranceStatus");
  const startButton = document.getElementById("startAgeAssurance");
  if (!panel || !status || !startButton) return;

  const say = (message, kind = "") => {
    status.textContent = message;
    status.className = "notice" + (kind ? " " + kind : "");
  };
  let client = null;
  let busy = false;

  function handleReturnStatus() {
    const url = new URL(window.location.href);
    const result = url.searchParams.get("age");
    if (!result) return;
    if (result === "verified") say("MitID-alderkontrollen er gennemført.", "success");
    else if (result === "failed") say("Alderskravet på 18 år blev ikke opfyldt.", "error");
    else say("Alderskontrollen blev ikke gennemført. Du kan prøve igen.", "error");
    url.searchParams.delete("age");
    window.history.replaceState({}, document.title, url.pathname + url.search + url.hash);
  }

  async function refresh() {
    client = window.dominusSupabase || null;
    startButton.disabled = true;
    if (!client) {
      say("Forbindelsen til DOMINUS er ikke klar.", "error");
      return;
    }
    const { data: sessionData, error: sessionError } = await client.auth.getSession();
    if (sessionError) {
      say("Loginstatus kunne ikke kontrolleres. Genindlæs siden.", "error");
      return;
    }
    if (!sessionData.session?.user) {
      say("Log ind for at gennemføre MitID-alderkontrollen.");
      return;
    }
    const { data: verified, error } = await client.rpc("can_submit_profile_consent");
    if (error) {
      say("Aldersstatus kunne ikke kontrolleres. Funktioner forbliver låst.", "error");
      return;
    }
    if (verified === true) {
      say("Din alder er verificeret. Du kan nu fortsætte med de øvrige særskilte samtykker.", "success");
      startButton.classList.add("hidden");
      return;
    }
    startButton.classList.remove("hidden");
    startButton.disabled = busy;
    say("Din konto mangler uafhængig aldersverifikation. Start MitID-kontrollen her.");
  }

  startButton.addEventListener("click", async () => {
    if (!client || busy) return;
    const { data: sessionData, error: sessionError } = await client.auth.getSession();
    if (sessionError || !sessionData.session?.access_token) {
      say("Log ind igen, før du starter alderskontrollen.", "error");
      return;
    }
    busy = true;
    startButton.disabled = true;
    say("Forbereder MitID-alderkontrollen…");
    try {
      const { data, error } = await client.functions.invoke("age-assurance/start", { body: {} });
      if (error || (!data?.url && data?.alreadyVerified !== true) || (data?.url && !/^[a-f0-9]{64}$/.test(data.state || ""))) {
        say(data?.error || "MitID-alderkontrollen kunne ikke startes. Prøv igen.", "error");
        busy = false;
        startButton.disabled = false;
        return;
      }
      if (data.alreadyVerified === true) {
        busy = false;
        await refresh();
        return;
      }
      const redirect = new URL(data.url);
      if (redirect.protocol !== "https:") throw new Error("Unsafe provider redirect");
      sessionStorage.setItem("dominus_age_state", data.state);
      window.location.assign(redirect.toString());
    } catch {
      sessionStorage.removeItem("dominus_age_state");
      busy = false;
      startButton.disabled = false;
      say("Forbindelsen til MitID fejlede. Kontrollér netværket, og prøv igen.", "error");
    }
  });

  handleReturnStatus();
  document.addEventListener("DOMContentLoaded", refresh);
  if (window.dominusSupabase) {
    window.dominusSupabase.auth.onAuthStateChange(() => window.setTimeout(refresh, 0));
    refresh();
  } else {
    window.setTimeout(refresh, 0);
  }
})();
