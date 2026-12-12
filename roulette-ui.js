(() => {
  const client = window.dominusSupabase;
  const categoryHost = document.getElementById("categories");
  const relationshipSelect = document.getElementById("rouletteRelationship");
  const contextSelect = document.getElementById("rouletteContext");
  const displaySelect = document.getElementById("rouletteDisplayMode");
  const spinButton = document.getElementById("wheel");
  const refreshButton = document.getElementById("rouletteRefresh");
  const statusHost = document.getElementById("rouletteStatus");
  const resultHost = document.getElementById("resultArea");
  const historyHost = document.getElementById("rouletteHistory");
  const clothingInput = document.getElementById("rouletteClothing");
  const equipmentInput = document.getElementById("rouletteEquipment");
  const timeframeInput = document.getElementById("rouletteTimeframe");
  const wheel = document.getElementById("wheel");
  if (!categoryHost || !relationshipSelect || !spinButton || !statusHost) return;

  function setWheelLabel(label, hint = "Tryk på hjulet") {
    const title = spinButton.querySelector("strong");
    const helper = spinButton.querySelector("span");
    if (title) title.textContent = label;
    if (helper) helper.textContent = hint;
    spinButton.setAttribute("aria-label", label + ". " + hint);
  }

  const categories = [
    ["discipline","♛","Disciplin","Struktur og udfordringer"],
    ["reward","🎁","Belønning","Forkælelse og privilegier"],
    ["challenge","🔥","Udfordring","Mod og selvkontrol"],
    ["service","♡","Service","Omsorg og tjeneste"],
    ["mental","◉","Mental","Fokus og refleksion"],
    ["competition","🏆","Konkurrence","Spil og små konkurrencer"],
    ["surprise","✦","Overraskelse","Et uventet forslag"]
  ];
  let selected = "discipline";
  let user = null;
  let topOnlyAllowed = false;
  let relationships = [];
  let activeSession = null;
  let busy = false;
  let realtimeChannel = null;
  let realtimeRelationshipId = null;
  let refreshSequence = 0;
  let historySequence = 0;
  let relationshipLoadSequence = 0;

  const el = (tag, cls, value) => {
    const n = document.createElement(tag);
    if (cls) n.className = cls;
    if (value !== undefined) n.textContent = value;
    return n;
  };
  const button = (label, cls, action) => {
    const b = el("button", cls, label);
    b.type = "button";
    b.addEventListener("click", action);
    return b;
  };
  const say = (message, kind = "") => {
    statusHost.textContent = message;
    statusHost.className = "notice" + (kind ? " " + kind : "");
  };
  async function runAction(action, errorMessage) {
    if (busy || !user) return;
    const requestedUserId = user.id;
    busy = true;
    try {
      await action(requestedUserId);
    } catch {
      if (user?.id === requestedUserId) say(errorMessage, "error");
    } finally {
      busy = false;
    }
  }
  const categoryLabel = id => categories.find(c => c[0] === id)?.[2] || id;
  const relationLabel = r => r.otherName || "Aktiv relation";

  function renderCategories() {
    categoryHost.replaceChildren();
    categories.forEach(([id, icon, name, description]) => {
      const b = button("", "category" + (selected === id ? " selected" : ""), () => {
        selected = id;
        const pill = document.getElementById("selectedCategory");
        if (pill) pill.textContent = name.toUpperCase();
        renderCategories();
      });
      b.setAttribute("aria-pressed", selected === id ? "true" : "false");
      b.setAttribute("aria-label", name + ": " + description);
      b.append(el("span","emoji",icon),el("b","",name),el("small","",description));
      categoryHost.append(b);
    });
    const pill = document.getElementById("selectedCategory");
    if (pill) pill.textContent = categoryLabel(selected).toUpperCase();
  }

  async function loadRelationship(relationshipId) {
    const requestId = ++relationshipLoadSequence;
    const requestedUserId = user?.id;
    // Drop the previous relationship's live channel before changing context.
    // This also covers a cleared context (logout, ended relation, or navigation).
    if (realtimeChannel) client.removeChannel(realtimeChannel);
    realtimeChannel = null;
    realtimeRelationshipId = null;
    refreshSequence++;
    historySequence++;
    relationshipSelect.replaceChildren();
    const placeholder = el("option","","Åbn Roulette fra en aktiv chat");
    placeholder.value = "";
    relationshipSelect.append(placeholder);
    relationships = [];
    activeSession = null;
    resultHost.replaceChildren();
    historyHost.replaceChildren();
    if (!client || !user || !relationshipId) {
      spinButton.disabled = true;
      return say("Roulette åbnes fra den anden persons profil i en aktiv chat.");
    }
    try {
      const {data,error} = await client.from("relationships")
        .select("id,initiator_id,invitee_id,initiator_relation_role,invitee_relation_role,status")
        .eq("id",relationshipId).maybeSingle();
      if (requestId !== relationshipLoadSequence || user?.id !== requestedUserId) return;
      if (error || !data || data.status !== "active" || !canAccessRoulette(data)) {
        spinButton.disabled = true;
        setWheelLabel("LÅST","Adgang kan ikke bekræftes");
        return say("Roulette er kun tilgængelig fra en aktiv chat for den styrende part eller begge ubestemte deltagere.","error");
      }
      const otherId = data.initiator_id === user.id ? data.invitee_id : data.initiator_id;
      const {data:profile,error:profileError} = await client.from("profiles")
        .select("id,handle,display_name").eq("id",otherId).maybeSingle();
      if (requestId !== relationshipLoadSequence || user?.id !== requestedUserId) return;
      if (profileError) {
        spinButton.disabled = true;
        return say("Profilen kunne ikke bekræftes. Roulette er låst, indtil du prøver igen.","error");
      }
      relationships = [{...data,otherName:profile?.display_name || profile?.handle || "Din relation"}];
      const option = el("option","",relationships[0].otherName);
      option.value = data.id;
      relationshipSelect.append(option);
      relationshipSelect.value = data.id;
      await updateDisplayAvailability();
      await refresh();
    } catch {
      if (requestId !== relationshipLoadSequence || user?.id !== requestedUserId) return;
      relationships = [];
      spinButton.disabled = true;
      resultHost.replaceChildren();
      historyHost.replaceChildren();
      say("Roulette kunne ikke bekræfte relationen på grund af en forbindelsesfejl.","error");
    }
  }

  function myRoleForRelationship(relationship) {
    if (!relationship || !user) return "undefined";
    return (relationship.initiator_id === user.id ? relationship.initiator_relation_role : relationship.invitee_relation_role) || "undefined";
  }

  function participantWordForSession(session) {
    const relationship = relationships.find(r => r.id === session?.relationship_id);
    return myRoleForRelationship(relationship) === "slave" ? "Slaven" : "Sub";
  }

  function personalizeActivityText(value, session) {
    if (typeof value !== "string" || participantWordForSession(session) !== "Slaven") return value || "";
    return value.replace(/\bSub\b/g, "Slaven");
  }

  function canAccessRoulette(relationship) {
    if (!relationship || !user) return false;
    const myRole = myRoleForRelationship(relationship);
    const otherRole = relationship.initiator_id === user.id
      ? (relationship.invitee_relation_role || "undefined")
      : (relationship.initiator_relation_role || "undefined");
    const bothUndecided = myRole === "undefined" && otherRole === "undefined";
    return bothUndecided || (myRole === "dominant" && ["sub","slave"].includes(otherRole));
  }

  function canStartNewRound(relationship) {
    return relationship?.status === "active" && canAccessRoulette(relationship);
  }

  async function updateDisplayAvailability() {
    topOnlyAllowed = false;
    const option = displaySelect?.querySelector('option[value="top_only"]');
    if (!option) return;
    const relationshipId = relationshipSelect.value;
    const selectedRelationship=relationships.find(r=>r.id===relationshipId);
    const myRelationshipRole = selectedRelationship ? myRoleForRelationship(selectedRelationship) : null;
    const canControlRoulette = selectedRelationship ? canStartNewRound(selectedRelationship) : false;
    if (myRelationshipRole === "dominant" && relationshipId && user) {
      topOnlyAllowed = false;
    }
    if (spinButton) {
      spinButton.disabled = !canControlRoulette;
      spinButton.title = canControlRoulette ? "" : "Kun den styrende part eller en ubestemt rolle kan starte Roulette";
    }
    if (!canControlRoulette && !activeSession) {
      say(selectedRelationship?.status === "paused"
        ? "Relationen er på pause. Roulette er låst, indtil relationen genoptages."
        : "Roulette er kun tilgængelig for den styrende part eller i en ubestemt relation.");
    }
    option.hidden = !topOnlyAllowed;
    if (!topOnlyAllowed && displaySelect.value === "top_only") displaySelect.value = "shared";
    if (contextSelect?.value === "remote") displaySelect.value = "shared";
    if (displaySelect) displaySelect.disabled = contextSelect?.value !== "in_person" || !topOnlyAllowed;
    if (!activeSession) spinButton.setAttribute("aria-label", "Spin – resultatet er privat indtil du vælger levering");
  }

  async function loadHistory(relationshipId) {
    const requestId = ++historySequence;
    const requestedUserId = user?.id;
    historyHost.replaceChildren();
    if (!relationshipId || !user) {
      historyHost.append(el("p","small muted","Vælg en relation for at se historikken."));
      return;
    }
    try {
      const {data,error} = await client.from("roulette_sessions")
        .select("id,category,status,title,description,completion_criteria,duration_minutes,intensity,mode,interaction_mode,display_mode,delivery_mode,local_approved_at,task_sent_at,created_at,resolved_at")
        .eq("relationship_id",relationshipId)
        .order("created_at",{ascending:false}).limit(20);
      if (requestId !== historySequence || user?.id !== requestedUserId || relationshipSelect.value !== relationshipId) return;
      if (error) {
        historyHost.append(el("p","small muted","Historikken kunne ikke hentes. Prøv igen."));
        return;
      }
      if (!data?.length) {
        historyHost.append(el("p","small muted","Ingen tidligere runder i denne relation."));
        return;
      }
      data.forEach(s => {
        const card = el("div","card roulette-history-item");
        card.append(el("strong","",s.title || (categoryLabel(s.category) + " · " + statusLabel(s.status))));
        const contextLabel=s.interaction_mode==="in_person"?"Fysisk":"Remote";
        const visibilityLabel=s.delivery_mode==="local"?" · Kun til dig":s.task_sent_at?" · Sendt i chat":" · Fælles visning";
        card.append(el("div","small muted",new Date(s.created_at).toLocaleString("da-DK") + " · " + contextLabel + visibilityLabel + " · " + statusLabel(s.status)));
        if (s.title) { card.append(el("p","muted",personalizeActivityText(s.description,s))); if (s.completion_criteria) card.append(el("p","small muted","Afslutningskriterium: " + personalizeActivityText(s.completion_criteria,s))); }
        historyHost.append(card);
      });
    } catch {
      if (requestId === historySequence && user?.id === requestedUserId && relationshipSelect.value === relationshipId) {
        historyHost.replaceChildren(el("p","small muted","Historikken kunne ikke hentes på grund af en forbindelsesfejl. Prøv igen."));
      }
    }
  }

  function statusLabel(status) {
    return ({waiting:"Afventer at begge er klar",revealed:"Afventer jeres svar",accepted:"Aktivitet accepteret",declined:"Afslået",cancelled:"Annulleret",stopped:"Stoppet af en deltager"})[status] || status;
  }

  function watchRelationship(relationshipId) {
    if (!client || realtimeRelationshipId === relationshipId) return;
    if (realtimeChannel) client.removeChannel(realtimeChannel);
    realtimeChannel = null;
    realtimeRelationshipId = relationshipId || null;
    if (!relationshipId) return;
    realtimeChannel = client.channel("roulette-" + relationshipId)
      .on("postgres_changes", {
        event: "*",
        schema: "public",
        table: "roulette_sessions",
        filter: "relationship_id=eq." + relationshipId
      }, () => {
        if (!busy && relationshipSelect.value === relationshipId) refresh();
      })
      .subscribe();
  }

  async function refresh() {
    const requestId = ++refreshSequence;
    if (!client || !user) {
      say("Log ind for at bruge rouletten.");
      return;
    }
    const relationshipId = relationshipSelect.value;
    resultHost.replaceChildren();
    if (!relationshipId) {
      activeSession = null;
      say("Vælg en aktiv relation.");
      await loadHistory("");
      return;
    }
    const relation = relationships.find(r => r.id === relationshipId);
    if (!relation) return;
    watchRelationship(relationshipId);
    const {data: sessions,error} = await client.from("roulette_sessions")
      .select("id,relationship_id,created_by,category,status,title,description,completion_criteria,duration_minutes,intensity,mode,interaction_mode,display_mode,delivery_mode,local_approved_at,dominant_approved_at,task_sent_at,task_options,created_at")
      .eq("relationship_id",relationshipId)
      .in("status",["waiting","revealed","accepted"])
      .order("created_at",{ascending:false}).limit(1);
    if (requestId !== refreshSequence || relationshipSelect.value !== relationshipId) return;
    if (error) {
      activeSession = null;
      spinButton.disabled = true;
      setWheelLabel("VENTER", "Status kunne ikke bekræftes");
      resultHost.replaceChildren(el("div","notice error","Den aktuelle Roulette-status kunne ikke bekræftes. Ingen ny aktivitet kan startes, før du har opdateret."));
      say("Roulette kunne ikke hente den aktuelle aktivitet. Prøv igen senere.","error");
      return;
    }
    activeSession = sessions?.[0] || null;
    if (activeSession?.task_options) {
      if (clothingInput) clothingInput.value = activeSession.task_options.clothing || "";
      if (equipmentInput) equipmentInput.value = activeSession.task_options.equipment || "";
      if (timeframeInput) timeframeInput.value = activeSession.task_options.timeframe || "";
    }
    await loadHistory(relationshipId);
    if (requestId !== refreshSequence || relationshipSelect.value !== relationshipId) return;
    if (relation.status !== "active") {
      activeSession = null;
      spinButton.disabled = true;
      setWheelLabel("HISTORIK", "Ingen nye runder");
      say(relation.status === "paused"
        ? "Relationen er på pause. Du kan se tidligere runder, men nye Roulette-aktiviteter er låst."
        : "Relationen er afsluttet. Du kan kun se Roulette-historikken.");
      return;
    }
    if (!activeSession) {
      const privateStop = button("Stop privat fysisk aktivitet", "secondary", async () => {
        if (busy || !window.confirm("Send et stop for en eventuel privat fysisk aktivitet? Det er altid i orden at stoppe.")) return;
        privateStop.disabled = true;
        await runAction(async requestedUserId => {
          const {data,error} = await client.rpc("stop_active_top_only_roulette_session",{target_relationship_id:relationshipId});
          if (user?.id !== requestedUserId) return;
          if (error) return say("Stoppet kunne ikke registreres. Prøv igen, eller sig tydeligt fra direkte.", "error");
          say(data ? "Den private fysiske aktivitet er stoppet." : "Der blev ikke fundet en aktiv privat fysisk aktivitet.");
          await refresh();
        }, "Stoppet kunne ikke registreres på grund af en forbindelsesfejl. Sig tydeligt fra direkte, hvis det haster.");
        privateStop.disabled = false;
      });
      resultHost.append(privateStop);
      say("Klar til en ny runde med " + relationLabel(relation) + ". Vælg Remote eller fysisk. Resultatet er privat for den, der spinner, indtil det aktivt sendes til chatten.");
      spinButton.disabled = !canStartNewRound(relation);
      setWheelLabel(displaySelect?.value === "top_only" ? "PRIVAT SPIN" : "SPIN", "Tryk på hjulet for at starte");
      return;
    }
    spinButton.disabled = false;
    if (activeSession.status === "waiting") {
      const {data: personal,error: personalError} = await client.rpc("get_my_roulette_state",{target_session_id:activeSession.id});
      if (requestId !== refreshSequence || relationshipSelect.value !== relationshipId) return;
      if (personalError) {
        say("Din status kunne ikke hentes. Prøv at opdatere.","error");
        return;
      }
      const state = Array.isArray(personal) ? personal[0] : personal;
      if (state?.is_ready) {
        say("Du er klar. Vi venter på, at den anden deltager også trykker Klar.");
        setWheelLabel("AFVENTER", "Den anden deltager skal også være klar");
        spinButton.disabled = true;
      } else {
        say("En fælles runde er oprettet. Tryk Klar, når du er parat. Resultatet afsløres først, når begge er klar.");
        setWheelLabel("JEG ER KLAR", "Tryk på hjulet, når du er parat");
      }
      resultHost.append(el("div","card", "Kategori: " + categoryLabel(activeSession.category)));
    } else {
      if (activeSession.status === "revealed" && activeSession.display_mode === "shared") {
        if (activeSession.created_by === user?.id) {
          await renderDominantApproval(activeSession);
          say(activeSession.task_sent_at
            ? "Opgaven er sendt til chatten."
            : activeSession.local_approved_at
              ? "Opgaven er godkendt til privat/fysisk brug. Den er stadig kun synlig for dig."
              : "Resultatet er privat for dig. Vælg selv, om du vil sende det til chatten eller beholde det lokalt.");
          setWheelLabel("OPGAVE", "Gennemgå og vælg levering");
          spinButton.disabled = true;
          return;
        }
        if (!activeSession.task_sent_at) {
          renderWaitingForTask(activeSession);
          say("Afsenderen gennemgår resultatet. Opgaven bliver først sendt til chatten, når den er godkendt.");
          setWheelLabel("AFVENTER", "Venter på godkendelse");
          spinButton.disabled = true;
          return;
        }
        await renderSlaveTaskResponse(activeSession);
        say("Du har modtaget en opgave i chatten. Dit svar er frivilligt, og du kan afslå.");
        setWheelLabel("OPGAVE", "Se opgaven og svar");
        spinButton.disabled = true;
        return;
      }
      const {data: personal,error: personalError} = await client.rpc("get_my_roulette_state",{target_session_id:activeSession.id});
      if (requestId !== refreshSequence || relationshipSelect.value !== relationshipId) return;
      if (personalError) {
        say("Din svarstatus kunne ikke hentes. Opdatér status.","error");
        return;
      }
      const state = Array.isArray(personal) ? personal[0] : personal;
      if (activeSession.status === "accepted") {
        say(activeSession.display_mode === "top_only" ? "Privat fysisk resultat – kun synligt på din enhed. Stop altid, hvis en af jer ønsker det." : "Begge har accepteret. Aktiviteten er frivillig hele vejen – begge kan stoppe når som helst.","success");
        renderAccepted(activeSession);
        setWheelLabel("I GANG", "Aktiviteten er frivillig – I kan altid stoppe");
        spinButton.disabled = true;
      } else {
        say("Resultatet er afsløret. Du skal selv acceptere eller afslå – den anden deltagers svar er privat.");
        await renderRevealed(activeSession,state?.my_decision || null);
        setWheelLabel("OPDATÉR", "Tryk for at hente rundens status");
      }
    }
  }

  async function renderDominantApproval(session) {
    resultHost.replaceChildren();
    let review=null;
    let reviewError=false;
    const {data,error}=await client.rpc("get_my_roulette_soft_boundary_review",{
      target_session_id:session.id
    });
    if(activeSession?.id!==session.id) return;
    if(error) reviewError=true;
    else review=data;

    const card=el("div","card result scenario-result");
    card.append(el("span","pill","RESULTAT · "+categoryLabel(session.category).toUpperCase()));
    card.append(el("h2","",session.title||"Aktivitet"));
    card.append(el("p","",personalizeActivityText(session.description,session)));
    if(session.completion_criteria) card.append(el("div","notice","Afslutningskriterium: "+personalizeActivityText(session.completion_criteria,session)));
    card.append(el("p","small muted","◷ "+session.duration_minutes+" min · "+(session.interaction_mode==="in_person"?"Fysisk":"Remote")));

    if(reviewError) {
      card.append(el("div","notice error","Aktiviteten kan ikke godkendes. Den kan overskride en hård grænse, eller relationens/alderskontrollens status er ændret. Du kan afslå resultatet."));
    } else if(review?.required) {
      const reviewCard=el("div","notice");
      reviewCard.append(el("strong","","Aktiviteten berører en eller flere af dine bløde grænser."));
      reviewCard.append(el("p","small","Du skal selv tage stilling til dine egne grænser. Du kan ikke godkende den anden deltagers grænser."));
      const list=el("ul","");
      for(const conflict of (review.conflicts||[])) {
        list.append(el("li","small",
          conflict.attribute_key.replaceAll("_"," ")+": din grænse er "+conflict.boundary_value+
          ", mens aktiviteten er klassificeret som "+conflict.required_value+"."));
      }
      reviewCard.append(list);
      if(review.approved) {
        reviewCard.append(el("p","small success","Din godkendelse af denne konkrete aktivitet udløber "+new Date(review.expires_at).toLocaleTimeString("da-DK")+". Du kan trække den tilbage, indtil opgaven er accepteret."));
        reviewCard.append(button("Træk min godkendelse tilbage","secondary",()=>withdrawSoftBoundary(session)));
      } else {
        reviewCard.append(el("p","small","Et ja gælder kun denne konkrete aktivitet i højst 15 minutter. Det ændrer ikke din grænseprofil og er ikke et generelt samtykke. Du kan trække godkendelsen tilbage før accept og altid stoppe aktiviteten."));
        reviewCard.append(button("Jeg accepterer min egen bløde grænse","",()=>approveSoftBoundary(session)));
      }
      card.append(reviewCard);
    }

    const canDeliver=!reviewError && (!review?.required || review.approved);
    if(session.task_sent_at) {
      card.append(el("div","notice success","Opgaven er sendt til chatten som et forslag. Modtageren skal selv gennemgå sine eventuelle bløde grænser og acceptere."));
    } else {
      card.append(el("div","notice","Resultatet er privat for dig, indtil du vælger levering. At spinne er ikke et samtykke til at udføre opgaven."));
      if(session.interaction_mode==="in_person") card.append(el("p","small muted","Ved privat fysisk brug skal den anden deltager have forklaret opgaven og give et tydeligt mundtligt ja før start."));
      if(canDeliver) {
        if(session.local_approved_at) {
          card.append(el("div","notice success","Godkendt til privat/fysisk brug. Den anden deltager har ikke fået en besked eller notifikation."));
          card.append(button("Send nu til "+relationLabel(relationships.find(r=>r.id===session.relationship_id)),"",()=>approveAndSendTask(session)));
        } else {
          card.append(button("Send til "+relationLabel(relationships.find(r=>r.id===session.relationship_id)),"",()=>approveAndSendTask(session)));
          if(session.interaction_mode==="in_person" && !review?.required) {
            card.append(button("Kun til mig · fysisk fremmøde","secondary",()=>approveLocalTask(session)));
          }
        }
      }
      card.append(button("Afslå resultat","secondary",()=>declineDominantTask(session)));
    }
    resultHost.append(card);
  }

  function renderWaitingForTask(session) {
    resultHost.replaceChildren();
    const card=el("div","card result scenario-result");
    card.append(el("span","pill","AFVENTER GODKENDELSE"));
    card.append(el("h2","",session.title||"Roulette-opgave"));
    card.append(el("p","muted","Afsenderen gennemgår resultatet. Du får en besked i chatten, hvis opgaven bliver godkendt og sendt."));
    card.append(el("div","notice","Du har ikke accepteret noget ved at modtage eller se resultatet. Du kan altid afslå en opgave."));
    resultHost.append(card);
  }

  async function renderSlaveTaskResponse(session) {
    resultHost.replaceChildren();
    const card=el("div","card result scenario-result");
    card.append(el("span","pill","OPGAVE MODTAGET"));
    card.append(el("h2","",session.title||"Roulette-opgave"));
    card.append(el("p","",personalizeActivityText(session.description,session)));
    if(session.completion_criteria) card.append(el("div","notice","Afslutningskriterium: "+personalizeActivityText(session.completion_criteria,session)));
    card.append(el("div","notice","Det er frivilligt at acceptere. Du kan afslå eller stoppe uden straf."));

    let review = null;
    const {data,error}=await client.rpc("get_my_roulette_soft_boundary_review",{
      target_session_id:session.id
    });
    if(activeSession?.id!==session.id) return;
    if(error) {
      card.append(el("div","notice error","Aktiviteten kan ikke godkendes. Den kan overskride en hård grænse, eller relationens/alderskontrollens status er ændret. Du kan afslå opgaven, men ikke acceptere."));
    } else {
      review = data;
      if(review?.required) {
        const reviewCard=el("div","notice");
        reviewCard.append(el("strong","","Denne aktivitet berører en eller flere af dine bløde grænser."));
        reviewCard.append(el("p","small","Du skal selv tage stilling. Den anden deltager kan ikke godkende på dine vegne."));
        const list=el("ul","");
        for(const conflict of (review.conflicts||[])) {
          list.append(el("li","small",
            conflict.attribute_key.replaceAll("_"," ")+": din grænse er "+conflict.boundary_value+
            ", mens aktiviteten er klassificeret som "+conflict.required_value+"."));
        }
        reviewCard.append(list);
        if(review.approved) {
          reviewCard.append(el("p","small success","Du har godkendt denne konkrete aktivitet. Godkendelsen udløber "+new Date(review.expires_at).toLocaleTimeString("da-DK")+". Du kan trække den tilbage, indtil opgaven er accepteret."));
          reviewCard.append(button("Træk min godkendelse tilbage","secondary",()=>withdrawSoftBoundary(session)));
        } else {
          reviewCard.append(el("p","small","Et ja gælder kun denne konkrete aktivitet i højst 15 minutter. Det ændrer ikke din grænseprofil og er ikke et generelt samtykke. Du kan trække godkendelsen tilbage før accept og altid afslå eller stoppe aktiviteten."));
          reviewCard.append(button("Jeg accepterer denne bløde grænse","",()=>approveSoftBoundary(session)));
        }
        card.append(reviewCard);
      }
    }

    if(!error && (!review?.required || review.approved)) {
      card.append(button("Acceptér opgaven","",()=>respondToTask(session,"accepted")));
    }
    card.append(button("Afslå opgaven","secondary",()=>respondToTask(session,"declined")));
    resultHost.append(card);
  }

  async function approveSoftBoundary(session) {
    if(!session || busy) return;
    await runAction(async requestedUserId=>{
      const {error}=await client.rpc("approve_my_roulette_soft_boundary",{
        target_session_id:session.id
      });
      if(user?.id!==requestedUserId) return;
      if(error) return say("Din godkendelse kunne ikke registreres. Opgaven forbliver blokeret.","error");
      say("Din godkendelse gælder kun denne aktivitet og udløber efter højst 15 minutter.","success");
      await refresh();
    },"Din godkendelse kunne ikke registreres på grund af en forbindelsesfejl.");
  }

  async function withdrawSoftBoundary(session) {
    if(!session || busy) return;
    if(!window.confirm("Træk din godkendelse af denne konkrete aktivitet tilbage? Opgaven kan ikke accepteres, før du eventuelt godkender igen.")) return;
    await runAction(async requestedUserId=>{
      const {error}=await client.rpc("withdraw_my_roulette_soft_boundary_approval",{
        target_session_id:session.id
      });
      if(user?.id!==requestedUserId) return;
      if(error) return say("Din godkendelse kunne ikke trækkes tilbage.","error");
      say("Din godkendelse er trukket tilbage. Opgaven er igen blokeret for accept.","success");
      await refresh();
    },"Din godkendelse kunne ikke trækkes tilbage på grund af en forbindelsesfejl.");
  }

  function readTaskOptions() {
    return {
      clothing: (clothingInput?.value || "").trim(),
      equipment: (equipmentInput?.value || "").trim(),
      timeframe: timeframeInput?.value || ""
    };
  }

  async function saveTaskOptions(sessionId) {
    const {error}=await client.rpc("update_dominant_roulette_options",{
      target_session_id:sessionId,target_options:readTaskOptions()
    });
    if(error) throw error;
  }

  async function approveLocalTask(session) {
    if(!session || busy || session.interaction_mode!=="in_person") return;
    if(!window.confirm("Godkend resultatet til privat brug ved fysisk fremmøde? Det bliver kun synligt for dig, og der sendes ingen besked eller notifikation. Du skal forklare opgaven og få et tydeligt mundtligt ja før start.")) return;
    await runAction(async requestedUserId=>{
      await saveTaskOptions(session.id);
      const {error}=await client.rpc("approve_roulette_local_task",{target_session_id:session.id});
      if(user?.id!==requestedUserId) return;
      if(error) return say("Den private opgave kunne ikke godkendes. Prøv igen.","error");
      say("Opgaven er godkendt til privat/fysisk brug. Kun du kan se den.","success");
      await refresh();
    },"Den private opgave kunne ikke godkendes på grund af en forbindelsesfejl.");
  }

  async function approveAndSendTask(session) {
    if(!session || busy) return;
    await runAction(async requestedUserId=>{
      await saveTaskOptions(session.id);
      const {error}=await client.rpc("approve_roulette_and_send_task",{target_session_id:session.id});
      if(user?.id!==requestedUserId) return;
      if(error) {
        if(String(error.message||"").includes("task creator must personally approve")) {
          return say("Din personlige godkendelse mangler eller er udløbet. Gennemgå dine bløde grænser og godkend aktiviteten igen, før du sender den.","error");
        }
        return say("Opgaven kunne ikke sendes. Kontrollér, at chatten er aktiv, og prøv igen.","error");
      }
      say("Opgaven er sendt til chatten som en besked fra dig.","success");
      await refresh();
    },"Opgaven kunne ikke sendes på grund af en forbindelsesfejl.");
  }

  async function declineDominantTask(session) {
    if(!session || busy || !window.confirm("Afslå dette Roulette-resultat? Det bliver ikke sendt til chatten.")) return;
    await runAction(async requestedUserId=>{
      const {error}=await client.rpc("cancel_roulette_session",{target_session_id:session.id});
      if(user?.id!==requestedUserId) return;
      if(error) return say("Resultatet kunne ikke afslås.","error");
      say("Resultatet er afslået og bliver ikke sendt.");
      await refresh();
    },"Resultatet kunne ikke afslås på grund af en forbindelsesfejl.");
  }

  async function respondToTask(session,decision) {
    if(!session || busy) return;
    await runAction(async requestedUserId=>{
      const {data,error}=await client.rpc("respond_to_dominant_roulette_task",{target_session_id:session.id,target_decision:decision});
      if(user?.id!==requestedUserId) return;
      if(error) {
        if(String(error.message||"").includes("must personally approve")) {
          return say("En nødvendig personlig grænsegodkendelse mangler eller er udløbet. Ingen kan acceptere, før alle relevante godkendelser er aktuelle.","error");
        }
        return say("Dit svar kunne ikke gemmes. Opdatér status og prøv igen.","error");
      }
      say(data==="accepted"?"Du har accepteret opgaven. Husk, at du altid kan stoppe.":"Du har afslået opgaven. Ingen skal gennemføre den.",data==="accepted"?"success":"");
      await refresh();
    },"Dit svar kunne ikke gemmes på grund af en forbindelsesfejl.");
  }

  async function renderRevealed(session,myDecision) {
    resultHost.replaceChildren();
    const card = el("div","card result scenario-result");
    card.append(el("span","pill","RESULTAT · " + categoryLabel(session.category).toUpperCase()));
    card.append(el("h2","",session.title || "Aktivitet"));
    card.append(el("p","",personalizeActivityText(session.description,session)));
    if (session.completion_criteria) card.append(el("div","notice","Afslutningskriterium: " + personalizeActivityText(session.completion_criteria,session)));
    card.append(el("p","small muted","◷ " + session.duration_minutes + " min · " + (session.mode === "remote" ? "På afstand" : session.mode === "in_person" ? "Fysisk møde" : "Begge dele") + " · Intensitet: " + (session.intensity === "low" ? "Lav" : "Moderat")));
    card.append(el("div","notice","Et ja til at spinne er ikke et ja til aktiviteten. Begge skal acceptere separat, og begge kan altid stoppe."));

    let boundaryReview = null;
    let boundaryReviewError = false;
    if (session.display_mode === "shared") {
      const reviewResult = await client.rpc("get_my_shared_roulette_soft_boundary_review", {
        target_session_id: session.id
      });
      if (activeSession?.id !== session.id) return;
      boundaryReviewError = !!reviewResult.error;
      boundaryReview = reviewResult.data;
      if (boundaryReviewError) {
        card.append(el("div","notice error","Dine grænser kunne ikke kontrolleres. Aktiviteten er låst, indtil kontrollen lykkes."));
      } else if (boundaryReview?.required) {
        const reviewCard = el("div","notice");
        reviewCard.append(el("strong","","Aktiviteten berører en eller flere af dine bløde grænser."));
        reviewCard.append(el("p","small","Du skal selv tage stilling til dine egne grænser. Den anden deltager kan ikke godkende på dine vegne."));
        const list = el("ul","");
        for (const conflict of (boundaryReview.conflicts || [])) {
          list.append(el("li","small",
            conflict.attribute_key.replaceAll("_"," ") + ": din grænse er " + conflict.boundary_value +
            ", mens aktiviteten er klassificeret som " + conflict.required_value + "."));
        }
        reviewCard.append(list);
        if (boundaryReview.approved) {
          reviewCard.append(el("p","small success","Din godkendelse gælder kun denne aktivitet og udløber " + new Date(boundaryReview.expires_at).toLocaleTimeString("da-DK") + "."));
          reviewCard.append(button("Træk min godkendelse tilbage","secondary",()=>withdrawSharedSoftBoundary(session)));
        } else {
          reviewCard.append(el("p","small","Et ja gælder kun denne konkrete aktivitet i højst 15 minutter. Det ændrer ikke din grænseprofil. Du kan trække godkendelsen tilbage før accept og altid afslå eller stoppe."));
          reviewCard.append(button("Jeg godkender kun min egen grænse","",()=>approveSharedSoftBoundary(session)));
        }
        card.append(reviewCard);
      } else {
        card.append(el("p","small muted","Din grænseprofil er kontrolleret. Ingen af dine bløde grænser kræver særskilt godkendelse for denne aktivitet."));
      }
    }

    const canAccept = !boundaryReviewError && (!boundaryReview?.required || boundaryReview.approved);
    if (session.display_mode === "top_only") {
      card.append(el("div","notice","Dette er et forslag – ikke et automatisk ja. Beskriv aktiviteten præcist, og få et tydeligt mundtligt ja, før du bekræfter. Et nej afslutter runden uden konsekvens."));
      const actions=el("div","row");
      actions.append(button("Bekræft mundtligt ja","",()=>confirmTopOnly("accepted")));
      actions.append(button("Afslå","secondary",()=>confirmTopOnly("declined")));
      card.append(actions);
    } else if (myDecision) {
      card.append(el("p","small muted",myDecision === "accepted" ? "Du har accepteret. Vi venter på den anden deltagers svar." : "Du har afslået denne aktivitet."));
      card.append(button("Opdatér status","secondary",refresh));
    } else {
      const actions = el("div","row");
      if (canAccept) actions.append(button("Acceptér","",() => respond("accepted")));
      actions.append(button("Afslå","secondary",() => respond("declined")));
      card.append(actions);
    }
    card.append(button("Annullér runden","secondary",cancelSession));
    resultHost.append(card);
  }

  async function approveSharedSoftBoundary(session) {
    if (!session || busy) return;
    await runAction(async requestedUserId => {
      const {error} = await client.rpc("approve_my_shared_roulette_soft_boundary", {
        target_session_id: session.id
      });
      if (user?.id !== requestedUserId) return;
      if (error) return say("Din personlige grænsegodkendelse kunne ikke registreres. Aktiviteten forbliver blokeret.", "error");
      say("Din godkendelse er registreret for denne aktivitet alene. Den udløber efter højst 15 minutter.", "success");
      await refresh();
    }, "Din personlige grænsegodkendelse kunne ikke registreres på grund af en forbindelsesfejl.");
  }

  async function withdrawSharedSoftBoundary(session) {
    if (!session || busy || !window.confirm("Træk din personlige godkendelse tilbage? Aktiviteten kan ikke accepteres, før du eventuelt godkender igen.")) return;
    await runAction(async requestedUserId => {
      const {error} = await client.rpc("withdraw_my_roulette_soft_boundary_approval", {
        target_session_id: session.id
      });
      if (user?.id !== requestedUserId) return;
      if (error) return say("Din godkendelse kunne ikke trækkes tilbage.", "error");
      say("Din personlige godkendelse er trukket tilbage.", "success");
      await refresh();
    }, "Din godkendelse kunne ikke trækkes tilbage på grund af en forbindelsesfejl.");
  }

  function renderAccepted(session) {
    resultHost.replaceChildren();
    const card = el("div","card result scenario-result");
    card.append(el("span","pill","AKTIVITET · " + categoryLabel(session.category).toUpperCase()));
    card.append(el("h2","",session.title || "Aktivitet"));
    card.append(el("p","",personalizeActivityText(session.description,session)));
    if (session.completion_criteria) card.append(el("div","notice","Afslutningskriterium: " + personalizeActivityText(session.completion_criteria,session)));
    card.append(el("p","small muted","◷ " + session.duration_minutes + " min · " + (session.mode === "remote" ? "På afstand" : session.mode === "in_person" ? "Fysisk møde" : "Begge dele")));
    card.append(el("div","notice",session.display_mode === "top_only" ? "Privat visning på den styrende parts enhed. Dette er et spontant forslag, ikke en fast regel. Forklar aktiviteten og få et tydeligt mundtligt ja, før den begynder. Den anden deltager behøver ikke telefonen. Et stop udløser aldrig en konsekvens." : "Begge kan stoppe aktiviteten når som helst. Et stop registreres neutralt og udløser aldrig en konsekvens."));
    card.append(button(session.display_mode === "top_only" ? "Registrér stop / mundtligt stop" : "Stop aktiviteten","secondary",stopSession));
    resultHost.append(card);
  }

  async function stopSession() {
    if (!activeSession || busy || activeSession.status !== "accepted") return;
    if (!window.confirm("Stop aktiviteten nu? Det er altid helt i orden at stoppe.")) return;
    const sessionId = activeSession.id;
    await runAction(async requestedUserId => {
      const {error} = await client.rpc("stop_roulette_session",{target_session_id:sessionId});
      if (user?.id !== requestedUserId) return;
      if (error) return say("Aktiviteten kunne ikke stoppes. Prøv at opdatere status.","error");
      activeSession = null;
      say("Aktiviteten er stoppet. Tak fordi I passer på jeres grænser.");
      await refresh();
    }, "Aktiviteten kunne ikke stoppes på grund af en forbindelsesfejl.");
  }

  async function createOrReady() {
    if (!client || !user || busy) return;
    const relationshipId = relationshipSelect.value;
    if (!relationshipId) return say("Vælg først en aktiv relation.");
    const requestedSessionId = activeSession?.id || null;
    const selectedRelationship = relationships.find(r => r.id === relationshipId);
    if (!requestedSessionId && !canStartNewRound(selectedRelationship)) {
      spinButton.disabled = true;
      return say("Roulette er kun tilgængelig for den styrende part eller i en ubestemt relation.");
    }
    const context=contextSelect?.value||"remote";
    await runAction(async requestedUserId => {
      spinButton.disabled = true;
      try {
        if (!requestedSessionId) {
          const {data:sessionId,error}=await client.rpc("create_dominant_roulette_session_with_options",{
            target_relationship_id:relationshipId,target_category:selected,target_mode:context,
            target_options:readTaskOptions()
          });
          if (user?.id !== requestedUserId) return;
          if(error) {
            say(error.code === "23505"
              ? "Der er allerede en åben Roulette-runde i relationen. Opdatér status, eller vent på, at den anden deltager afslutter eller sender sin private runde."
              : "Runden kunne ikke oprettes. Roulette kræver en aktiv, aldersbekræftet relation med en afklaret styrende part eller to ubestemte roller samt en aktivitet i den valgte kontekst.","error");
            return;
          }
          if(wheel){wheel.classList.remove("spinning");void wheel.offsetWidth;wheel.classList.add("spinning");}
          say("Resultatet er trukket og er kun synligt for dig. Vælg selv, om det skal sendes til chatten eller blive privat.","success");
          await refresh();
          return;
        }
        const {error}=await client.rpc("mark_roulette_ready",{target_session_id:requestedSessionId});
        if (user?.id !== requestedUserId) return;
        if(error) {
          say("Din Klar-status kunne ikke gemmes. Kontrollér, at relationen stadig er aktiv.","error");
          return;
        }
        if(wheel){wheel.classList.remove("spinning");void wheel.offsetWidth;wheel.classList.add("spinning");}
        await refresh();
      } finally {
        if (user?.id === requestedUserId) await refresh();
      }
    }, "Roulette kunne ikke gennemføre handlingen på grund af en forbindelsesfejl.");
  }

  async function confirmTopOnly(decision) {
    if(!activeSession || activeSession.display_mode!=="top_only" || busy)return;
    const prompt=decision==="accepted"
      ? "Har du beskrevet aktiviteten præcist og fået et tydeligt mundtligt ja? Bekræft kun, hvis svaret er ja."
      : "Afslå det private forslag? Det afsluttes uden konsekvens.";
    if(!window.confirm(prompt))return;
    const sessionId = activeSession.id;
    await runAction(async requestedUserId => {
      const {error}=await client.rpc("confirm_top_only_roulette_session",{target_session_id:sessionId,target_decision:decision});
      if (user?.id !== requestedUserId) return;
      if(error)return say("Det private resultat kunne ikke opdateres.","error");
      say(decision==="accepted"?"Det mundtlige ja er bekræftet. Stop straks, hvis et stop-signal gives.":"Forslaget er afslået. Ingen konsekvens.","success");
      await refresh();
    }, "Det private resultat kunne ikke opdateres på grund af en forbindelsesfejl.");
  }

  async function respond(decision) {
    if (!activeSession || busy) return;
    const sessionId = activeSession.id;
    await runAction(async requestedUserId => {
      const {data,error} = await client.rpc("respond_roulette",{
        target_session_id:sessionId,target_decision:decision
      });
      if (user?.id !== requestedUserId) return;
      if (error) return say("Dit svar kunne ikke gemmes. Opdatér status og prøv igen.","error");
      if (data === "accepted") say("Begge har accepteret aktiviteten. I kan stadig stoppe når som helst.","success");
      else if (data === "awaiting_other") say("Dit ja er registreret. Vi venter på den anden deltagers svar.");
      else say("Aktiviteten er afslået. Ingen skal gennemføre den.");
      await refresh();
    }, "Dit svar kunne ikke gemmes på grund af en forbindelsesfejl.");
  }

  async function cancelSession() {
    if (!activeSession || busy) return;
    if (!window.confirm("Annullér denne roulette-runde?")) return;
    const sessionId = activeSession.id;
    await runAction(async requestedUserId => {
      const {error} = await client.rpc("cancel_roulette_session",{target_session_id:sessionId});
      if (user?.id !== requestedUserId) return;
      if (error) return say("Runden kunne ikke annulleres.","error");
      activeSession = null;
      say("Runden er annulleret.");
      await refresh();
    }, "Runden kunne ikke annulleres på grund af en forbindelsesfejl.");
  }

  spinButton.addEventListener("click",()=>{
    if(activeSession && activeSession.status!=="waiting"){
      refresh();
      return;
    }
    createOrReady();
  });
  contextSelect?.addEventListener("change",()=>{if(contextSelect.value==="remote" && displaySelect)displaySelect.value="shared";if(displaySelect)displaySelect.disabled=contextSelect.value!=="in_person";if(!activeSession)spinButton.setAttribute("aria-label",displaySelect?.value==="top_only"?"Spin privat – kun den styrende part ser resultatet":"Opret fælles roulette-runde");});
  displaySelect?.addEventListener("change",()=>{if(!activeSession)spinButton.setAttribute("aria-label",displaySelect.value==="top_only"?"Spin privat – kun den styrende part ser resultatet":"Opret fælles roulette-runde");});
  if(displaySelect)displaySelect.disabled=contextSelect?.value!=="in_person";
  async function persistVisibleTaskOptions() {
    if (!activeSession || activeSession.status!=="revealed" || activeSession.task_sent_at || activeSession.created_by!==user?.id) return;
    try {
      await saveTaskOptions(activeSession.id);
      activeSession.task_options=readTaskOptions();
      say("Tilpasningerne er gemt. Du kan fortsætte med at gennemgå opgaven.");
    } catch {
      say("Tilpasningerne kunne ikke gemmes. Prøv igen, før du sender opgaven.","error");
    }
  }
  clothingInput?.addEventListener("change",persistVisibleTaskOptions);
  equipmentInput?.addEventListener("change",persistVisibleTaskOptions);
  timeframeInput?.addEventListener("change",persistVisibleTaskOptions);

  refreshButton?.addEventListener("click",refresh);
  document.getElementById("rouletteClose")?.addEventListener("click",()=>{
    document.getElementById("rouletteDialog")?.close();
  });
  relationshipSelect.addEventListener("change",async()=>{
    activeSession=null;
    window.dominusActiveRelationshipId=relationshipSelect.value||null;
    window.dispatchEvent(new CustomEvent("dominus:relationship-change",{detail:{id:relationshipSelect.value||null}}));
    await updateDisplayAvailability();
    await refresh();
  });
  window.addEventListener("dominus:relationship-state-change",async event=>{
    const id=event.detail?.id;
    if (!relationships.some(r=>r.id===id)) return;
    await loadRelationship(id);
  });

  window.addEventListener("dominus:relationship-change",async event=>{
    const id=event.detail?.id || null;
    const dialog=document.getElementById("rouletteDialog");
    if(!dialog?.open)return;
    if(!id){
      if(relationshipSelect.value || relationships.length) await loadRelationship(null);
      return;
    }
    if(relationships.some(r=>r.id===id))return;
    await loadRelationship(id);
  });
  renderCategories();

  async function init() {
    if (!client) return say("Supabase er ikke konfigureret.");
    const {data,error} = await client.auth.getSession();
    if (error) return say("Loginstatus kunne ikke kontrolleres.");
    user = data.session?.user || null;
    spinButton.disabled = true;
    setWheelLabel("ROULETTE","Åbn fra en aktiv chat");
    if (!user) return say("Log ind for at bruge Roulette.");
    say("Roulette åbnes fra den anden persons profil i en aktiv chat.");
  }

  window.dominusOpenRoulette = async relationshipId => {
    if (!relationshipId || !user) return say("Log ind og åbn Roulette fra en aktiv chat.");
    const dialog = document.getElementById("rouletteDialog");
    if (dialog && !dialog.open) dialog.showModal();
    await loadRelationship(relationshipId);
  };

  window.addEventListener("dominus:roulette-open", event => {
    const relationshipId = event.detail?.id;
    if (relationshipId) window.dominusOpenRoulette(relationshipId);
  });

  document.getElementById("rouletteDialog")?.addEventListener("close",() => {
    relationshipLoadSequence++;
    refreshSequence++;
    historySequence++;
    relationships = [];
    activeSession = null;
    relationshipSelect.replaceChildren(el("option","","Åbn Roulette fra en aktiv chat"));
    resultHost.replaceChildren();
    historyHost.replaceChildren();
    spinButton.disabled = true;
    if (realtimeChannel) client.removeChannel(realtimeChannel);
    realtimeChannel = null;
    realtimeRelationshipId = null;
  });

  client?.auth.onAuthStateChange((_event,session) => {
    const nextUserId=session?.user?.id||null;
    const previousUserId=user?.id||null;
    relationshipLoadSequence++;
    refreshSequence++;
    historySequence++;
    if (nextUserId !== previousUserId) {
      activeSession = null;
      relationships = [];
      relationshipSelect.replaceChildren(el("option","","Åbn Roulette fra en aktiv chat"));
      resultHost.replaceChildren();
      historyHost.replaceChildren();
      if (realtimeChannel) client.removeChannel(realtimeChannel);
      realtimeChannel = null;
      realtimeRelationshipId = null;
      spinButton.disabled = true;
      setWheelLabel("ROULETTE","Åbn fra en aktiv chat");
    }
    user = session?.user || null;
    if (!user) {
      resultHost.replaceChildren();
      historyHost.replaceChildren();
      say("Log ind for at bruge Roulette.");
    } else {
      say("Roulette åbnes fra den anden persons profil i en aktiv chat.");
    }
  });

  init();
})();