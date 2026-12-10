(() => {
  const client = window.dominusSupabase;
  const statusHost = document.getElementById("chatStatus");
  const conversationsHost = document.getElementById("chatConversations");
  const threadHost = document.getElementById("chatThread");
  const invitesHost = document.getElementById("chatMatchInvites");
  if (!statusHost || !invitesHost || !conversationsHost || !threadHost || !client) return;

  let user = null;
  let activePartnerName = "Din relation";
  let activeMyName = "Dig";
  let activeRelationshipData = null, activeControlSettings = null;
  let silenceCountdownTimer = null;
  let conversations = [];
  let selectedId = null;
  let activePartnerId = null;
  let activeRelationshipId = null;
  let activeRelationshipStatus = null;
  let relationshipContextSequence = 0;
  let busy = false;
  let channel = null;
  let loading = false;
  let refreshQueued = false;
  let threadLoadSequence = 0;

  const el = (tag, cls, value) => {
    const n = document.createElement(tag);
    if (cls) n.className = cls;
    if (value !== undefined) n.textContent = value;
    return n;
  };
  const button = (label, cls, fn) => {
    const b = el("button", cls || "", label);
    b.type = "button";
    b.addEventListener("click", fn);
    return b;
  };
  const say = (message, error = false) => {
    statusHost.textContent = message;
    statusHost.classList.toggle("error", error);
  };
  const pair = c => [c.requester_id, c.recipient_id].sort().join(":");
  const otherId = c => c.requester_id === user.id ? c.recipient_id : c.requester_id;
  const personName = id => id === activePartnerId ? activePartnerName : "DOMINUS-medlem";
  const dateLabel = value => {
    try { return new Date(value).toLocaleString("da-DK",{dateStyle:"short",timeStyle:"short"}); }
    catch (_) { return ""; }
  };

  function stopRealtime() {
    if (channel) client.removeChannel(channel);
    channel = null;
    if (silenceCountdownTimer) window.clearInterval(silenceCountdownTimer);
    silenceCountdownTimer = null;
  }

  function startRealtime() {
    if (!user || channel) return;
    channel = client.channel("dominus-chat-" + user.id)
      .on("postgres_changes",{event:"*",schema:"public",table:"chat_conversations"},() => refresh())
      .on("postgres_changes",{event:"INSERT",schema:"public",table:"chat_messages"},payload => {
        if (payload.new && payload.new.conversation_id === selectedId) loadThread(selectedId);
      })
      .on("postgres_changes",{event:"*",schema:"public",table:"relationship_ask_requests"},payload => {
        const row=payload.new||payload.old;
        if(row?.relationship_id===activeRelationshipId&&selectedId)loadThread(selectedId);
      })
      .subscribe();
  }

  async function refresh() {
    if (loading) {
      refreshQueued = true;
      return;
    }
    loading = true;
    try {
      const {data: sessionData,error: sessionError} = await client.auth.getSession();
      if (sessionError) {
        say("Chat-login kunne ikke kontrolleres.",true);
        return;
      }
      const nextUser = sessionData.session?.user || null;
      if (user?.id !== nextUser?.id) {
        stopRealtime();
        selectedId = null;
        threadLoadSequence++;
        conversations = [];
        invitesHost.replaceChildren();
        conversationsHost.replaceChildren();
        threadHost.replaceChildren();
      }
      user = nextUser;
      if (!user) {
        stopRealtime();
        conversations = [];
        selectedId = null;
        invitesHost.replaceChildren();
        conversationsHost.replaceChildren();
        threadHost.replaceChildren();
        say("Log ind for at bruge chat. Når I begge accepterer en relation, åbnes chatten automatisk.");
        return;
      }

      const requestedUserId = user.id;
      const conversationResult = await client.from("chat_conversations")
        .select("id,requester_id,recipient_id,relationship_id,status,created_at,responded_at,closed_at")
        .order("created_at",{ascending:false}).limit(100);
      if (user?.id !== requestedUserId) return;
      if (conversationResult.error) {
        say("Chat kunne ikke indlæses. Kontrollér 18+-bekræftelse, samtykke og databaseopsætning.",true);
        conversationsHost.replaceChildren();
        threadHost.replaceChildren();
        return;
      }
      conversations = conversationResult.data || [];
      if (selectedId && !conversations.some(c => c.id === selectedId && c.relationship_id === activeRelationshipId && (c.status === "active" || (c.status === "closed" && activeRelationshipStatus === "ended")))) selectedId = null;
      startRealtime();
      renderMatches();
      renderConversations();
      const currentRelationshipId = window.dominusActiveRelationshipId || null;
      if (currentRelationshipId !== activeRelationshipId) await setRelationshipContext(currentRelationshipId);
      if (selectedId) await loadThread(selectedId);
      else renderEmptyThread();
      if (user?.id === requestedUserId) say("Chat er klar. I kan skrive sammen, så snart relationen er accepteret.");
    } catch {
      say("Chat kunne ikke opdateres på grund af en forbindelsesfejl. Prøv igen.",true);
    } finally {
      loading = false;
      if (refreshQueued) {
        refreshQueued = false;
        window.setTimeout(() => refresh(),0);
      }
    }
  }

  function renderMatches() {
    invitesHost.replaceChildren();
    if (!activeRelationshipId || activeRelationshipStatus !== "active" || !activePartnerId) {
      invitesHost.append(el("div","card muted","Vælg en aktiv relation i CONNECT for at starte en privat chat."));
      return;
    }
    const card = el("article","card chat-invite-card");
    card.append(el("h3","",activePartnerName));
    card.append(el("p","small muted","Chatten hører automatisk til jeres accepterede relation. I kan skrive sammen med det samme – der kræves ingen særskilt chatinvitation."));
    const existing = conversations.find(c =>
      c.relationship_id === activeRelationshipId &&
      pair(c) === [user.id,activePartnerId].sort().join(":") &&
      ["pending","active"].includes(c.status)
    );
    if (!existing) {
      card.append(el("p","small muted","Samtalen oprettes automatisk, når relationen er accepteret. Opdatér om et øjeblik, hvis den endnu ikke vises."));
    } else {
      card.append(el("p","small muted",existing.status === "active" ? "Jeres chat er åben." :
        existing.requester_id === user.id ? "Ældre chatinvitation afventer svar." : "Du har en ældre chatinvitation, der afventer dit svar."));
    }
    invitesHost.append(card);
  }

  function renderConversations() {
    conversationsHost.replaceChildren();
    const visibleConversations = activeRelationshipId
      ? conversations.filter(c => c.relationship_id === activeRelationshipId && (!activePartnerId || otherId(c) === activePartnerId) && (c.status !== "closed" || activeRelationshipStatus === "ended"))
      : [];
    if (!visibleConversations.length) {
      conversationsHost.append(el("div","card muted",activePartnerId ? "Chatten oprettes automatisk ved accepteret relation. Prøv at opdatere om et øjeblik." : "Vælg en relation for at se jeres chatsamtaler."));
      return;
    }
    for (const c of visibleConversations) {
      const card = el("article","card chat-conversation");
      card.dataset.onlineUserId = otherId(c);
      const name = personName(otherId(c));
      const state = c.status === "active" ? (activeRelationshipStatus === "active" ? "Aktiv samtale" : "Samtale – kun historik") :
        c.status === "pending" ? (c.recipient_id === user.id
          ? (activeRelationshipStatus === "paused" ? "Afventer dit svar · relation på pause" : "Afventer dit svar")
          : "Invitation sendt") :
        c.status === "declined" ? "Invitation afslået" : "Samtale lukket";
      card.append(el("h3","",name));
      card.append(el("div","small muted",state + " · " + dateLabel(c.created_at)));
      const actions = el("div","chat-actions");
      if (c.status === "pending" && c.recipient_id === user.id) {
        // A paused relationship is read-only: the recipient may dismiss an
        // outstanding invitation, but cannot open a new chat until resumed.
        if (activeRelationshipStatus === "active") {
          actions.append(button("Acceptér invitation", "", () => updateConversation(c.id,"active")));
        }
        if (["active","paused"].includes(activeRelationshipStatus)) {
          actions.append(button("Afslå","secondary",() => updateConversation(c.id,"declined")));
        }
      } else if (c.status === "pending" && c.requester_id === user.id) {
        actions.append(button("Træk invitation tilbage","secondary",() => updateConversation(c.id,"closed")));
      } else if (c.status === "active") {
        const relationshipActive = activeRelationshipStatus === "active";
        actions.append(button(
          selectedId === c.id ? (relationshipActive ? "Samtale åben" : "Historik åben") : (relationshipActive ? "Åbn chat" : "Se historik"),
          "",
          () => { selectedId = c.id; loadThread(c.id); renderConversations(); }
        ));
        if (relationshipActive) actions.append(button("Luk samtale","secondary",() => updateConversation(c.id,"closed")));
      } else if (c.status === "closed" && c.relationship_id === activeRelationshipId && activeRelationshipStatus === "ended") {
        actions.append(button(selectedId === c.id ? "Historik åben" : "Se historik","secondary",() => { selectedId = c.id; loadThread(c.id); renderConversations(); }));
      }
      if (actions.childNodes.length) card.append(actions);
      conversationsHost.append(card);
    }
  }

  async function setRelationshipContext(relationshipId,partnerId = null) {
    const sequence = ++relationshipContextSequence;
    const requestedUserId = user?.id || null;
    activePartnerId = null;
    activePartnerName = "Din relation";
    activeMyName = "Dig";
    activeRelationshipData = null;
    activeControlSettings = null;
    activeRelationshipStatus = null;
    activeRelationshipId = null;
    selectedId = null;
    threadLoadSequence++;
    threadHost.replaceChildren();
    try {
      if (relationshipId) {
        const {data,error} = await client.from("relationships")
          .select("initiator_id,invitee_id,status,initiator_relation_role,invitee_relation_role,dominant_display_name,submissive_display_name,submissive_message_limit,submissive_silenced_until").eq("id",relationshipId).maybeSingle();
        if (sequence !== relationshipContextSequence || user?.id !== requestedUserId) return;
        if (error || !data || !requestedUserId || ![data.initiator_id,data.invitee_id].includes(requestedUserId)) {
          say("Den valgte relation kunne ikke bekræftes. Chatten er låst, indtil relationen kan kontrolleres.",true);
          renderMatches();
          renderConversations();
          renderEmptyThread();
          return;
        }
        const verifiedPartnerId = data.initiator_id === requestedUserId ? data.invitee_id : data.initiator_id;
        if (partnerId && partnerId !== verifiedPartnerId) {
          say("Modparten stemmer ikke med den valgte relation. Chatten er låst, indtil relationen vælges igen.",true);
          renderMatches();
          renderConversations();
          renderEmptyThread();
          return;
        }
        activePartnerId = verifiedPartnerId;
        activeRelationshipStatus = data.status;
        const {data: partnerProfile,error: profileError} = await client.from("profiles")
          .select("display_name,handle").eq("id",verifiedPartnerId).maybeSingle();
        if (sequence !== relationshipContextSequence || user?.id !== requestedUserId) return;
        if (profileError) {
          activePartnerId = null;
          activeRelationshipStatus = null;
          say("Modpartens profil kunne ikke bekræftes. Chatten er låst, indtil du prøver igen.",true);
          renderMatches();
          renderConversations();
          renderEmptyThread();
          return;
        }
        const myRole=data.initiator_id===requestedUserId?data.initiator_relation_role:data.invitee_relation_role;
        const fallbackName=partnerProfile?.display_name||partnerProfile?.handle||"Din relation";
        activePartnerName=myRole==="dominant"
          ? (data.submissive_display_name||fallbackName)
          : ["sub","slave"].includes(myRole)
            ? (data.dominant_display_name||fallbackName)
            : fallbackName;
        activeMyName=myRole==="dominant"
          ? (data.dominant_display_name||"Den styrende part")
          : ["sub","slave"].includes(myRole)
            ? (data.submissive_display_name||"Slave")
            : "Dig";
        activeRelationshipData=data;
        const {data:controlSettings,error:controlSettingsError}=await client.rpc("get_relationship_control_settings",{target_relationship_id:relationshipId});
        if(sequence!==relationshipContextSequence||user?.id!==requestedUserId)return;
        activeControlSettings=controlSettingsError?null:controlSettings;
        activeRelationshipId = relationshipId;
      }
      if (sequence !== relationshipContextSequence || user?.id !== requestedUserId) return;
      renderMatches();
      renderConversations();
      const activeConversation = activePartnerId
        ? conversations.find(conversation =>
            conversation.relationship_id === activeRelationshipId &&
            otherId(conversation) === activePartnerId &&
            conversation.status === "active"
          )
        : null;
      if (activeConversation) {
        selectedId = activeConversation.id;
        await loadThread(activeConversation.id);
      } else {
        renderEmptyThread();
      }
    } catch {
      if (sequence !== relationshipContextSequence || user?.id !== requestedUserId) return;
      activePartnerId = null;
      activePartnerName = "Din relation";
      activeMyName = "Dig";
      activeRelationshipData = null;
      activeRelationshipStatus = null;
      activeRelationshipId = null;
      selectedId = null;
      threadLoadSequence++;
      threadHost.replaceChildren();
      renderMatches();
      renderConversations();
      renderEmptyThread();
      say("Relationens oplysninger kunne ikke indlæses på grund af en forbindelsesfejl. Chatten er midlertidigt låst.",true);
    }
  }

  function renderEmptyThread() {
    threadHost.replaceChildren();
    threadHost.append(el("div","card muted","Vælg en samtale i denne relation for at læse og sende beskeder."));
  }

  async function invite(targetId) {
    if (!user || busy) return;
    if (!activeRelationshipId || activeRelationshipStatus !== "active" || !activePartnerId || targetId !== activePartnerId) {
      say("Vælg en aktiv relation med denne person, før du sender en chatinvitation.",true);
      return;
    }
    const requestedUserId = user.id;
    busy = true;
    try {
      const {error} = await client.from("chat_conversations").insert({requester_id:requestedUserId,recipient_id:targetId,relationship_id:activeRelationshipId});
      if (user?.id !== requestedUserId) return;
      if (error) {
        say(error.code === "23505" ? "Der findes allerede en åben invitation eller samtale." : "Invitationen kunne ikke sendes. Kontrollér relationens status, 18+-bekræftelse og samtykke.",true);
        return;
      }
      say("Chatinvitation sendt. Samtalen åbnes først, når den anden accepterer.");
      await refresh();
    } catch {
      if (user?.id === requestedUserId) say("Invitationen kunne ikke sendes på grund af en forbindelsesfejl.",true);
    } finally {
      busy = false;
    }
  }

  async function updateConversation(id, status) {
    if (!user || busy || !["active","declined","closed"].includes(status)) return;
    const requestedUserId = user.id;
    const requestedRelationshipId = activeRelationshipId;
    const requestedRelationshipStatus = activeRelationshipStatus;
    const target = conversations.find(c => c.id === id && c.relationship_id === requestedRelationshipId);
    if (!target || !requestedRelationshipId) {
      say("Samtalen hører ikke til den valgte relation.",true);
      return;
    }
    const isRecipient = target.recipient_id === requestedUserId;
    const isRequester = target.requester_id === requestedUserId;
    const canAccept = target.status === "pending" && isRecipient && status === "active" && requestedRelationshipStatus === "active";
    const canDecline = target.status === "pending" && isRecipient && status === "declined" && ["active","paused"].includes(requestedRelationshipStatus);
    const canWithdraw = target.status === "pending" && isRequester && status === "closed";
    const canClose = target.status === "active" && (isRequester || isRecipient) && status === "closed" && requestedRelationshipStatus === "active";
    if (!(canAccept || canDecline || canWithdraw || canClose)) {
      say("Handlingen er ikke tilladt for denne samtales aktuelle status eller relation.",true);
      return;
    }
    busy = true;
    try {
      const {error} = await client.from("chat_conversations").update({status})
        .eq("id",id).eq("relationship_id",requestedRelationshipId);
      if (user?.id !== requestedUserId || activeRelationshipId !== requestedRelationshipId) return;
      if (error) {
        say("Handlingen kunne ikke gennemføres. Kontrollér, om samtalen stadig er tilgængelig.",true);
        return;
      }
      if (status !== "active" && selectedId === id) {
        selectedId = null;
        threadLoadSequence++;
        threadHost.replaceChildren();
      }
      await refresh();
    } catch {
      if (user?.id === requestedUserId && activeRelationshipId === requestedRelationshipId) {
        say("Handlingen kunne ikke gennemføres på grund af en forbindelsesfejl.",true);
      }
    } finally {
      busy = false;
    }
  }

  async function blockFromChat(targetId) {
    if (!user || busy || !window.confirm("Blokér denne bruger? I skjules for hinanden, og den åbne samtale lukkes.")) return;
    const requestedUserId = user.id;
    busy = true;
    try {
      const {error} = await client.from("blocks").insert({blocker_id:requestedUserId,blocked_id:targetId});
      if (user?.id !== requestedUserId) return;
      if (error && error.code !== "23505") {
        say("Brugeren kunne ikke blokeres. Prøv igen senere.",true);
        return;
      }
      selectedId = null;
      say("Brugeren er blokeret, og samtalen er lukket.");
      await refresh();
    } catch {
      if (user?.id === requestedUserId) say("Blokeringen kunne ikke gennemføres på grund af en forbindelsesfejl.",true);
    } finally {
      busy = false;
    }
  }

  async function submitChatReport(targetId, category, details, dialog, submitButton) {
    if (!user || busy) return;
    const requestedUserId = user.id;
    busy = true;
    submitButton.disabled = true;
    try {
      const {error} = await client.from("reports").insert({
        reporter_id:requestedUserId,
        reported_user_id:targetId,
        category,
        details:details.trim() || null
      });
      if (user?.id !== requestedUserId) return;
      if (error) {
        say("Rapporten kunne ikke sendes. Prøv igen senere.",true);
        return;
      }
      dialog.close();
      say("Tak. Rapporten er sendt til gennemgang.");
    } catch {
      if (user?.id === requestedUserId) say("Rapporten kunne ikke sendes på grund af en forbindelsesfejl.",true);
    } finally {
      busy = false;
      submitButton.disabled = false;
    }
  }

  async function loadThread(id) {
    const c = conversations.find(x => x.id === id && x.relationship_id === activeRelationshipId && (x.status === "active" || (x.status === "closed" && activeRelationshipStatus === "ended")));
    if (!c || !user) {
      threadLoadSequence++;
      renderEmptyThread();
      return;
    }
    // Prevent a delayed response from an earlier selection or logged-out session
    // from replacing the currently selected conversation or exposing stale content.
    const requestSequence = ++threadLoadSequence;
    const requestedUserId = user.id;
    let data, error;
    try {
      const result = await client.from("chat_messages").select("id,sender_id,body,created_at,roulette_session_id").eq("conversation_id",id).order("created_at",{ascending:true}).limit(200);
      data = result.data;
      error = result.error;
      const [settingsResult,askResult]=await Promise.all([
        client.rpc("get_relationship_control_settings",{target_relationship_id:activeRelationshipId}),
        client.from("relationship_ask_requests")
          .select("id,status,created_at,expires_at,grant_type,grant_expires_at,response_note")
          .eq("relationship_id",activeRelationshipId).eq("requester_id",requestedUserId)
          .order("created_at",{ascending:false}).limit(1).maybeSingle()
      ]);
      activeControlSettings=settingsResult.error?null:settingsResult.data;
      var latestAskRequest=askResult.error?null:askResult.data;
    } catch {
      if (requestSequence === threadLoadSequence && user?.id === requestedUserId && selectedId === id) {
        threadHost.replaceChildren(el("div","card muted","Beskederne kunne ikke indlæses på grund af en forbindelsesfejl. Prøv igen."));
      }
      return;
    }
    if (requestSequence !== threadLoadSequence || !user || user.id !== requestedUserId || selectedId !== id) return;
    threadHost.replaceChildren();
    const card = el("section","card chat-thread");
    const threadHeader=el("div","chat-thread-header");
    threadHeader.dataset.onlineUserId=otherId(c);
    threadHeader.append(el("h3","", "Chat med " + personName(otherId(c))));
    threadHeader.append(
      button("Relationsprofil","secondary",()=>{
        if(typeof window.dominusOpenRelationshipRoom!=="function") {
          say("Relationsprofilen er ikke klar. Opdatér CONNECT og prøv igen.",true);
          return;
        }
        window.dominusOpenRelationshipRoom(activeRelationshipId,"chat");
      }),
      button("Opdatér","secondary",()=>loadThread(id))
    );
    card.append(threadHeader);
    const safetyActions = el("div","chat-actions");
    const reportDialog = el("dialog","report-dialog");
    const reportForm = el("form","");
    const reportTitle = el("h3","","Rapportér bruger");
    const reportHint = el("p","small muted","Vælg den kategori, der bedst beskriver hændelsen. Ved akut fare skal du kontakte relevante myndigheder.");
    const categoryLabel = el("label","","Kategori");
    const category = el("select","");
    category.required = true;
    for (const [value,label] of [["fake_profile","Falsk profil"],["harassment","Chikane"],["underage_concern","Mistanke om mindreårig"],["non_consensual_content","Ikke-samtykkende indhold"],["spam","Spam"],["other","Andet"]]) {
      const option = el("option","",label);
      option.value = value;
      category.append(option);
    }
    categoryLabel.append(category);
    const detailsLabel = el("label","","Beskrivelse (valgfri)");
    const details = el("textarea","");
    details.maxLength = 3000;
    details.rows = 4;
    details.placeholder = "Beskriv kort, hvad der er sket.";
    detailsLabel.append(details);
    const dialogActions = el("div","chat-actions");
    const sendReport = button("Send rapport","",() => {});
    sendReport.type = "submit";
    const cancelReport = button("Annuller","secondary",() => reportDialog.close());
    dialogActions.append(sendReport,cancelReport);
    reportForm.append(reportTitle,reportHint,categoryLabel,detailsLabel,dialogActions);
    reportDialog.append(reportForm);
    reportForm.addEventListener("submit",event => {
      event.preventDefault();
      if (!reportForm.reportValidity()) return;
      submitChatReport(otherId(c),category.value,details.value,reportDialog,sendReport);
    });
    safetyActions.append(
      button("Rapportér","secondary",() => {
        reportForm.reset();
        if (typeof reportDialog.showModal === "function") reportDialog.showModal();
        else say("Rapportering understøttes ikke i denne browser.",true);
      }),
      button("Blokér","secondary",() => blockFromChat(otherId(c))),
      button("Jeg har brug for hjælp","secondary",async()=>{
        const helpButton=[...safetyActions.querySelectorAll("button")].find(item=>item.textContent==="Jeg har brug for hjælp");
        if(helpButton)helpButton.disabled=true;
        const {error:helpError}=await client.rpc("request_chat_help",{target_conversation_id:id});
        if(user?.id!==requestedUserId||selectedId!==id)return;
        if(helpError){
          say("Hjælpeanmodningen kunne ikke sendes. Vent lidt, og prøv igen.",true);
          if(helpButton)helpButton.disabled=false;
          return;
        }
        say("Din hjælpeanmodning er sendt til den anden deltager.");
      })
    );
    const helpActionButton=[...safetyActions.querySelectorAll("button")].find(item=>item.textContent==="Jeg har brug for hjælp");
    if(helpActionButton)helpActionButton.disabled=c.status!=="active"||!["active","paused"].includes(activeRelationshipStatus);
    card.append(safetyActions,reportDialog);
    if (error) {
      card.append(el("p","muted","Beskederne kunne ikke indlæses. Adgangen kan være ændret."));
      threadHost.append(card);
      return;
    }
    const canSend = c.status === "active" && activeRelationshipStatus === "active";
    const rouletteMessageIds=[...new Set((data||[]).map(message=>message.roulette_session_id).filter(Boolean))];
    let rouletteTaskStates=new Map();
    if(rouletteMessageIds.length) {
      const taskResult=await client.rpc("get_my_roulette_task_states",{
        target_conversation_id:id,
        target_session_ids:rouletteMessageIds
      });
      // The task-state RPC is asynchronous too: do not let an older thread
      // overwrite the UI after the user switches account, relationship, or chat.
      if(requestSequence!==threadLoadSequence || !user || user.id!==requestedUserId ||
         selectedId!==id || activeRelationshipId!==c.relationship_id) return;
      if(taskResult.error) {
        say("Roulette-opgavens svarstatus kunne ikke hentes. Opdatér chatten.",true);
      } else {
        rouletteTaskStates=new Map((taskResult.data||[]).map(task=>[task.id,task]));
      }
    }
    const relationship=activeRelationshipData;
    const myRole=relationship
      ? (relationship.initiator_id===user.id?relationship.initiator_relation_role:relationship.invitee_relation_role)
      : "undefined";
    const dominantId=relationship
      ? (relationship.initiator_relation_role==="dominant"?relationship.initiator_id:relationship.invitee_id)
      : null;
    const slaveId=relationship
      ? (["sub","slave"].includes(relationship.initiator_relation_role)?relationship.initiator_id:relationship.invitee_id)
      : null;
    const otherRole=relationship
      ? (relationship.initiator_id===user.id?relationship.invitee_relation_role:relationship.initiator_relation_role)
      : "undefined";
    const bothUndecided=(myRole||"undefined")==="undefined" && (otherRole||"undefined")==="undefined";
    const canManageChatControls=myRole==="dominant" || bothUndecided;
    const canRespondToRoulette=["sub","slave"].includes(myRole) || bothUndecided;
    if(silenceCountdownTimer)window.clearInterval(silenceCountdownTimer);
    silenceCountdownTimer=null;
    const silenceEndAt=relationship?.submissive_silenced_until
      ? new Date(relationship.submissive_silenced_until).getTime()
      : null;
    if(silenceEndAt && silenceEndAt>Date.now()) {
      const countdown=el("div","notice","Skammekrog");
      countdown.setAttribute("role","timer");
      const updateCountdown=()=>{
        const remaining=silenceEndAt-Date.now();
        if(remaining<=0){
          countdown.textContent="Skammekrogen er afsluttet. Chatten er åben igen.";
          if(silenceCountdownTimer)window.clearInterval(silenceCountdownTimer);
          silenceCountdownTimer=null;
          if(user?.id===requestedUserId && selectedId===id) window.setTimeout(()=>loadThread(id),0);
          return;
        }
        const total=Math.floor(remaining/1000);
        const hh=String(Math.floor(total/3600)).padStart(2,"0");
        const mm=String(Math.floor((total%3600)/60)).padStart(2,"0");
        const ss=String(total%60).padStart(2,"0");
        countdown.textContent=(bothUndecided?"Planlagt skammekrog · ":"Skammekrog · ")+hh+":"+mm+":"+ss+" tilbage";
      };
      updateCountdown();
      silenceCountdownTimer=window.setInterval(updateCountdown,1000);
      card.append(countdown);
    } else if(silenceEndAt) {
      card.append(el("p","small muted","Skammekrogen er afsluttet. Chatten er åben igen."));
    }
    if(canSend && canManageChatControls && relationship) {
      const controls=el("details","card chat-dominant-controls");
      controls.open=false;
      controls.append(el("summary","","Chatindstillinger"));
      controls.append(el("p","small muted",bothUndecided
        ? "I har samme adgang til chatindstillinger. Beskedgrænsen og skammekrogen gemmes til en eventuel Sub/Slave-rolle. Ingen af jer begrænses, mens I begge er Ubestemt."
        : "Kun Top kan ændre beskedgrænsen og skammekrogen. Den anden part kan altid sætte relationen på pause, forlade, blokere eller rapportere."));
      const limitLabel=el("label","","Beskeder i træk");
      const limitSelect=el("select","");
      for(const [value,label] of [["","Ubegrænset"],["1","1 besked"],["2","2 beskeder"],["3","3 beskeder"]]){
        const option=el("option","",label);option.value=value;limitSelect.append(option);
      }
      limitSelect.value=relationship.submissive_message_limit==null?"":String(relationship.submissive_message_limit);
      limitLabel.append(limitSelect);
      const saveLimit=button("Gem beskedgrænse","secondary",async()=>{
        const relationshipId=activeRelationshipId;
        const partnerId=activePartnerId;
        const requestedUserId=user?.id;
        if(!relationshipId||!requestedUserId)return;
        saveLimit.disabled=true;
        try {
          const {error}=await client.rpc("update_submissive_chat_controls",{
            target_relationship_id:relationshipId,
            target_message_limit:limitSelect.value===""?null:Number(limitSelect.value)
          });
          if(user?.id!==requestedUserId||activeRelationshipId!==relationshipId)return;
          if(error){say("Beskedgrænsen kunne ikke gemmes. Kontrollér relationen og prøv igen.",true);return;}
          say("Chatgrænsen er opdateret.","success");
          await setRelationshipContext(relationshipId,partnerId);
        } catch {
          if(user?.id===requestedUserId&&activeRelationshipId===relationshipId)
            say("Beskedgrænsen kunne ikke gemmes på grund af en forbindelsesfejl. Prøv igen.",true);
        } finally {
          if(user?.id===requestedUserId&&activeRelationshipId===relationshipId)
            saveLimit.disabled=false;
        }
      });
      const silenceLabel=el("label","","Skammekrog");
      const silenceSelect=el("select","");
      for(const [value,label] of [["0","Fjern skammekrog"],["5","5 minutter"],["15","15 minutter"],["30","30 minutter"],["60","1 time"],["180","3 timer"],["720","12 timer"],["1440","24 timer"]]){
        const option=el("option","",label);option.value=value;silenceSelect.append(option);
      }
      silenceLabel.append(silenceSelect);
      const applySilence=button("Anvend skammekrog","secondary",async()=>{
        const relationshipId=activeRelationshipId;
        const requestedUserId=user?.id;
        if(!relationshipId||!requestedUserId)return;
        applySilence.disabled=true;
        try {
          const {data,error}=await client.rpc("set_submissive_chat_silence",{
            target_relationship_id:relationshipId,
            target_duration_minutes:Number(silenceSelect.value)
          });
          if(user?.id!==requestedUserId||activeRelationshipId!==relationshipId||selectedId!==id)return;
          if(error){say("Skammekrogen kunne ikke ændres. Kontrollér relationen og prøv igen.",true);return;}
          relationship.submissive_silenced_until=data;
          say(data?(bothUndecided?"Skammekrog er planlagt til en eventuel Sub/Slave-rolle. Ingen af jer begrænses nu.":"Skammekrog er aktiveret. Begge kan følge nedtællingen her."):"Skammekrog er ophævet.","success");
          await loadThread(id);
        } catch {
          if(user?.id===requestedUserId&&activeRelationshipId===relationshipId&&selectedId===id)
            say("Skammekrogen kunne ikke ændres på grund af en forbindelsesfejl. Prøv igen.",true);
        } finally {
          if(user?.id===requestedUserId&&activeRelationshipId===relationshipId&&selectedId===id)
            applySilence.disabled=false;
        }
      });
      controls.append(limitLabel,saveLimit,silenceLabel,applySilence);
      card.append(controls);
    }
    const list = el("div","chat-message-list");
    for (const message of data || []) {
      const legacyBody=message.body==="[SIKKERHEDSSIGNAL: STOP]"?"Tidligere STOP-markering":message.body==="[SIKKERHEDSSIGNAL: HELP]"?"Tidligere HJÆLP-markering":message.body;
      const item = el("article","chat-message" + (message.sender_id === user.id ? " own" : ""));
      item.append(el("strong","",legacyBody));
      item.append(el("div","small muted",(message.sender_id === user.id ? activeMyName : personName(message.sender_id)) + " · " + dateLabel(message.created_at)));
      const task=message.roulette_session_id?rouletteTaskStates.get(message.roulette_session_id):null;
      if(task && task.status==="revealed" && task.task_sent_at && message.sender_id!==user.id
        && canRespondToRoulette && canSend) {
        const response=el("div","chat-task-response");
        response.append(el("p","small muted","Opgaven kræver dit svar. Du kan acceptere eller afslå direkte her i chatten."));
        const respondToTask=async(decision,primaryButton,secondaryButton)=>{
          const requestedUserId=user?.id;
          const requestedRelationshipId=activeRelationshipId;
          const requestedConversationId=id;
          if(!requestedUserId||!requestedRelationshipId)return;
          primaryButton.disabled=true;secondaryButton.disabled=true;
          try{
            const {error}=await client.rpc("respond_to_dominant_roulette_task",{
              target_session_id:task.id,target_decision:decision
            });
            if(user?.id!==requestedUserId||activeRelationshipId!==requestedRelationshipId||selectedId!==requestedConversationId)return;
            if(error){
              say("Dit svar kunne ikke registreres. Prøv igen.",true);
              return;
            }
            say(decision==="accepted"?"Du har accepteret opgaven.":"Du har afslået opgaven. Dit svar er registreret.","success");
            await loadThread(id);
          }catch{
            if(user?.id===requestedUserId&&activeRelationshipId===requestedRelationshipId&&selectedId===requestedConversationId)
              say("Dit svar kunne ikke registreres på grund af en forbindelsesfejl. Prøv igen.",true);
          }finally{
            if(user?.id===requestedUserId&&activeRelationshipId===requestedRelationshipId&&selectedId===requestedConversationId){
              primaryButton.disabled=false;secondaryButton.disabled=false;
            }
          }
        };
        const accept=button("Acceptér opgaven","",()=>respondToTask("accepted",accept,decline));
        const decline=button("Afslå","secondary",()=>respondToTask("declined",decline,accept));
        response.append(accept,decline);
        item.append(response);
      } else if(task && task.task_sent_at && task.status==="accepted") {
        item.append(el("p","small muted","Opgaven er accepteret."));
      } else if(task && task.task_sent_at && task.status==="declined") {
        item.append(el("p","small muted","Opgaven er afslået."));
      }
      list.append(item);
    }
    if (!data?.length) list.append(el("p","muted",canSend ? "Samtalen er åben. Send den første besked." : "Der er endnu ingen beskeder i denne samtale."));
    card.append(list);
    if (!canSend) {
      card.append(el("p","small muted",activeRelationshipStatus === "paused"
        ? "Relationen er på pause. Beskeder kan læses, men nye beskeder er midlertidigt låst."
        : "Denne samtale er skrivebeskyttet. Historikken kan fortsat læses."));
    } else {
      const form = el("form","chat-thread-form");
      const askModeEnabled=activeControlSettings?.ask_permission?.enabled===true&&["sub","slave"].includes(myRole);
      let messageLockReason="";
      if(["sub","slave"].includes(myRole) && relationship?.submissive_silenced_until && new Date(relationship.submissive_silenced_until).getTime()>Date.now()) {
        messageLockReason="Du er i skammekrogen og kan ikke skrive endnu.";
      } else if(["sub","slave"].includes(myRole) && relationship?.submissive_message_limit!=null && dominantId) {
        const lastDominantMessage=[...(data||[])].reverse().find(message=>message.sender_id===dominantId);
        const sentSinceReply=(data||[]).filter(message=>message.sender_id===user.id&&(!lastDominantMessage||new Date(message.created_at)>new Date(lastDominantMessage.created_at))).length;
        if(sentSinceReply>=relationship.submissive_message_limit) messageLockReason="Du har brugt dine "+relationship.submissive_message_limit+" besked(er). Vent på svar fra den styrende part.";
      }
      const pendingAsk=askModeEnabled&&latestAskRequest?.status==="pending"&&new Date(latestAskRequest.expires_at)>new Date();
      const allowedAsk=askModeEnabled&&latestAskRequest?.status==="allowed"&&latestAskRequest.grant_expires_at&&new Date(latestAskRequest.grant_expires_at)>new Date();
      if(askModeEnabled&&allowedAsk){
        form.append(el("p","notice",latestAskRequest.grant_type==="single_message"
          ?"Top har givet tilladelse til én besked. Tilladelsen bruges, når beskeden sendes."
          :"Top har åbnet et tidsvindue. Du kan spørge frit, indtil vinduet udløber."));
      }
      if(askModeEnabled&&!allowedAsk){
        if(messageLockReason)form.append(el("p","notice",messageLockReason));
        else if(pendingAsk)form.append(el("p","notice","Din anmodning afventer Top. Du får besked, når der er taget stilling."));
        const requestButton=button(pendingAsk?"Anmodning afventer":"Anmod om at spørge",pendingAsk?"secondary":"",async()=>{
          if(requestButton.disabled||busy)return;
          requestButton.disabled=true;
          const {error:requestError}=await client.rpc("request_permission_to_ask",{target_conversation_id:id});
          if(user?.id!==requestedUserId||selectedId!==id)return;
          if(requestError){
            say("Anmodningen kunne ikke sendes. Der kan være en aktiv begrænsning eller ventetid.","error");
            requestButton.disabled=false;return;
          }
          say("Din anmodning er sendt til Top.","success");await loadThread(id);
        });
        requestButton.disabled=!!messageLockReason||!!pendingAsk;
        form.append(requestButton);
        form.append(el("p","small muted","Fri tekst er låst. Top skal først give tilladelse; Hjælpeknappen er fortsat tilgængelig og sender en separat notifikation uden at åbne fri tekst."));
      }else{
        const input = el("textarea");
        input.maxLength = 3000;
        input.required = true;
        input.rows = 3;
        input.placeholder = "Skriv en besked…";
        input.setAttribute("aria-label","Skriv en besked");
        const submit = el("button","","Send besked");
        submit.type = "submit";
        if(messageLockReason){
          input.disabled=true;submit.disabled=true;
          card.append(el("p","notice",messageLockReason));
        }
        form.append(input,submit);
        form.addEventListener("submit",async event => {
      event.preventDefault();
      const body = input.value.trim();
      if (!body || busy) return;
      const requestedUserId = user?.id;
      const requestedRelationshipId = activeRelationshipId;
      const requestedConversationId = id;
      busy = true;
      submit.disabled = true;
      try {
        const {error:sendError} = await client.from("chat_messages").insert({conversation_id:id,sender_id:requestedUserId,body});
        if (user?.id !== requestedUserId ||
            activeRelationshipId !== requestedRelationshipId ||
            selectedId !== requestedConversationId) return;
        if (sendError) {
          say("Beskeden kunne ikke sendes. Samtalen kan være lukket eller adgangsbetingelserne ændret.",true);
          return;
        }
        input.value = "";
        await loadThread(id);
      } catch {
        if (user?.id === requestedUserId &&
            activeRelationshipId === requestedRelationshipId &&
            selectedId === requestedConversationId) {
          say("Beskeden kunne ikke sendes på grund af en forbindelsesfejl. Prøv igen.",true);
        }
      } finally {
        busy = false;
        submit.disabled = false;
      }
        });
      }
      card.append(form);
    }
    threadHost.append(card);
    list.scrollTop = list.scrollHeight;
  }

  const chatAccordion=document.querySelector(".chat-accordion");
  chatAccordion?.addEventListener("toggle",()=>{
    if(chatAccordion.open && selectedId) loadThread(selectedId);
  });
  window.addEventListener("focus",()=>{
    if(chatAccordion?.open && selectedId) loadThread(selectedId);
  });
  document.addEventListener("visibilitychange",()=>{
    if(!document.hidden && chatAccordion?.open && selectedId) loadThread(selectedId);
  });

  window.dominusOpenChatConversation = async (conversationId,relationshipId) => {
    if(!conversationId||!relationshipId)return;
    if(!user)await refresh();
    const conversation=conversations.find(item=>item.id===conversationId&&item.relationship_id===relationshipId);
    if(!conversation||conversation.status!=="active"){
      say("Samtalen kunne ikke åbnes. Kontrollér, at relationen stadig er aktiv.",true);
      return;
    }
    window.dominusActiveRelationshipId=relationshipId;
    await setRelationshipContext(relationshipId,otherId(conversation));
    await refresh();
    if(!conversations.some(item=>item.id===conversationId&&item.relationship_id===relationshipId))return;
    selectedId=conversationId;
    const accordion=document.querySelector(".chat-accordion");
    if(accordion)accordion.open=true;
    await loadThread(conversationId);
    renderConversations();
  };

  window.addEventListener("dominus:relationship-change",event => {
    const relationshipId = event.detail?.id || null;
    const partnerId = event.detail?.partnerId || null;
    setRelationshipContext(relationshipId,partnerId);
  });
  window.addEventListener("dominus:relationship-state-change",event => {
    if (event.detail?.id !== activeRelationshipId) return;
    activeRelationshipStatus = event.detail?.status || activeRelationshipStatus;
    if (activeRelationshipStatus !== "active") selectedId = null;
    refresh();
  });
  window.addEventListener("dominus:relationship-context-updated",event => {
    // DYNAMIC owns the selected relationship. A changed ID is a context
    // switch, not a stale event; verify the new relationship from the DB.
    const relationshipId=event.detail?.id || null;
    setRelationshipContext(relationshipId).then(()=>refresh());
  });

  client.auth.onAuthStateChange((_event,session) => {
    const nextUser = session?.user || null;
    if (user?.id !== nextUser?.id) {
      stopRealtime();
      selectedId = null;
      activePartnerId = null;
      activeRelationshipId = null;
      activeRelationshipStatus = null;
      window.dominusActiveRelationshipId = null;
      window.dispatchEvent(new CustomEvent("dominus:relationship-change",{detail:{id:null}}));
      relationshipContextSequence++;
      threadLoadSequence++;
      conversations = [];
      invitesHost.replaceChildren();
      conversationsHost.replaceChildren();
      threadHost.replaceChildren();
    }
    user = nextUser;
    window.setTimeout(() => refresh(),0);
  });
  refresh();
})();