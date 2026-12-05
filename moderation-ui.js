(() => {
  const panel = document.getElementById("moderatorPanel");
  if (!panel) return;
  const statusEl = document.getElementById("moderatorStatus");
  const list = document.getElementById("moderatorReports");
  const filter = document.getElementById("moderatorStatusFilter");
  const refreshButton = document.getElementById("moderatorRefresh");
  let client = null;
  let moderator = false;
  let busy = false;

  const say = (message, error = false) => {
    statusEl.textContent = message;
    statusEl.className = "notice" + (error ? " error" : "");
  };
  const node = (tag, className, value) => {
    const item = document.createElement(tag);
    if (className) item.className = className;
    if (value !== undefined) item.textContent = value;
    return item;
  };
  const shortId = value => value ? value.slice(0, 8) : "ukendt";
  const date = value => {
    const parsed = new Date(value);
    return Number.isNaN(parsed.getTime()) ? "Ukendt tidspunkt" : parsed.toLocaleString("da-DK");
  };
  const statusLabel = value => ({
    received: "Modtaget",
    reviewing: "Under behandling",
    resolved: "Afsluttet",
    dismissed: "Afvist"
  }[value] || value);

  function setVisible(value) {
    panel.classList.toggle("hidden", !value);
  }

  async function loadReports() {
    if (!client || !moderator || busy) return;
    busy = true;
    refreshButton.disabled = true;
    list.replaceChildren();
    say("Henter rapporter…");
    try {
      let query = client.from("reports")
        .select("id,reporter_id,reported_user_id,category,details,status,created_at,reviewed_at,resolution_note")
        .order("created_at", {ascending:false})
        .limit(100);
      const selected = filter.value;
      if (selected === "open") query = query.in("status", ["received","reviewing"]);
      else if (selected !== "all") query = query.eq("status", selected);
      const {data,error} = await query;
      if (error) {
        say("Rapporterne kunne ikke indlæses. Kontrollér moderatorrollen og databaseopsætningen.",true);
        return;
      }
      if (!data?.length) {
        say("Ingen rapporter i den valgte visning.");
        return;
      }
      const reportIds = data.map(report => report.id);
      const {data:auditRows,error:auditError} = await client
        .from("report_moderation_events")
        .select("report_id,moderator_id,previous_status,new_status,note,created_at")
        .in("report_id",reportIds)
        .order("created_at",{ascending:true});
      const auditByReport = new Map();
      if (!auditError) {
        for (const event of auditRows || []) {
          const events = auditByReport.get(event.report_id) || [];
          events.push(event);
          auditByReport.set(event.report_id,events);
        }
      }
      for (const report of data) {
        const card = node("article","card moderator-report");
        const heading = node("h4","", report.category.replaceAll("_"," "));
        const meta = node("p","small muted", statusLabel(report.status) + " · " + date(report.created_at));
        const ids = node("p","small muted","Rapportør: " + shortId(report.reporter_id) + " · Indrapporteret bruger: " + shortId(report.reported_user_id));
        const details = node("p","",report.details || "Ingen supplerende beskrivelse.");
        const form = node("form","moderator-report-form");
        const statusLabelEl = node("label","","Ny status");
        const select = node("select");
        for (const [value,label] of [["reviewing","Under behandling"],["resolved","Afslut"],["dismissed","Afvis"]]) {
          const option = node("option","",label);
          option.value = value;
          select.append(option);
        }
        if (report.status === "reviewing") select.value = "reviewing";
        statusLabelEl.append(select);
        const noteLabel = node("label","","Internt notat (valgfrit)");
        const note = node("textarea");
        note.maxLength = 1000;
        note.rows = 3;
        note.placeholder = "Kun til intern sagsbehandling.";
        noteLabel.append(note);
        const submit = node("button","", "Gem afgørelse");
        submit.type = "submit";
        if (["resolved","dismissed"].includes(report.status)) {
          select.disabled = true;
          note.disabled = true;
          submit.disabled = true;
          card.append(node("p","small muted","Sagen er lukket og kan ikke genåbnes."));
        }
        form.append(statusLabelEl,noteLabel,submit);
        form.addEventListener("submit", async event => {
          event.preventDefault();
          if (busy || !moderator) return;
          if (!window.confirm("Registrér status '" + statusLabel(select.value) + "' på denne rapport?")) return;
          busy = true;
          submit.disabled = true;
          const {data,error} = await client.rpc("moderate_report", {
            target_report_id:report.id,
            next_status:select.value,
            moderator_note:note.value.trim() || null
          });
          busy = false;
          submit.disabled = false;
          if (error || data !== true) {
            say("Afgørelsen kunne ikke gemmes. Sagen er ikke markeret som behandlet.",true);
            return;
          }
          say("Afgørelsen er gemt i revisionssporet.");
          await loadReports();
        });
        card.append(heading,meta,ids,details);
        const events = auditByReport.get(report.id) || [];
        if (events.length) {
          const history = node("details","moderator-audit");
          history.append(node("summary","","Revisionsspor (" + events.length + ")"));
          for (const event of events) {
            const eventLine = node("p","small muted",
              statusLabel(event.previous_status) + " → " + statusLabel(event.new_status) +
              " · " + date(event.created_at) + " · Moderator " + shortId(event.moderator_id) +
              (event.note ? " · " + event.note : "")
            );
            history.append(eventLine);
          }
          card.append(history);
        } else if (auditError) {
          card.append(node("p","small muted","Revisionssporet kunne ikke indlæses."));
        }
        card.append(form);
        list.append(card);
      }
      say(data.length + " rapport(er) indlæst. Viser højst 100 ad gangen.");
    } catch {
      say("Der opstod en forbindelsesfejl under indlæsning af rapporter.",true);
    } finally {
      busy = false;
      refreshButton.disabled = false;
    }
  }

  async function checkSession() {
    if (!window.dominusSupabase) {
      setVisible(false);
      return;
    }
    client = window.dominusSupabase;
    const {data,error} = await client.auth.getSession();
    if (error || !data.session?.user) {
      moderator = false;
      setVisible(false);
      return;
    }
    moderator = data.session.user.app_metadata?.role === "moderator";
    setVisible(moderator);
    if (moderator) await loadReports();
  }

  refreshButton.addEventListener("click",loadReports);
  filter.addEventListener("change",loadReports);
  if (window.dominusSupabase) {
    window.dominusSupabase.auth.onAuthStateChange(() => window.setTimeout(checkSession,0));
  }
  window.addEventListener("DOMContentLoaded",checkSession,{once:true});
  checkSession();
})();