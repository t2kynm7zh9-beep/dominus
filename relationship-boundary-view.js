(() => {
  const client = window.dominusSupabase;
  const root = document.getElementById("relationshipBoundaryView");
  const selector = document.getElementById("relationshipBoundarySelect");
  const status = document.getElementById("relationshipBoundaryViewStatus");
  const itemsHost = document.getElementById("relationshipBoundaryViewItems");
  if (!client || !root || !selector || !status || !itemsHost) return;

  const labels = {
    physical_contact: "Fysisk kontakt",
    public_setting: "Offentlige rammer",
    body_exposure: "Kropslig eksponering",
    pain: "Smerte",
    restraint: "Fastholdelse",
    humiliation: "Ydmygelse",
    financial_commitment: "Økonomisk forpligtelse"
  };
  const values = {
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
  let user = null;
  let relationships = [];
  let profiles = new Map();
  let refreshToken = 0;
  let loadToken = 0;

  const say = (message, kind = "") => {
    status.textContent = message;
    status.className = "notice" + (kind ? " " + kind : "");
  };
  const clearItems = () => itemsHost.replaceChildren();
  const currentUser = async () => {
    const { data, error } = await client.auth.getSession();
    if (error) throw error;
    return data.session?.user || null;
  };
  const partnerName = relationship => {
    const partnerId = relationship.initiator_id === user.id
      ? relationship.invitee_id : relationship.initiator_id;
    const profile = profiles.get(partnerId);
    return profile?.display_name || profile?.handle || "Din partner";
  };

  async function loadSelected() {
    const token = ++loadToken;
    clearItems();
    const relationshipId = selector.value;
    if (!relationshipId) {
      say(relationships.length ? "Vælg en aktiv relation for at se en eventuelt delt grænseliste." : "Du har ingen aktive relationer endnu.");
      return;
    }
    const relationship = relationships.find(item => item.id === relationshipId);
    if (!relationship) {
      say("Relationen er ikke længere tilgængelig. Opdatér siden.", "error");
      return;
    }
    say("Kontrollerer, om din partner har delt en aktiv grænseliste…");
    const { data, error } = await client.rpc("get_my_relationship_boundary_list", {
      target_relationship_id: relationshipId
    });
    if (token !== loadToken || !root.isConnected) return;
    if (error) {
      say("Grænselisten kunne ikke indlæses. Kontrollér relationens adgang og 18+-status.", "error");
      return;
    }
    if (!data?.active) {
      say(partnerName(relationship) + " har ikke delt en aktiv grænseliste med dig.");
      return;
    }
    const list = Array.isArray(data.items) ? data.items : [];
    if (!list.length) {
      say(partnerName(relationship) + " har delt en aktiv grænseliste uden registrerede punkter.");
      return;
    }
    const heading = document.createElement("p");
    heading.className = "muted small";
    const updated = data.updated_at ? new Date(data.updated_at).toLocaleString("da-DK") : "";
    heading.textContent = "Delt af " + partnerName(relationship) +
      (data.version ? " · version " + data.version : "") +
      (updated ? " · opdateret " + updated : "");
    itemsHost.append(heading);
    const listElement = document.createElement("dl");
    listElement.className = "boundary-shared-list";
    for (const item of list) {
      const term = document.createElement("dt");
      term.textContent = labels[item.attribute_key] || String(item.attribute_key || "").replaceAll("_", " ");
      const definition = document.createElement("dd");
      definition.textContent = values[item.value] || String(item.value || "");
      listElement.append(term, definition);
    }
    itemsHost.append(listElement);
    say("Din partners delte grænseliste vises kun i denne aktive relation. Den er til information og dialog og blokerer ikke automatisk opgaver.");
  }

  async function refresh() {
    const token = ++refreshToken;
    ++loadToken;
    clearItems();
    selector.replaceChildren(new Option("Indlæser relationer…", ""));
    try {
      user = await currentUser();
      if (token !== refreshToken) return;
      if (!user) {
        relationships = [];
        profiles = new Map();
        selector.replaceChildren(new Option("Log ind for at fortsætte", ""));
        say("Log ind for at se en partners delte grænseliste.");
        return;
      }
      const { data, error } = await client.from("relationships")
        .select("id,initiator_id,invitee_id,status")
        .eq("status", "active")
        .or("initiator_id.eq." + user.id + ",invitee_id.eq." + user.id);
      if (error) throw error;
      if (token !== refreshToken || user?.id !== (await currentUser())?.id) return;
      relationships = data || [];
      const partnerIds = [...new Set(relationships.map(rel =>
        rel.initiator_id === user.id ? rel.invitee_id : rel.initiator_id
      ))];
      if (partnerIds.length) {
        const people = await client.from("profiles")
          .select("id,handle,display_name").in("id", partnerIds);
        // Profile labels are optional; the relationship-scoped RPC remains the
        // authority for access and must still render if a display-name read fails.
        profiles = new Map((people.error ? [] : (people.data || [])).map(person => [person.id, person]));
      } else {
        profiles = new Map();
      }
      if (token !== refreshToken) return;
      selector.replaceChildren(new Option(
        relationships.length ? "Vælg relation…" : "Ingen aktive relationer", ""
      ));
      relationships.forEach(rel => selector.add(new Option(partnerName(rel), rel.id)));
      if (relationships.length) {
        selector.value = relationships[0].id;
        await loadSelected();
      } else {
        say("Du har ingen aktive relationer endnu.");
      }
    } catch {
      if (token === refreshToken) {
        relationships = [];
        profiles = new Map();
        selector.replaceChildren(new Option("Relationer kunne ikke indlæses", ""));
        say("Dine aktive relationer kunne ikke indlæses. Prøv at genindlæse siden.", "error");
      }
    }
  }

  selector.addEventListener("change", loadSelected);
  window.addEventListener("dominus:auth-state-changed", refresh);
  client.auth.onAuthStateChange(() => window.setTimeout(refresh, 0));
  refresh();
})();