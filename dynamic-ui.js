(() => {
  const client = window.dominusSupabase;
  const host = document.getElementById("dynamicContent");
  const status = document.getElementById("dynamicStatus");
  if (!host || !status) return;
  let user = null, ownRole = null, relationships = [], visibleProfiles = [], selectedRelationshipId = null, busy = false;
  let loadSequence = 0;
  const taskLoadSequences = new WeakMap();

  const el = (tag, cls, value) => {
    const n = document.createElement(tag);
    if (cls) n.className = cls;
    if (value !== undefined) n.textContent = value;
    return n;
  };
  const btn = (label, cls, fn) => {
    const n = el("button", cls, label);
    n.type = "button";
    n.addEventListener("click", fn);
    return n;
  };
  const say = (message, kind = "") => {
    status.textContent = message;
    status.className = "notice" + (kind ? " " + kind : "");
  };
  const roleName = role => ({dominant:"Hersker/herskerinde",sub:"Sub",slave:"Slave",switch:"Switch",other:"Andet"}[role] || "Medlem");
  const card = (message) => host.append(el("div","card muted",message));

  async function load() {
    const requestId = ++loadSequence;
    const requestedUserId = user?.id || null;
    host.replaceChildren();
    if (!client) return say("DYNAMIC er ikke forbundet til databasen.","error");
    const {data: sessionData,error: sessionError} = await client.auth.getSession();
    if (sessionError) return say("Loginstatus kunne ikke kontrolleres.","error");
    if (requestId !== loadSequence) return;
    user = sessionData.session?.user || null;
    if (!user) {
      say("Log ind for at bruge DYNAMIC.");
      card("Relationer og opgaver vises, når du er logget ind.");
      return;
    }
    const {data: verified,error: verifyError} = await client.rpc("can_submit_profile_consent");
    if (verifyError || verified !== true) {
      say("DYNAMIC kræver 18+-bekræftelse. Bekræft din 18+-erklæring for at fortsætte.");
      card("Relationer og opgaver er låst, indtil 18+-bekræftelse er gennemført.");
      return;
    }

    const [relResult,ownProfileResult] = await Promise.all([
      client.from("relationships").select("id,initiator_id,invitee_id,status,created_at,accepted_at,ended_at,initiator_relation_role,invitee_relation_role").order("created_at",{ascending:false}).limit(100),
      client.from("profiles").select("role").eq("id",user.id).maybeSingle()
    ]);
    if (requestId !== loadSequence || user?.id !== sessionData.session?.user?.id) return;
    if (relResult.error) {
      say("Relationer kunne ikke hentes lige nu. Prøv igen senere.","error");
      card("DYNAMIC-databasen er endnu ikke klar.");
      return;
    }
    relationships = relResult.data || [];
    ownRole = ownProfileResult.data?.role || null;
    const otherIds = [...new Set(relationships.map(r => r.initiator_id === user.id ? r.invitee_id : r.initiator_id))];
    if (otherIds.length) {
      const peopleResult = await client.from("profiles").select("id,handle,display_name,role,city").in("id",otherIds);
      if (requestId !== loadSequence || user?.id !== sessionData.session?.user?.id) return;
      visibleProfiles = peopleResult.error ? [] : (peopleResult.data || []);
    } else {
      visibleProfiles = [];
    }
    if (requestId !== loadSequence || user?.id !== sessionData.session?.user?.id) return;
    render();
  }

  let relationshipFilter = "all";
  function relationshipRoles(r) {
    return r.initiator_id === user.id
      ? {mine:r.initiator_relation_role||"undefined",other:r.invitee_relation_role||"undefined"}
      : {mine:r.invitee_relation_role||"undefined",other:r.initiator_relation_role||"undefined"};
  }
  function relationshipCategory(r) {
    const roles=relationshipRoles(r);
    if (roles.mine==="dominant" && ["sub","slave"].includes(roles.other)) return "slave";
    if (["sub","slave"].includes(roles.mine) && roles.other==="dominant") return "dominant";
    return "undefined";
  }
  function rolePairForInviteeChoice(choice, proposedInitiatorRole) {
    if (choice==="undefined") return {initiator_relation_role:"undefined",invitee_relation_role:"undefined"};
    if (choice==="dominant") return {
      initiator_relation_role:["sub","slave"].includes(proposedInitiatorRole)
        ? proposedInitiatorRole
        : "slave",
      invitee_relation_role:"dominant"
    };
    return {initiator_relation_role:"dominant",invitee_relation_role:choice};
  }
  function rolePairLabel(initiatorRole,inviteeRole) {
    if (!initiatorRole || initiatorRole==="undefined") return "Ubestemt";
    return roleName(initiatorRole)+" → "+roleName(inviteeRole);
  }
  function render() {
    host.replaceChildren();
    const invitations = relationships.filter(r => r.status === "pending" && r.invitee_id === user.id);
    const sent = relationships.filter(r => ["pending","counter_proposed"].includes(r.status) && r.initiator_id === user.id);
    const active = relationships.filter(r => ["active","paused","ended"].includes(r.status));
    if (!active.some(r => r.id === selectedRelationshipId)) {
      selectedRelationshipId = active[0]?.id || null;
    }
    const roomChooser = el("div","card relationship-room-chooser");
    roomChooser.append(el("span","eyebrow","DOMINUS · RELATIONSRUM"));
    roomChooser.append(el("h3","","Vælg relation"));
    roomChooser.append(el("p","small muted","Hver relation har sit eget regelsæt, sine egne opgaver, sin egen Roulette og sin egen historik."));
    const roomSelect = el("select","relationship-room-select");
    roomSelect.setAttribute("aria-label","Vælg aktiv relation");
    active.forEach(r => {
      const otherId = r.initiator_id === user.id ? r.invitee_id : r.initiator_id;
      const person = visibleProfiles.find(p => p.id === otherId);
      const roles = relationshipRoles(r);
      const stateLabel=r.status==="paused"?"På pause":r.status==="ended"?"Afsluttet":"Aktiv";
      const option = el("option","",(person?.display_name || person?.handle || "Relation")+" · "+roleName(roles.mine)+" · "+stateLabel);
      option.value = r.id;
      roomSelect.append(option);
    });
    roomSelect.value = selectedRelationshipId || "";
    roomSelect.disabled = !active.length;
    roomSelect.addEventListener("change",() => {
      selectedRelationshipId = roomSelect.value || null;
      window.dominusActiveRelationshipId = selectedRelationshipId;
      window.dispatchEvent(new CustomEvent("dominus:relationship-change",{detail:{id:selectedRelationshipId}}));
      render();
    });
    roomChooser.append(roomSelect);
    if (selectedRelationshipId) {
      const current = active.find(r => r.id === selectedRelationshipId);
      const otherId = current.initiator_id === user.id ? current.invitee_id : current.initiator_id;
      const person = visibleProfiles.find(p => p.id === otherId);
      const roles = relationshipRoles(current);
      const roomActions = el("div","row");
      roomActions.append(btn(current.status==="ended"?"Se Roulette-historik":"Åbn Roulette","",() => {
        window.dominusActiveRelationshipId = current.id;
        window.dispatchEvent(new CustomEvent("dominus:relationship-change",{detail:{id:current.id}}));
        document.querySelector('#tabs [data-tab="roulette"]')?.click();
      }));
      roomActions.append(el("span","pill",roleName(roles.mine)+" · "+roleName(roles.other)+" · "+(current.status==="active"?"Aktiv":current.status==="paused"?"På pause":"Afsluttet")));
      roomChooser.append(el("strong","","Relationsrum · "+(person?.display_name || person?.handle || "Relation")));
      roomChooser.append(roomActions);
      window.dominusActiveRelationshipId = selectedRelationshipId;
    }
    host.append(roomChooser);

    host.append(el("h3","section","Invitationer til dig"));
    if (!invitations.length) card("Du har ingen afventende invitationer.");
    invitations.forEach(r => {
      const sender = visibleProfiles.find(p => p.id === r.initiator_id);
      const c = el("div","card");
      c.append(el("strong","",sender?.display_name || sender?.handle || "DOMINUS-medlem"));
      const proposedInitiatorRole=r.initiator_relation_role||"undefined";
      const proposedInviteeRole=r.invitee_relation_role||"undefined";
      c.append(el("p","small muted","Rolleforslag: "+rolePairLabel(proposedInitiatorRole,proposedInviteeRole)));
      c.append(el("p","muted","Tag stilling til forslaget. Du kan godkende det, eller afvise rollefordelingen ved at vælge den modsatte rolle eller ubestemt."));
      const roleLabel=el("label","role-choice-label","Dit valg i relationen");
      const roleChoice=el("select","role-choice-select");
      const compatibleChoices=[
        ["undefined","Jeg vil forblive ubestemt"],
        ["dominant","Jeg vil være hersker/herskerinde"],
        ["slave","Jeg vil være slave"]
      ];
      compatibleChoices.forEach(([value,label])=>{const option=el("option","",label);option.value=value;roleChoice.append(option);});
      const suggested=proposedInviteeRole!=="undefined"
        ? proposedInviteeRole
        : proposedInitiatorRole==="dominant"?"slave"
          : ["sub","slave"].includes(proposedInitiatorRole)?"dominant":"undefined";
      roleChoice.value=suggested;
      roleLabel.append(roleChoice);c.append(roleLabel);
      const actions = el("div","row");
      actions.append(btn("Godkend rollefordelingen", "", () => {
        const chosen=roleChoice.value;
        if(chosen!==proposedInviteeRole) {
          updateRelationship(r.id,"counter_proposed",rolePairForInviteeChoice(chosen,proposedInitiatorRole));
        } else {
          updateRelationship(r.id,"active");
        }
      }));
      actions.append(btn("Foreslå en anden rollefordeling","secondary",() => {
        const chosen=roleChoice.value;
        if(chosen===suggested) {
          say("Vælg en anden rolle eller ubestemt, hvis du vil sende et modforslag.","error");
          return;
        }
        updateRelationship(r.id,"counter_proposed",rolePairForInviteeChoice(chosen,proposedInitiatorRole));
      }));
      actions.append(btn("Afslå helt","secondary",() => updateRelationship(r.id,"declined")));
      c.append(actions); host.append(c);
    });

    host.append(el("h3","section","Dine invitationer"));
    if (!sent.length) card("Du har ingen afventende invitationer sendt.");
    sent.forEach(r => {
      const target = visibleProfiles.find(p => p.id === r.invitee_id);
      const c = el("div","card");
      c.append(el("strong","",target?.display_name || target?.handle || "DOMINUS-medlem"));
      c.append(el("p","muted",r.status==="counter_proposed"
        ? "Modtageren har foreslået en anden rollefordeling. Din godkendelse kræves, før relationen kan blive aktiv."
        : "Afventer den anden parts frivillige svar."));
      if(r.status==="counter_proposed") {
        c.append(el("p","notice","Foreslået fordeling: "+rolePairLabel(r.initiator_relation_role,r.invitee_relation_role)));
        c.append(btn("Godkend modforslag","",() => updateRelationship(r.id,"accept_counter")));
        c.append(btn("Afslå modforslag","secondary",() => updateRelationship(r.id,"declined")));
      } else {
        c.append(btn("Annullér invitation","secondary",() => updateRelationship(r.id,"cancelled")));
      }
      host.append(c);
    });

    host.append(el("h3","section","Dine relationer"));
    if (!active.length) {
      card("Dine accepterede relationer vises her. Send nye forbindelsesanmodninger fra CONNECT.");
    } else {
      const filters = el("div","relationship-filter-bar");
      [["all","Alle"],["slave","Slaver"],["dominant","Herskere"],["undefined","Ubestemt"]].forEach(([value,label]) => {
        const control=btn(label,relationshipFilter===value?"filter-active":"secondary",()=>{
          relationshipFilter=value;
          render();
        });
        control.setAttribute("aria-pressed",String(relationshipFilter===value));
        filters.append(control);
      });
      host.append(filters);
      const groups=[
        ["slave","Slaver"],
        ["dominant","Herskere"],
        ["undefined","Ubestemt"]
      ];
      groups.forEach(([key,label])=>{
        const group=active.filter(r=>relationshipCategory(r)===key);
        if(relationshipFilter!=="all" && relationshipFilter!==key)return;
        if(!group.length)return;
        const section=el("section","relationship-group");
        section.append(el("h4","section",label+" · "+group.length));
        group.forEach(r=>renderRelationship(r,section));
        host.append(section);
      });
      if(relationshipFilter!=="all" && !active.some(r=>relationshipCategory(r)===relationshipFilter)){
        card("Der er ingen relationer i denne kategori endnu.");
      }
    }

    say("DYNAMIC er klar. Alle relationer og opgaver er frivillige og kan afslås eller stoppes.");
  }

  function renderRelationship(r,target=host) {
    const otherId = r.initiator_id === user.id ? r.invitee_id : r.initiator_id;
    const person = visibleProfiles.find(p => p.id === otherId);
    const relationship = el("details","card relationship-card");
    relationship.open = r.id === selectedRelationshipId;
    const heading = el("summary","relationship-summary");
    const identity = el("div","relationship-identity");
    identity.append(el("strong","",person?.display_name || person?.handle || "Din relation"));
    const assignedRoles=relationshipRoles(r);
    const ownRelationRole=assignedRoles.mine;
    const partnerRelationRole=assignedRoles.other;
    identity.append(el("span","small muted",rolePairLabel(r.initiator_relation_role,r.invitee_relation_role)+(person?.city?" · "+person.city:"")));
    heading.append(identity,el("span","pill relationship-state",r.status === "active" ? "AKTIV" : r.status === "paused" ? "SAT PÅ PAUSE" : "AFSLUTTET"));
    relationship.append(heading);
    const body = el("div","relationship-body");
    const actions = el("div","row relationship-actions");
    actions.append(btn(r.status==="ended"?"Se Roulette-historik":"Åbn Roulette","secondary",() => {
      selectedRelationshipId = r.id;
      window.dominusActiveRelationshipId = r.id;
      window.dispatchEvent(new CustomEvent("dominus:relationship-change",{detail:{id:r.id}}));
      document.querySelector('#tabs [data-tab="roulette"]')?.click();
    }));
    if (r.status === "active") actions.append(btn("Sæt på pause","secondary",() => updateRelationship(r.id,"paused")));
    if (r.status === "paused") actions.append(btn("Genoptag","",() => updateRelationship(r.id,"active")));
    if (r.status !== "ended") actions.append(btn("Afslut relation","secondary",() => updateRelationship(r.id,"ended")));
    if (r.status === "ended") body.append(el("p","small muted","Denne relation er afsluttet. Du kan se tidligere opgaver og regelsæt, men ikke oprette eller ændre aftaler."));
    body.append(actions);

    const tasks = el("details","dynamic-accordion");
    const tasksHeading = el("summary","");
    tasksHeading.append(el("strong","","Opgaver"),el("span","small muted","Se og håndtér opgaver"));
    const taskHost = el("div","dynamic-tasks");
    tasks.append(tasksHeading,taskHost);
    body.append(tasks);

    const submissiveAssigneeId = ownRelationRole === "dominant" && ["sub","slave"].includes(partnerRelationRole)
      ? otherId : null;
    if (r.status === "active" && submissiveAssigneeId) {
      const propose = el("details","dynamic-accordion task-create-accordion");
      const submissiveLabel = partnerRelationRole === "sub" ? "Sub" : "Slaven";
      const proposeHeading = el("summary","");
      proposeHeading.append(el("strong","","Foreslå en opgave"),el("span","small muted","Opgaven sendes til "+(submissiveLabel==="Sub"?"Sub":"slaven")+" og kræver accept"));
      const form = document.createElement("form");
      form.className = "dynamic-task-form";
      const actionLabel = el("label","","Konkret handling · obligatorisk");
      const action = el("select");
      const actionGroups = [
        ["Hverdagsopgaver",[
          ["Slaven skal vaske gulvet i det aftalte rum","Vaske gulvet"],
          ["Slaven skal rede sengen og lægge sengetøjet pænt på plads","Rede sengen"],
          ["Slaven skal folde det aftalte tøj og lægge det på plads","Folde tøj"],
          ["Slaven skal gøre det aftalte rum rent og rydde op","Rydde op og gøre rent"],
          ["Slaven skal tørre de aftalte overflader af og efterlade området ryddeligt","Rengøre aftalte overflader"],
          ["Slaven skal klargøre det aftalte område og lægge nødvendige ting frem","Klargøre et aftalt område"],
          ["Slaven skal organisere de aftalte genstande på deres bestemte pladser","Organisere aftalte genstande"],
          ["Slaven skal klargøre det aftalte måltid og dække bord","Klargøre et måltid"]
        ]],
        ["Ritualer og rutiner",[
          ["Slaven skal bruge den aftalte hilsen ved næste fysiske møde","Bruge den aftalte hilsen"],
          ["Slaven skal gennemføre den aftalte morgenrutine og melde afslutning","Gennemføre morgenrutinen"],
          ["Slaven skal gennemføre den aftalte aftenrutine og melde afslutning","Gennemføre aftenrutinen"],
          ["Slaven skal lægge det på forhånd aftalte tøj frem på den valgte plads","Lægge aftalt tøj frem"],
          ["Slaven skal forberede og servere den aftalte alkoholfri drik","Forberede og servere en drik"]
        ]],
        ["Kommunikation og refleksion",[
          ["Slaven skal skrive en kort status med de aftalte punkter","Skrive en status"],
          ["Slaven skal sende en kort afslutningsstatus med resultat og eventuelle spørgsmål","Sende afslutningsstatus"],
          ["Slaven skal skrive en kort refleksion med tre aftalte punkter","Skrive en refleksion"],
          ["Slaven skal formulere ét ønske, én grænse og ét spørgsmål til næste samtale","Formulere ønske, grænse og spørgsmål"],
          ["Slaven skal udarbejde en indkøbsliste med de aftalte varer og mængder","Udarbejde en indkøbsliste"]
        ]],
        ["Planlægning og opfølgning",[
          ["Slaven skal planlægge de aftalte praktiske opgaver i den ønskede rækkefølge","Lave en opgaveplan"],
          ["Slaven skal gennemgå den aftalte tjekliste og markere hvert punkt","Gennemgå en tjekliste"],
          ["Slaven skal udarbejde tre konkrete forslag til en fælles aktivitet","Foreslå tre fælles aktiviteter"],
          [submissiveLabel+" skal udføre en anden konkret handling, som beskrives nedenfor","Anden handling …"]
        ]]
      ];
      actionGroups.forEach(([group,items])=>{
        const optgroup=document.createElement("optgroup");optgroup.label=group;
        items.forEach(([value,label])=>{const option=el("option","",label);option.value=value.startsWith("Slaven skal ")?submissiveLabel+value.slice("Slaven".length):value;optgroup.append(option);});
        action.append(optgroup);
      });
      action.required=true;
      actionLabel.append(action);
      const customLabel=el("label","","Beskriv den konkrete handling");
      const customAction=el("input");
      customAction.maxLength=100;customAction.minLength=5;customAction.placeholder="Fx vaske køkkenbordet eller folde tøjet";customAction.required=false;
      customAction.addEventListener("input",()=>customAction.setCustomValidity(customAction.value.trim().length>=5?"":"Beskriv handlingen med mindst fem tegn."));
      customLabel.append(customAction);
      customLabel.hidden=true;
      const syncCustomAction=()=>{customLabel.hidden=action.value!==submissiveLabel+" skal udføre en anden konkret handling, som beskrives nedenfor";customAction.required=!customLabel.hidden;};
      action.addEventListener("change",syncCustomAction);
      form.addEventListener("reset",()=>window.setTimeout(syncCustomAction,0));
      const completionLabel=el("label","","Hvad skal være opfyldt, før Sub/Slave kan melde opgaven færdig? · obligatorisk");
      const completion=el("input");
      completion.required=true;completion.minLength=10;completion.maxLength=240;completion.placeholder="Fx hele gulvet er vasket, og redskaberne er sat på plads";
      completion.addEventListener("input",()=>completion.setCustomValidity(completion.value.trim().length>=10?"":"Beskriv et tydeligt afslutningskriterium med mindst ti tegn."));
      completionLabel.append(completion);
      const optionsHeading=el("p","small muted task-options-heading","Valgfrie tilvalg – handlingen ovenfor ændres ikke");
      const outfitLabel=el("label","","Påklædning (valgfrit)");
      const outfit=el("input");outfit.maxLength=120;outfit.placeholder="Fx aftalt stuepigekostume";
      outfitLabel.append(outfit);
      const equipmentLabel=el("label","","Remedier (valgfrit)");
      const equipment=el("input");equipment.maxLength=120;equipment.placeholder="Fx handsker eller et aftalt hjælpemiddel";
      equipmentLabel.append(equipment);
      const durationLabel=el("label","","Tidsramme (valgfri)");
      const duration=el("select");
      [["","Ingen fast tidsramme"],["15","15 minutter"],["30","30 minutter"],["45","45 minutter"],["60","1 time"],["90","1 time og 30 minutter"],["120","2 timer"]].forEach(([v,t])=>{const o=el("option","",t);o.value=v;duration.append(o);});
      durationLabel.append(duration);
      const descLabel = el("label","","Supplerende instruktioner (valgfrit)");
      const desc = el("textarea");
      desc.maxLength = 1500; desc.rows = 3; desc.placeholder = "Tilføj kun oplysninger, der er nødvendige for at udføre opgaven sikkert og tydeligt.";
      descLabel.append(desc);
      const modeLabel = el("label","","Hvor gælder opgaven?");
      const mode = el("select");
      [["remote","På afstand"],["in_person","Fysisk møde"],["hybrid","Begge dele"]].forEach(([v,t]) => { const o=el("option","",t);o.value=v;mode.append(o); });
      modeLabel.append(mode);
      const intensityLabel = el("label","","Intensitet");
      const intensity = el("select");
      [["low","Rolig"],["moderate","Mellem"],["high","Høj"]].forEach(([v,t]) => { const o=el("option","",t);o.value=v;intensity.append(o); });
      intensityLabel.append(intensity);
      const dueLabel = el("label","","Frist (valgfri)");
      const due = el("input"); due.type="datetime-local"; due.min=new Date(Date.now()-new Date().getTimezoneOffset()*60000).toISOString().slice(0,16); dueLabel.append(due);
      const consentNote=el("p","small muted task-consent-note","Opgaven er kun et forslag. Modtageren skal acceptere den særskilt, før den udføres, og kan altid afslå eller stoppe.");
      const submit = el("button","","Send opgave til accept"); submit.type="submit";
      form.append(actionLabel,customLabel,completionLabel,optionsHeading,outfitLabel,equipmentLabel,durationLabel,descLabel,modeLabel,intensityLabel,dueLabel,consentNote,submit);
      form.addEventListener("submit", async event => {
        event.preventDefault();
        if (!form.reportValidity() || busy) return;
        if (action.value===submissiveLabel+" skal udføre en anden konkret handling, som beskrives nedenfor" && customAction.value.trim().length<5) { customAction.setCustomValidity("Beskriv handlingen med mindst fem tegn."); customAction.reportValidity(); return; }
        if (completion.value.trim().length<10) { completion.setCustomValidity("Beskriv et tydeligt afslutningskriterium med mindst ti tegn."); completion.reportValidity(); return; }
        busy = true;
        submit.disabled = true;
        const requestedUserId = user?.id;
        let created = false;
        try {
          const {error} = await client.from("relationship_tasks").insert({
            relationship_id:r.id, created_by:user.id, assigned_to:submissiveAssigneeId,
            title:(action.value===submissiveLabel+" skal udføre en anden konkret handling, som beskrives nedenfor" ? submissiveLabel+" skal "+customAction.value.trim() : action.value),
            description:[
              "Gennemførelseskriterium: "+(/^(?:Sub|Slaven)\b/i.test(completion.value.trim()) ? completion.value.trim() : submissiveLabel+" har gennemført opgaven, når "+completion.value.trim()),
              outfit.value.trim() ? "Påklædning: "+outfit.value.trim() : "",
              equipment.value.trim() ? "Remedier: "+equipment.value.trim() : "",
              duration.value ? "Tidsramme: "+duration.options[duration.selectedIndex].text : "",
              desc.value.trim() ? "Supplerende instruktioner: "+desc.value.trim() : ""
            ].filter(Boolean).join("\n\n"),
            mode:mode.value, intensity:intensity.value,
            due_at:due.value ? new Date(due.value).toISOString() : null
          });
          if (user?.id !== requestedUserId) return;
          if (error) {
            const message = error.code === "42501" || error.code === "P0001"
              ? "Opgaven kunne ikke oprettes. Kontrollér, at relationen stadig er aktiv, og at din rolle giver adgang."
              : error.code === "23503" || error.code === "23514"
                ? "Opgaven kunne ikke oprettes, fordi relationens oplysninger har ændret sig. Opdatér siden, og prøv igen."
                : "Opgaven kunne ikke oprettes lige nu. Dine indtastninger er bevaret – prøv igen.";
            say(message,"error");
            return;
          }
          created = true;
        } catch {
          if (user?.id === requestedUserId) {
            say("Opgaven kunne ikke oprettes på grund af en forbindelsesfejl. Dine indtastninger er bevaret – prøv igen.","error");
          }
        } finally {
          busy = false;
          submit.disabled = false;
        }
        if (!created || user?.id !== requestedUserId) return;
        say("Opgaven er sendt. Den anden part skal acceptere den, før den kan gennemføres.","success");
        form.reset();
        propose.open = false;
        await loadTasks(r.id,taskHost,r.status === "active");
      });
      propose.append(proposeHeading,form);
      body.append(propose);
    } else if (r.status === "active") {
      const isSubmissive=["sub","slave"].includes(ownRelationRole);
      body.append(el("p","small muted",isSubmissive && partnerRelationRole==="dominant" ? "Opgaver, som din hersker foreslår til dig, vises her. Du bestemmer selv, om du vil acceptere dem." : "Opgaver kan foreslås, når relationen har en hersker og en Sub/Slave."));
    }
    const rules = el("details","dynamic-accordion ruleset-panel");
    const rulesHeading = el("summary","");
    rulesHeading.append(el("strong","","Regelsæt"),el("span","small muted","Remote og fysisk – hver for sig"));
    const rulesContent = el("div","ruleset-content");
    rules.append(rulesHeading,rulesContent);
    body.append(rules);
    relationship.append(body);
    target.append(relationship);
    loadTasks(r.id,taskHost,r.status === "active");
    if (r.status !== "active") rulesContent.append(el("p","small muted",r.status === "paused" ? "Relationen er på pause. Regelsættet vises kun til læsning, indtil relationen genoptages." : "Relationen er afsluttet. Regelsættet vises som historik."));
    renderRuleset(r,person,otherId,rulesContent);
  }


  const RULESET_BANKS = {
    in_person: [
      ["physical_greeting","Hilsen","Hvordan skal Sub/Slave hilse på Dominant?",["Kysser fødder efter udtrykkeligt ja","Bukker","Nejer","Knæler kort ved hilsen","Giver hånd","Aftalt verbal hilsen","Ingen fast hilsen"]],
      ["physical_arrival","Hjemkomst","Hvordan skal Sub/Slave modtage Dominant ved hjemkomst?",["Går i møde","Afventer ved indgangen","Bruger aftalt hilsen","Afventer instruktion","Ingen fast rutine"]],
      ["physical_farewell","Afsked","Hvordan skal Sub/Slave tage fysisk afsked?",["Bukker eller nejer","Aftalt verbal afsked","Kysser hånd efter udtrykkeligt ja","Almindelig afsked","Ingen fast rutine"]],
      ["physical_public_greeting","Offentligt","Hvordan gælder hilsereglen foran andre?",["Samme hilsen som privat","Diskret hilsen","Kun efter konkret aftale","Almindelig social hilsen"]],
      ["physical_title","Tiltale","Hvordan skal Sub/Slave tiltale Dominant?",["Herre","Herskerinde","Master","Mistress","Sir","Ma'am","Fornavn","Anden aftalt titel"]],
      ["physical_interrupt","Afbrydelser","Må Sub/Slave afbryde Dominant?",["Kun ved akut behov","Beder først om ordet","Ved praktisk behov","Frit","Ingen fast regel"]],
      ["physical_response","Svarform","Hvordan skal Sub/Slave svare på spørgsmål?",["Kort og præcist","Uddybende","Med aftalt tiltale","Almindeligt og respektfuldt"]],
      ["physical_leave_room","Forlade rummet","Skal Sub/Slave give besked før rummet forlades?",["Altid","Ved bestemte situationer","Kun ved fælles aktiviteter","Nej"]],
      ["physical_position","Position","Hvordan placerer Sub/Slave sig, når Dominant sidder?",["Sidder ved siden af","Sidder på en aftalt plads","Sidder på gulvet efter aftale","Afventer instruktion","Ingen fast regel"]],
      ["physical_standing","Stående","Hvordan står Sub/Slave ved samtale?",["Almindelig afslappet stilling","Hænder samlet foran","Hænder bag ryggen","Aftalt position","Ingen fast regel"]],
      ["physical_eye_contact","Øjenkontakt","Hvilken regel gælder for øjenkontakt?",["Fri øjenkontakt","Øjenkontakt under samtale","Afventer invitation","Ingen fast regel"]],
      ["physical_positions","Positioner","Skal bestemte positioner kunne aftales?",["Ja, navngivne positioner","Kun enkelte positioner","Kun efter konkret anmodning","Nej"]],
      ["physical_clothing_authority","Påklædning","Hvordan træffes beslutning om påklædning?",["Sub/Slave vælger selv","Fælles beslutning","Dominant foreslår inden for aftalte rammer","Ingen fast regel"]],
      ["physical_dresscode","Dresscode","Skal der være en dresscode ved fysisk samvær?",["Bestemt farve","Bestemt stil","Aftalte beklædningsdele","Lejlighedsbestemt dresscode","Ingen dresscode"]],
      ["physical_grooming","Fremtoning","Hvilke aftaler ønskes om personlig fremtoning?",["Hygiejne og pleje","Hår og grooming","Fælles aftalte standarder","Ingen særlige krav"]],
      ["physical_daily_tasks","Daglige opgaver","Hvilke praktiske opgaver kan indgå?",["Oprydning","Rengøring","Madlavning","Servering","Praktiske ærinder","Ingen faste opgaver"]],
      ["physical_meals","Måltider","Hvordan foregår fælles måltider?",["Almindelig spisning sammen","Aftalt siddeplads","Sub/Slave hjælper med servering","Fælles aftalt rutine","Ingen fast regel"]],
      ["physical_morning","Morgenrutine","Skal der være et fysisk morgenritual?",["Aftalt morgenhilsen","Klargøring af fælles område","Kort fælles status","Ingen morgenrutine"]],
      ["physical_evening","Aftenrutine","Skal der være et fysisk aftenritual?",["Aftalt afslutningshilsen","Klargøring til næste dag","Kort fælles status","Ingen aftenrutine"]],
      ["physical_schedule","Tidspunkter","Skal opgaver have faste tidspunkter?",["Faste tidspunkter","Fleksible tidsrum","Aftales fra gang til gang","Ingen tidsplan"]],
      ["physical_task_delivery","Opgaveformidling","Hvordan gives fysiske opgaver?",["Mundtligt","Skriftligt i DOMINUS","Fælles planlægning","Anden aftalt metode"]],
      ["physical_task_ack","Bekræftelse","Skal Sub/Slave bekræfte forståelsen af en opgave?",["Altid","Ved større opgaver","Ved uklare opgaver","Nej"]],
      ["physical_task_report","Afslutning","Hvordan meldes en opgave færdig?",["Mundtligt","Skriftligt i DOMINUS","Kort status med gennemførelseskriterium","Ingen fast rapportering"]],
      ["physical_task_problem","Forhindringer","Hvad gør Sub/Slave, hvis en opgave ikke kan udføres?",["Giver straks besked","Foreslår nyt tidspunkt","Foreslår et alternativ","Beder om afklaring"]],
      ["physical_private_ritual","Privat ritual","Skal der være ritualer, når I er alene?",["Faste aftalte ritualer","Kun ved særlige lejligheder","Ritualer aftales fra gang til gang","Ingen ritualer"]],
      ["physical_guests","Gæster","Hvordan gælder regler ved gæster?",["Ingen synlige regler","Diskrete ritualer","Kun efter fælles forhåndsaftale","Almindelig social adfærd"]],
      ["physical_session_end","Afslutning","Hvordan afsluttes fysisk samvær eller en session?",["Verbal afslutning","Aftalt hilsen","Fælles evaluering","Fælles afslutningsritual","Ingen fast rutine"]],
      ["physical_stop_signal","Stop","Hvordan kan en aktivitet stoppes?",["Aftalt stopord","Tydelig håndbevægelse","Begge dele","Stop via DOMINUS"]],
      ["physical_nonverbal_signal","Ikke-verbal signal","Hvilket signal bruges, hvis Sub/Slave ikke kan tale?",["Aftalt håndsignal","Aftalt genstand/signal","Aktiviteten stoppes ved tvivl","Aftales før aktiviteten"]],
      ["physical_aftercare","Efter omsorg","Hvordan følger I op efter fysisk samvær?",["Fast samtale","Kort trivselstjek","Efter behov","Ingen fast rutine"]]
    ],
    remote: [
      ["remote_first_message","Første hilsen","Hvordan indleder Sub/Slave dagens første besked?",["Aftalt titel og hilsen","Fast morgenhilsen","Kort status på dagen","Afventer Dominants besked","Ingen fast hilsen"]],
      ["remote_title","Tiltale","Hvordan tiltaler Sub/Slave Dominant digitalt?",["Herre","Herskerinde","Master","Mistress","Sir","Ma'am","Fornavn","Anden aftalt titel"]],
      ["remote_conversation_end","Afslutning","Hvordan afsluttes en digital samtale?",["Aftalt afslutningshilsen","Tak og aftalt titel","Almindeligt farvel","Ingen fast regel"]],
      ["remote_arrival","Hjemkomst","Skal Sub/Slave give besked, når vedkommende er kommet hjem?",["Altid","På bestemte dage","Kun efter konkret anmodning","Nej"]],
      ["remote_reply_time","Svartid","Hvilken forventning gælder for almindelige beskeder?",["Så snart det er praktisk muligt","Inden for 15 minutter når tilgængelig","Inden for 30 minutter når tilgængelig","Inden for 1 time når tilgængelig","Individuelt aftalt","Ingen fast svartid"]],
      ["remote_unavailable","Utilgængelig","Skal Sub/Slave melde, når vedkommende ikke er tilgængelig?",["Altid","Ved længere fravær","Kun ved aftalte check-ins","Nej"]],
      ["remote_online_hours","Onlinetid","Skal der være faste tidsrum for online tilgængelighed?",["Morgen","Eftermiddag","Aften","Flere aftalte tidsrum","Ingen faste tidsrum"]],
      ["remote_missed_message","Ubesvaret besked","Hvordan håndteres beskeder, der ikke kan besvares straks?",["Svar når det bliver muligt","Oplys forventet svartid","Forklar kort ved næste check-in","Ingen fast procedure"]],
      ["remote_daily_report","Daglig rapport","Skal Sub/Slave sende en daglig statusrapport?",["Hver morgen","Hver aften","Morgen og aften","Bestemte dage","Ingen daglig rapport"]],
      ["remote_report_content","Rapportindhold","Hvad skal en statusrapport indeholde?",["Dagens planer","Udførte opgaver","Humør og trivsel","Praktiske udfordringer","Behov for støtte","Aftalt kombination"]],
      ["remote_report_format","Rapportform","Hvordan afleveres statusrapporten?",["Almindelig besked","Fast skabelon i DOMINUS","Lyd besked","Andet aftalt format"]],
      ["remote_task_report","Opgaverapport","Skal Sub/Slave rapportere, når en digital opgave er udført?",["Altid","Kun bestemte opgaver","Kun efter anmodning","Nej"]],
      ["remote_morning_ritual","Morgenritual","Hvilket online morgenritual ønskes?",["Morgenhilsen","Bekræftelse af dagens planer","Gennemgang af opgaver","Ingen morgenrutine"]],
      ["remote_evening_ritual","Aftenritual","Hvilket online aftenritual ønskes?",["Aftenrapport","Beskrivelse af dagens oplevelse","Bekræftelse af næste dags planer","Afslutningshilsen","Ingen aftenrutine"]],
      ["remote_checkins","Check-ins","Hvor ofte ønskes faste check-ins?",["Dagligt","Flere gange om ugen","Ugentligt","Fleksibelt efter behov","Ingen faste check-ins"]],
      ["remote_message_style","Beskedform","Skal en bestemt tiltaleform bruges i beskeder?",["I alle beskeder","Ved bestemte lejligheder","Kun i særlige samtaler","Nej"]],
      ["remote_task_channel","Opgavekanal","Hvordan modtages digitale opgaver?",["Via DOMINUS","Direkte i chat","Mundtligt via opkald","Flere aftalte kanaler"]],
      ["remote_task_accept","Opgaveaccept","Hvordan bekræftes en opgave?",["Acceptér i DOMINUS","Skriftlig bekræftelse","Mundtlig bekræftelse","Anden aftalt metode"]],
      ["remote_task_proof","Dokumentation","Hvordan dokumenteres gennemførte opgaver?",["Skriftlig tilbagemelding","Dokument eller fil","Billede kun efter konkret accept","Ingen dokumentation"]],
      ["remote_task_deadline","Frist","Hvordan fastsættes frister for digitale opgaver?",["Konkret frist på hver opgave","Aftalte standardfrister","Fleksibelt efter aftale","Ingen faste frister"]],
      ["remote_task_blocked","Forhindringer","Hvad gør Sub/Slave, hvis en digital opgave ikke kan gennemføres?",["Giver besked inden fristen","Foreslår nyt tidspunkt","Forklarer udfordringen","Anmoder om ændring eller annullering"]],
      ["remote_video_rules","Videosamtaler","Skal der gælde særlige regler under videosamtaler?",["Aftalt tiltaleform","Aftalt kameravinkel eller placering","Fast indledning","Ingen særlige regler"]],
      ["remote_video_schedule","Videosamtaler tid","Hvordan planlægges videosamtaler?",["Faste tidspunkter","Efter konkret aftale","Kun når begge er ledige","Ingen faste videosamtaler"]],
      ["remote_profile_status","Digital profil","Skal der være regler for profilbillede eller statusbesked?",["Fælles aftalte ændringer","Kun efter konkret anmodning og accept","Ingen særlige regler"]],
      ["remote_phone_periods","Telefonbrug","Skal der være aftaler om telefonbrug i bestemte perioder?",["Aftalte perioder uden distraktioner","Kun under bestemte onlineaktiviteter","Ingen særlige regler"]],
      ["remote_shared_time","Fælles online tid","Hvor ofte ønskes fælles online stunder?",["Dagligt","Flere gange om ugen","Ugentligt","Efter behov"]],
      ["remote_activity_format","Online aktiviteter","Hvordan planlægges fælles online aktiviteter?",["Fælles aftalt plan","Konkrete forslag, der accepteres særskilt","Begge kan foreslå aktiviteter","Ingen fast plan"]],
      ["remote_video_ritual","Video-ritual","Skal der være ritualer under videosamtaler?",["Faste aftalte ritualer","Kun efter konkret aftale","Ingen ritualer"]],
      ["remote_activity_review","Aktivitetsfeedback","Skal Sub/Slave give tilbagemelding efter en online aktivitet?",["Altid","Efter bestemte aktiviteter","Kun efter anmodning","Nej"]],
      ["remote_stop_signal","Stop","Hvordan stoppes en online aktivitet?",["Aftalt stopord","Tydelig besked","Afbrydelse af opkaldet","Flere af ovenstående"]],
      ["remote_silent_signal","Ikke-verbal stop","Hvilket signal bruges, hvis Sub/Slave ikke kan tale?",["Aftalt håndsignal","Aftalt digitalt signal","Afbrydelse betyder stop","Aftales før aktiviteten"]],
      ["remote_media_requests","Billeder og video","Hvordan håndteres anmodninger om billeder eller video?",["Kun efter konkret accept hver gang","Kun inden for særskilt aftalte rammer","Ingen anmodninger","Nej"]],
      ["remote_availability_limits","Tilgængelighedsgrænser","Hvordan afgrænses digital tilgængelighed?",["Kun inden for aftalte tidsrum","Altid med mulighed for pause","Ingen forventning om konstant tilgængelighed","Individuelt aftalte rammer"]],
      ["remote_privacy","Privatliv","Hvilke regler gælder for deling af private beskeder, billeder og video?",["Intet må deles med andre","Deling kun efter konkret accept fra afsenderen","Ingen skærmbilleder eller videresendelse uden særskilt accept","Deling aftales konkret fra gang til gang"]],
      ["remote_aftercare","Efter omsorg","Hvordan følger I op efter en online aktivitet?",["Fast samtale","Kort trivselstjek","Efter behov","Ingen fast rutine"]]
    ]
  };
  const RULESET_QUESTIONS = [
    ["purpose","Formål","Hvad skal denne del af dynamikken give jer?"],
    ["communication","Kommunikation","Hvordan gives beskeder, og hvordan melder slaven tilbage?"],
    ["expectations","Forventninger","Hvilke forventninger er aftalt – og hvad er ikke en forventning?"],
    ["boundaries","Grænser","Hvilke handlinger, situationer og emner er udelukket?"],
    ["routines","Rutiner","Hvilke faste rutiner ønsker I at aftale?"],
    ["responsibilities","Ansvar","Hvilke konkrete ansvarsområder har hver part?"],
    ["privacy","Privatliv","Hvad må deles, gemmes eller omtales?"],
    ["checkins","Trivsel","Hvordan og hvornår følger I op på, at aftalerne fungerer?"],
    ["review","Evaluering","Hvornår skal reglerne gennemgås og eventuelt ændres?"],
    ["stop_signal","Pause og stop","Hvordan signaleres pause eller stop? Det skal altid respekteres straks."]
  ];
  const RULE_OPTIONS = {
    greeting: {
      remote:["Skriftlig hilsen med aftalt tiltale","Hilsen ved videoopkald","Kort verbal hilsen","Ingen fast hilsen"],
      in_person:["Kysser fødder efter udtrykkeligt ja","Bukker","Nejer","Knæler kort ved hilsen","Giver hånd","Aftalt verbal hilsen","Ingen fast hilsen"]
    },
    form_of_address:["Herskerinden/Herskeren","Fornavn","Aftalt titel"],
    posture:{
      remote:["Bruger aftalt tiltale i skriftlig eller mundtlig kontakt","Er tilgængelig ved aftalt videoopkald","Ingen fast regel"],
      in_person:["Står oprejst ved hilsen","Bukker eller nejer ved hilsen","Afventer aftalt signal om position","Ingen fast regel"]
    },
    checkin:{remote:["Svar inden for aftalt tidsrum i chat","Aftalt kort status ved dagens start og slut","Meld tydeligt, når du ikke er tilgængelig","Ingen fast svartid"],in_person:["Giv en kort verbal status ved ankomst og afgang","Aftalt kort status under samvær","Meld tydeligt, når du har brug for en pause","Ingen fast statusregel"]},
    task_scope:{remote:["Kun konkrete beskeder, digitale opgaver og aftalte videoaktiviteter","Kun opgaver fra godkendte Remote-kategorier","Opgaver aftales enkeltvis i chat eller opkald","Ingen opgaver uden særskilt accept"],in_person:["Kun konkrete fysiske opgaver, der er beskrevet i regelsættet","Kun fysisk service og praktiske opgaver, som er aftalt på forhånd","Fysiske opgaver aftales enkeltvis, før de påbegyndes","Ingen fysisk opgave uden særskilt accept"]}
  };
  const RULE_LABELS = {
    greeting:"Hilsen",
    form_of_address:"Tiltale",
    posture:"Position og fremtoning",
    checkin:"Svar og status",
    task_scope:"Opgaver og rammer"
  };
  function buildRulesetDocument(answers = {}, rules = {}, mode, hideAfterAcceptance, structuredRules = []) {
    const context = mode === "remote" ? "REMOTE · PÅ AFSTAND" : "FYSISK · SAMME STED";
    const concrete = Object.entries(rules)
      .filter(([,value]) => typeof value === "string" && value.trim() && value !== "Ingen særskilt regel aftalt")
      .map(([key,value]) => (RULE_LABELS[key] || key).toUpperCase()+"\\n"+value.trim());
    const notes = RULESET_QUESTIONS.map(([key,label]) => {
      const value = typeof answers[key] === "string" ? answers[key].trim() : "";
      return label.toUpperCase()+"\\n"+(value || "Ingen særskilt aftale angivet");
    });
    const selected = Array.isArray(structuredRules)
      ? structuredRules.filter(rule => rule && typeof rule.label === "string" && typeof rule.value === "string" && rule.value.trim())
      : [];
    return "DOMINUS · FORSLAG TIL REGELSÆT\\n"+context+"\\n\\n"+
      (mode==="in_person" && hideAfterAcceptance ? "VISNING: Efter accept vises regelsættet kun på Dominants enhed.\\n\\n" : "")+
      "KONKRETE REGLER\\n"+(concrete.length ? concrete.join("\\n\\n") : "Ingen grundlæggende regelvalg")+
      "\\n\\nREGLER FRA SPØRGESKEMA\\n"+(selected.length ? selected.map(rule=>rule.label+"\\n"+rule.value.trim()).join("\\n\\n") : "Ingen yderligere valg")+
      "\\n\\nAFTALEGRUNDLAG\\n"+notes.join("\\n\\n")+
      "\\n\\nSAMTYKKE OG STOP\\nDette regelsæt gælder kun for den valgte kontekst. Det er frivilligt og bliver først en fælles aftale, når modtageren har læst og accepteret det. Begge kan altid sige nej, ændre mening eller stoppe. Et stop respekteres straks og udløser aldrig straf. Ingen regel er automatisk samtykke til en ny aktivitet.";
  }
  async function renderRuleset(relationship, person, otherId, relationshipCard) {
    const root=el("div","ruleset-panel");
    relationshipCard.append(root);
    root.append(el("h4","section","Regelsæt (valgfrit)"));
    root.append(el("p","small muted","Opret separate, konkrete regelsæt for Remote og fysisk samvær. Et regelsæt er først aktivt efter modtagerens accept."));
    await renderRulesetMode(relationship,person,otherId,root,"remote");
    await renderRulesetMode(relationship,person,otherId,root,"in_person");
  }
  async function renderRulesetMode(relationship,person,otherId,root,mode) {
    const readOnly = relationship.status !== "active";
    const relationRoles=relationshipRoles(relationship);
    const isDominant=relationRoles.mine==="dominant";
    const isSubmissive=["sub","slave"].includes(relationRoles.mine);
    const partnerIsDominant=relationRoles.other==="dominant";
    const partnerIsSubmissive=["sub","slave"].includes(relationRoles.other);
    const panel=el("details","ruleset-mode");
    panel.open=mode==="remote";
    panel.append(el("summary","",mode==="remote"?"Remote · På afstand":"Fysisk · Samme sted"));
    const host=el("div","ruleset-mode-content");
    panel.append(host);
    root.append(panel);
    const {data,error}=await client.from("relationship_rulesets")
      .select("id,version,created_by,assigned_to,title,answers,questionnaire_answers,structured_rules,concrete_rules,document,status,mode,hide_after_acceptance,created_at")
      .eq("relationship_id",relationship.id).eq("mode",mode)
      .order("version",{ascending:false}).order("created_at",{ascending:false}).limit(20);
    if(error){host.append(el("p","small muted","Regelsættet kunne ikke hentes lige nu. Prøv igen senere."));return;}
    const latest=(data||[])[0]||null;
    if(!latest){
      const {data:requests,error:requestError}=await client.from("relationship_ruleset_requests")
        .select("id,requested_by,requested_from,mode,status,created_at")
        .eq("relationship_id",relationship.id).eq("mode",mode)
        .in("status",["pending","accepted"]).order("created_at",{ascending:false}).limit(5);
      if(requestError){
        host.append(el("p","small muted","Forespørgsler til regelsæt er midlertidigt utilgængelige."));
      }
      if(readOnly){host.append(el("p","small muted","Der findes endnu ikke et regelsæt i denne kategori."));return;}
      const pendingFromMe=(requests||[]).find(q=>q.status==="pending"&&q.requested_by===user.id);
      const pendingToMe=(requests||[]).find(q=>q.status==="pending"&&q.requested_from===user.id);
      const acceptedRequestToMe=(requests||[]).find(q=>q.status==="accepted"&&q.requested_from===user.id);
      const acceptedRequestFromMe=(requests||[]).find(q=>q.status==="accepted"&&q.requested_by===user.id);
      if(pendingToMe && isDominant){
        host.append(el("p","small muted","Din relation har bedt om et "+(mode==="remote"?"Remote":"fysisk")+" regelsæt."));
        const actions=el("div","row");
        actions.append(btn("Accepter forespørgsel","",async()=>{
          if(busy)return;busy=true;
          const {error}=await client.from("relationship_ruleset_requests").update({status:"accepted"}).eq("id",pendingToMe.id);
          busy=false;
          if(error)say("Forespørgslen kunne ikke accepteres.","error");
          else {say("Forespørgslen er accepteret. Du kan nu udarbejde et forslag.","success");await load();}
        }));
        actions.append(btn("Afslå","secondary",async()=>{
          if(busy)return;busy=true;
          const {error}=await client.from("relationship_ruleset_requests").update({status:"declined"}).eq("id",pendingToMe.id);
          busy=false;
          if(error)say("Forespørgslen kunne ikke afslås.","error");else await load();
        }));
        host.append(actions);
      }
      if(pendingFromMe){
        host.append(el("p","small muted","Din forespørgsel afventer svar fra din hersker."));
        host.append(btn("Træk forespørgslen tilbage","secondary",async()=>{
          if(busy)return;busy=true;
          const {error}=await client.from("relationship_ruleset_requests").update({status:"cancelled"}).eq("id",pendingFromMe.id);
          busy=false;
          if(error)say("Forespørgslen kunne ikke trækkes tilbage.","error");else await load();
        }));
      }
      if(isDominant && partnerIsSubmissive){
        host.append(el("p","small muted",acceptedRequestToMe?"Du har accepteret forespørgslen. Udarbejd nu et forslag, som din relation kan gennemgå og acceptere.":"Vælg konkrete regler. DOMINUS samler dem i et forslag, som modtageren kan læse og acceptere."));
        host.append(createRulesetForm(relationship,otherId,null,mode));
      } else if (isSubmissive && partnerIsDominant) {
        if(acceptedRequestFromMe){
          host.append(el("p","small muted","Din hersker har accepteret forespørgslen. Der mangler nu et forslag til gennemgang."));
        } else if(!pendingFromMe && !pendingToMe) {
          host.append(el("p","small muted","Du kan bede din hersker om et "+(mode==="remote"?"Remote":"fysisk")+" regelsæt. Det er en forespørgsel – der gælder ingen regler, før I begge har accepteret."));
          const request=btn("Bed om regelsæt","secondary",async()=>{
            if(busy)return;
            busy=true;request.disabled=true;
            const {error}=await client.from("relationship_ruleset_requests").insert({
              relationship_id:relationship.id,requested_by:user.id,requested_from:otherId,mode
            });
            busy=false;request.disabled=false;
            if(error)say("Forespørgslen kunne ikke sendes. Prøv igen senere.","error");
            else {say("Din forespørgsel er sendt.","success");await load();}
          });
          host.append(request);
        }
      } else host.append(el("p","small muted","Der er endnu ikke oprettet et "+(mode==="remote"?"Remote":"fysisk")+" regelsæt."));
      return;
    }
    const label={draft:"Kladde",proposed:"Afventer accept",changes_requested:"Ændringer ønskes",accepted:"Accepteret",declined:"Afslået",withdrawn:"Trukket tilbage"}[latest.status]||latest.status;
    host.append(el("div","pill","Version "+latest.version+" · "+label));
    const acceptedVersion=(data||[]).find(version=>version.status==="accepted")||null;
    if(latest.status!=="accepted" && acceptedVersion) {
      host.append(el("div","notice success","Gældende regelsæt · version "+acceptedVersion.version));
      const acceptedHidden=acceptedVersion.hide_after_acceptance&&acceptedVersion.created_by!==user.id;
      host.append(acceptedHidden
        ? el("p","small muted","Det gældende fysiske regelsæt er skjult på din enhed efter aftale.")
        : el("pre","ruleset-document",acceptedVersion.document||"Ingen dokumenttekst gemt."));
    }
    if(readOnly){
      const hiddenFromRecipient=latest.status==="accepted"&&latest.hide_after_acceptance&&latest.created_by!==user.id;
      host.append(hiddenFromRecipient?el("p","small muted","Dette regelsæt er skjult på din enhed efter aftale."):el("pre","ruleset-document",latest.document||"Ingen dokumenttekst gemt."));
      return;
    }
    if(latest.created_by===user.id && ["draft","changes_requested"].includes(latest.status)){
      host.append(createRulesetForm(relationship,otherId,latest,mode));
      return;
    }
    const hiddenFromRecipient=latest.status==="accepted"&&latest.hide_after_acceptance&&latest.created_by!==user.id;
    if(hiddenFromRecipient){
      host.append(el("p","small muted","Dette fysiske regelsæt er efter aftale skjult på modtagerens enhed."));
    }else{
      host.append(el("pre","ruleset-document",latest.document));
    }
    if(latest.status==="proposed" && latest.assigned_to===user.id){
      const actions=el("div","row");
      actions.append(btn("Acceptér","",()=>respondRuleset(latest.id,"accepted")));
      actions.append(btn("Bed om ændringer","secondary",()=>respondRuleset(latest.id,"changes_requested")));
      actions.append(btn("Afslå","secondary",()=>respondRuleset(latest.id,"declined")));
      host.append(actions);
    }else if(latest.status==="proposed" && latest.created_by===user.id){
      host.append(el("p","small muted","Afventer modtagerens gennemgang og accept."));
      host.append(btn("Træk forslaget tilbage","secondary",()=>respondRuleset(latest.id,"withdrawn")));
    }else if(latest.status==="accepted"){
      if(latest.hide_after_acceptance && latest.created_by===user.id){
        host.append(el("p","small muted","Modtageren kan ikke længere se dette regelsæt i sin app. Det er kun synligt på din enhed."));
      }
      host.append(el("p","small muted","Begge kan altid stoppe eller bede om en ny aftale. En ny version kræver ny accept."));
      if(latest.created_by===user.id)host.append(btn("Foreslå ny version","secondary",()=>host.append(createRulesetForm(relationship,otherId,null,mode,latest))));
    }else if(["declined","withdrawn"].includes(latest.status) && latest.created_by===user.id){
      host.append(btn("Opret ny version","secondary",()=>host.append(createRulesetForm(relationship,otherId,null,mode,latest))));
    }
  }
  function createRulesetForm(relationship,otherId,existing,mode,seed=null){
    const source=existing||seed;
    const form=document.createElement("form");form.className="ruleset-form";
    const titleLabel=el("label","","Titel på regelsættet");
    const title=el("input");title.required=true;title.maxLength=100;title.value=source?.title||(mode==="remote"?"Remote-regelsæt":"Fysisk regelsæt");titleLabel.append(title);form.append(titleLabel);

    const bank=RULESET_BANKS[mode]||[];
    const bankHeading=el("h4","section",mode==="remote"?"Remote-spørgsmål · på afstand":"Fysiske spørgsmål · samme sted");
    const bankIntro=el("p","small muted","Gennemgå spørgsmålene og vælg de svar, I ønsker at foreslå som konkrete regler. Spørgsmål kan springes over. Et valgt svar er et forslag – ikke en aktiv aftale.");
    form.append(bankHeading,bankIntro);
    const questionControls={};
    const bankGroups=new Map();
    bank.forEach(([id,category,question,options])=>{
      if(!bankGroups.has(category)){const group=el("details","ruleset-question-group");group.open=bankGroups.size===0;const summary=el("summary","",category);const content=el("div","ruleset-question-list");group.append(summary,content);bankGroups.set(category,content);form.append(group);}
      const row=el("div","ruleset-question");
      const label=el("label","",question);
      const select=el("select","ruleset-answer");
      const skip=el("option","","Spring over – ingen regel");skip.value="";select.append(skip);
      options.forEach(value=>{const option=el("option","",value);option.value=value;select.append(option);});
      const customOption=el("option","","Andet – skriv selv");customOption.value="__custom__";select.append(customOption);
      const custom=el("input","ruleset-custom-answer");custom.type="text";custom.maxLength=240;custom.placeholder="Beskriv den konkrete aftale";custom.hidden=true;
      const savedAnswer=source?.questionnaire_answers?.[id]||"";
      const savedCustom=source?.structured_rules?.find(rule=>rule.id===id&&rule.value&&!options.includes(rule.value))?.value||"";
      if(savedCustom){select.value="__custom__";custom.value=savedCustom;}
      else {select.value=options.includes(savedAnswer)?savedAnswer:"";custom.value="";}
      custom.hidden=select.value!=="__custom__";
      custom.required=select.value==="__custom__";
      custom.addEventListener("input",()=>custom.setCustomValidity(custom.value.trim()?"":"Skriv den konkrete regel, eller vælg en anden mulighed."));
      select.addEventListener("change",()=>{
        custom.hidden=select.value!=="__custom__";
        custom.required=select.value==="__custom__";
        custom.setCustomValidity("");
        if(custom.hidden)custom.value="";
      });
      label.append(select);row.append(label,custom);bankGroups.get(category).append(row);
      questionControls[id]={id,category,question,select,custom};
    });

    const baseHeading=el("h4","section","Grundlæggende regelvalg");
    const rules={};
    const baseIntro=el("p","small muted","Disse faste valg sikrer, at de vigtigste områder også kan omsættes til regler i resten af DOMINUS.");
    form.append(baseHeading,baseIntro);
    Object.entries(RULE_OPTIONS).forEach(([key,options])=>{
      const choices=Array.isArray(options)?options:options[mode];
      const label=el("label","ruleset-question",RULE_LABELS[key]);
      const select=el("select","ruleset-answer");
      const neutral=el("option","","Ingen særskilt regel aftalt");neutral.value="Ingen særskilt regel aftalt";select.append(neutral);
      choices.forEach(value=>{const option=el("option","",value);option.value=value;select.append(option);});
      const custom=source?.concrete_rules?.[key];
      if(custom&&!choices.includes(custom)&&custom!=="Ingen særskilt regel aftalt"){const option=el("option","",custom);option.value=custom;select.append(option);}
      select.value=custom||"Ingen særskilt regel aftalt";label.append(select);form.append(label);rules[key]=select;
    });

    const wizardSteps=[...form.querySelectorAll(".ruleset-question")];
    let wizardIndex=0;
    const wizardNav=el("div","ruleset-wizard-nav");
    const wizardProgress=el("div","small muted");
    const previousQuestion=btn("Forrige","secondary",()=>{
      if(wizardIndex>0){wizardIndex--;showWizardStep();}
    });
    const nextQuestion=btn("Næste","",()=>{
      if(wizardIndex<wizardSteps.length-1){wizardIndex++;showWizardStep();}
      else {wizardNav.hidden=true;wizardSteps.forEach(step=>step.hidden=false);preview.click();}
    });
    function showWizardStep(){
      wizardSteps.forEach((step,index)=>step.hidden=index!==wizardIndex);
      bankGroups.forEach(group=>{
        const parent=group.parentElement;
        if(parent?.tagName==="DETAILS") {
          parent.hidden=!group.querySelector(".ruleset-question:not([hidden])");
          parent.open=!parent.hidden;
        }
      });
      wizardProgress.textContent="Spørgsmål "+(wizardIndex+1)+" af "+wizardSteps.length;
      previousQuestion.disabled=wizardIndex===0;
      nextQuestion.textContent=wizardIndex===wizardSteps.length-1?"Gennemgå regelsættet":"Næste";
    }
    wizardNav.append(previousQuestion,wizardProgress,nextQuestion);
    if(wizardSteps.length){form.append(wizardNav);showWizardStep();}

    const hideWrap=el("label","auth-age","Efter accept: vis kun dette fysiske regelsæt på Dominants enhed");
    const hide=document.createElement("input");hide.type="checkbox";hide.checked=source?.hide_after_acceptance===true;hide.disabled=mode!=="in_person";
    hideWrap.prepend(hide);if(mode==="in_person")form.append(hideWrap);

    const getValues=()=>{
      const questionnaire=Object.fromEntries(Object.entries(questionControls).map(([id,c])=>[id,c.select.value==="__custom__"?c.custom.value.trim():c.select.value]));
      const structured=Object.values(questionControls).filter(c=>questionnaire[c.id]).map(c=>({
        id:c.id,category:c.category,label:c.question,value:questionnaire[c.id],scope:mode
      }));
      Object.entries(rules).forEach(([key,control])=>{
        if(control.value && control.value!=="Ingen særskilt regel aftalt"){
          structured.push({id:"base_"+key,category:"Grundlæggende",label:RULE_LABELS[key],value:control.value,scope:mode});
        }
      });
      const summary=Object.fromEntries(RULESET_QUESTIONS.map(([key,label])=>{
        const values=structured.filter(rule=>{
          const category=rule.category.toLowerCase();
          const map={purpose:["hilsen","formål"],communication:["tiltale","kommunikation","svar","besked"],expectations:["forventning","position","påklædning"],boundaries:["stop","privatliv","grænse"],routines:["rutine","ritual","måltid"],responsibilities:["opgave","ansvar","tjeneste"],privacy:["privatliv","billeder","video"],checkins:["status","trivsel","check-in"],review:["evaluering","efter omsorg"],stop_signal:["stop","ikke-verbal signal"]};
          return (map[key]||[]).some(term=>category.includes(term));
        }).map(rule=>rule.label+": "+rule.value);
        return [key,(values.length?values.join("; "):"Ingen yderligere aftale angivet")];
      }));
      return {
        answers:summary,
        questionnaire,
        structured,
        concrete:Object.fromEntries(Object.entries(rules).map(([k,v])=>[k,v.value])),
        hide:mode==="in_person"&&hide.checked
      };
    };
    const preview=btn("Vis regelsættet","secondary",()=>{
      if(!form.reportValidity())return;
      const v=getValues();
      const pre=el("pre","ruleset-document ruleset-preview",buildRulesetDocument(v.answers,v.concrete,mode,v.hide,v.structured));
      form.querySelector(".ruleset-preview")?.remove();form.append(pre);
    });
    const submit=el("button","",existing?.status==="changes_requested"?"Send revideret regelsæt":"Send til gennemgang");submit.type="submit";
    form.append(preview,submit);
    form.addEventListener("submit",async event=>{
      event.preventDefault();if(!form.reportValidity()||busy)return;
      const v=getValues();
      if(!v.structured.length){say("Vælg mindst ét konkret svar i spørgeskemaet, før regelsættet sendes.", "error");return;}
      busy=true;submit.disabled=true;
      const payload={
        title:title.value.trim(),answers:v.answers,questionnaire_answers:v.questionnaire,
        structured_rules:v.structured,concrete_rules:v.concrete,mode,
        hide_after_acceptance:v.hide,
        document:buildRulesetDocument(v.answers,v.concrete,mode,v.hide,v.structured)
      };
      let result;
      if(existing){
        result=await client.from("relationship_rulesets").update({...payload,status:"proposed"}).eq("id",existing.id);
      }else{
        const {data:versions,error:versionError}=await client.from("relationship_rulesets").select("version").eq("relationship_id",relationship.id).order("version",{ascending:false}).limit(1);
        if(versionError){busy=false;submit.disabled=false;say("Versionshistorikken kunne ikke hentes.","error");return;}
        const version=(versions?.[0]?.version||0)+1;
        const inserted=await client.from("relationship_rulesets")
          .insert({relationship_id:relationship.id,version,created_by:user.id,assigned_to:otherId,...payload})
          .select("id").single();
        result=inserted.error?inserted:await client.from("relationship_rulesets")
          .update({status:"proposed"}).eq("id",inserted.data.id);
      }
      busy=false;submit.disabled=false;
      if(result.error){say("Regelsættet kunne ikke gemmes lige nu. Kontrollér forbindelsen, og prøv igen.","error");return;}
      say("Forslaget er sendt. Det er først gældende efter modtagerens accept.","success");await load();
    });
    return form;
  }
  async function respondRuleset(id,nextStatus){
    if(busy)return;
    const promptText=nextStatus==="accepted"?"Accepter dette regelsæt? Det bliver en fælles aftale, men kan altid ændres eller stoppes.":nextStatus==="changes_requested"?"Bed om ændringer? Du kan altid afslå i stedet.":nextStatus==="declined"?"Afslå regelsættet?":"Træk forslaget tilbage?";
    if(!window.confirm(promptText))return;
    busy=true;
    const {data,error}=await client.rpc("respond_relationship_ruleset",{target_ruleset_id:id,target_response:nextStatus});
    busy=false;
    if(error||data!==nextStatus){say("Regelsættets status kunne ikke ændres. Kontrollér, at forslaget stadig afventer dit svar.","error");return;}
    say(nextStatus==="accepted"?"Regelsættet er accepteret.":"Dit svar er registreret.","success");await load();
  }

  async function loadTasks(relationshipId, target, relationshipActive) {
    const requestId=(taskLoadSequences.get(target)||0)+1;
    taskLoadSequences.set(target,requestId);
    const requestedUserId=user?.id;
    target.replaceChildren();
    const {data,error} = await client.from("relationship_tasks")
      .select("id,created_by,assigned_to,title,description,mode,intensity,status,due_at,created_at")
      .eq("relationship_id",relationshipId).order("created_at",{ascending:false}).limit(100);
    if (taskLoadSequences.get(target)!==requestId || user?.id!==requestedUserId || !target.isConnected) return;
    if (error) { target.append(el("p","small muted","Opgaver er midlertidigt utilgængelige. Prøv igen senere.")); return; }
    target.append(el("h4","section","Opgaver"));
    if (!data?.length) { target.append(el("p","small muted","Ingen opgaver endnu.")); return; }
    data.forEach(task => {
      const item = el("div","card task-card");
      item.append(el("strong","task-title",task.title));
      const taskStatus={proposed:"Afventer accept",accepted:"Accepteret",declined:"Afslået",completed:"Gennemført",cancelled:"Annulleret"}[task.status]||task.status;
      const taskMode={remote:"Remote",in_person:"Fysisk",hybrid:"Remote og fysisk"}[task.mode]||task.mode;
      const taskIntensity={low:"Rolig",moderate:"Mellem",high:"Høj"}[task.intensity]||task.intensity;
      item.append(el("div","small muted",taskStatus+" · "+taskMode+" · "+taskIntensity));
      if (task.description) item.append(el("p","muted task-description",task.description));
      if (task.due_at) item.append(el("div","small muted","Frist: " + new Date(task.due_at).toLocaleString("da-DK")));
      const actions = el("div","row");
      if (relationshipActive && task.status === "proposed" && task.assigned_to === user.id) {
        actions.append(btn("Acceptér", "", () => updateTask(task,"accepted",relationshipId,target,relationshipActive)));
        actions.append(btn("Afslå","secondary",() => updateTask(task,"declined",relationshipId,target,relationshipActive)));
      }
      if (relationshipActive && task.status === "proposed" && task.created_by === user.id) actions.append(btn("Annullér","secondary",() => updateTask(task,"cancelled",relationshipId,target,relationshipActive)));
      if (relationshipActive && task.status === "accepted" && task.assigned_to === user.id) actions.append(btn("Markér udført","",() => updateTask(task,"completed",relationshipId,target,relationshipActive)));
      if (relationshipActive && task.status === "accepted" && (task.created_by === user.id || task.assigned_to === user.id)) {
        const cancelLabel = task.assigned_to === user.id ? "Stop opgaven" : "Annullér";
        actions.append(btn(cancelLabel,"secondary",() => updateTask(task,"cancelled",relationshipId,target,relationshipActive)));
      }
      if (actions.childNodes.length) item.append(actions);
      target.append(item);
    });
  }

  async function updateTask(task,nextStatus,relationshipId,target,relationshipActive) {
    if (!relationshipActive) return say("Relationen er ikke aktiv. Opgavehistorik kan kun læses, når relationen er sat på pause eller afsluttet.");
    if (busy || !user || !task || task.relationship_id && task.relationship_id !== relationshipId) return;
    const requestedUserId = user.id;
    const isCreator = task.created_by === requestedUserId;
    const isAssignee = task.assigned_to === requestedUserId;
    const allowed =
      task.status === "proposed" && isAssignee && ["accepted","declined"].includes(nextStatus) ||
      task.status === "proposed" && isCreator && nextStatus === "cancelled" ||
      task.status === "accepted" && isAssignee && nextStatus === "completed" ||
      task.status === "accepted" && (isCreator || isAssignee) && nextStatus === "cancelled";
    if (!allowed) {
      say("Handlingen er ikke tilladt for din rolle eller opgavens aktuelle status.","error");
      return;
    }
    busy = true;
    try {
      const {error} = await client.from("relationship_tasks").update({status:nextStatus})
        .eq("id",task.id).eq("relationship_id",relationshipId).eq("status",task.status);
      if (user?.id !== requestedUserId) return;
      if (error) {
        say("Opgavens status kunne ikke ændres. Kontrollér deltagernes rettigheder og relationens status.","error");
        return;
      }
      say("Opgaven er opdateret.","success");
      await loadTasks(relationshipId,target,relationshipActive);
    } catch {
      if (user?.id === requestedUserId) say("Opgavens status kunne ikke ændres på grund af en forbindelsesfejl.","error");
    } finally {
      busy = false;
    }
  }

  async function invite(inviteeId) {
    if (!user || busy) return;
    const dialog=el("dialog","role-picker-dialog");
    const form=document.createElement("form");form.method="dialog";form.className="role-picker-form";
    form.append(el("h3","","Hvordan ønsker du relationen?"));
    form.append(el("p","small muted","Dit rolleønske er et forslag. Modtageren kan ændre rollefordelingen ved accept."));
    const label=el("label","","Jeg ønsker at være");
    const select=el("select","role-picker-select");
    [["undefined","Ubestemt"],["dominant","Hersker/herskerinde"],["sub","Sub"],["slave","Slave"]].forEach(([value,text])=>{const option=el("option","",text);option.value=value;select.append(option);});
    label.append(select);form.append(label);
    const actions=el("div","row");
    const cancel=btn("Annullér","secondary",()=>dialog.close("cancel"));
    const submit=el("button","","Send invitation");submit.type="submit";
    actions.append(cancel,submit);form.append(actions);dialog.append(form);document.body.append(dialog);
    const choice=await new Promise(resolve=>{
      dialog.addEventListener("close",()=>{const value=dialog.returnValue==="confirm"?select.value:null;dialog.remove();resolve(value);},{once:true});
      form.addEventListener("submit",event=>{event.preventDefault();dialog.returnValue="confirm";dialog.close("confirm");},{once:true});
      dialog.showModal();
    });
    if(choice===null)return;
    const otherRole=choice==="dominant"?"slave":["sub","slave"].includes(choice)?"dominant":"undefined";
    const payload={initiator_id:user.id,invitee_id:inviteeId,initiator_relation_role:choice,invitee_relation_role:otherRole};
    busy=true;
    const {error}=await client.from("relationships").insert(payload);
    busy=false;
    if(error)say("Invitationen kunne ikke sendes. Kontrollér match, 18+-bekræftelse og profilens synlighed.","error");
    else{say("Invitation sendt med dit rolleønske. Modtageren kan acceptere eller ændre det.","success");await load();}
  }

  async function updateRelationship(id,state,rolePair=null) {
    if (!user || busy) return;
    if (state === "ended" && !window.confirm("Afslut relationen? Det kan ikke fortrydes.")) return;
    const current = relationships.find(r=>r.id===id);
    if (!current) return;
    busy = true;
    let error = null;
    if (["active","counter_proposed","accept_counter","declined"].includes(state)) {
      const args={target_relationship_id:id,response:null,chosen_initiator_role:null,chosen_invitee_role:null};
      if(state==="counter_proposed") {
        if(current.status!=="pending" || current.invitee_id!==user.id || !rolePair) {
          busy=false; say("Kun modtageren kan sende et modforslag.","error"); return;
        }
        args.response="counter";
        args.chosen_initiator_role=rolePair.initiator_relation_role;
        args.chosen_invitee_role=rolePair.invitee_relation_role;
      } else if(state==="active") {
        if(current.status!=="pending" || current.invitee_id!==user.id) {
          busy=false; say("Kun modtageren kan acceptere den oprindelige invitation.","error"); return;
        }
        args.response="accept";
      } else if(state==="accept_counter") {
        if(current.status!=="counter_proposed" || current.initiator_id!==user.id) {
          busy=false; say("Kun den oprindelige afsender kan godkende modforslaget.","error"); return;
        }
        args.response="accept_counter";
      } else {
        if(!["pending","counter_proposed"].includes(current.status) || ![current.initiator_id,current.invitee_id].includes(user.id)) {
          busy=false; say("Invitationen kan ikke afslås af denne bruger.","error"); return;
        }
        args.response="decline";
      }
      const result=await client.rpc("respond_to_relationship_invitation",args);
      error=result.error;
    } else {
      const result=await client.from("relationships").update({status:state}).eq("id",id);
      error=result.error;
    }
    busy = false;
    if (error) say("Relationens status kunne ikke ændres.","error");
    else {
      const message = state==="active" || state==="accept_counter" ? "Rollefordelingen er godkendt. Relationen er nu aktiv."
        : state==="counter_proposed" ? "Dit modforslag er sendt og afventer den oprindelige afsenders accept."
        : state==="paused" ? "Relationen er sat på pause."
        : state==="declined" ? "Invitationen er afslået."
        : "Relationen er afsluttet.";
      say(message,"success"); await load();
    }
  }

  window.addEventListener("dominus:relationship-state-change",()=>{ load(); });

  window.addEventListener("dominus:relationship-change",event=>{
    const id=event.detail?.id;
    if(!id || !relationships.some(r=>r.id===id))return;
    if(selectedRelationshipId===id)return;
    selectedRelationshipId=id;
    render();
  });
  client?.auth.onAuthStateChange(() => { loadSequence++; window.setTimeout(load,0); });
  load();
})();
