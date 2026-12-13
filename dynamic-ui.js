(() => {
  const client = window.dominusSupabase;
  const host = document.getElementById("dynamicContent");
  const status = document.getElementById("dynamicStatus");
  if (!host || !status) return;
  let user = null, relationships = [], visibleProfiles = [], roleChangeRequests = [], roleChangeLoadError = false, selectedRelationshipId = null, busy = false;
  let loadSequence = 0, roleChangeChannel = null, roleChangeChannelUserId = null, taskChannel = null, taskChannelUserId = null, controlRoomSequence = 0;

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
  const roleName = role => ({dominant:"Styrende part (Hersker/Herskerinde)",sub:"Sub",slave:"Slave",switch:"Switch",other:"Andet"}[role] || "Medlem");
  const card = (message) => host.append(el("div","card muted",message));

  function syncRoleChangeRealtime() {
    if (!client || !user) return;
    if (roleChangeChannel && roleChangeChannelUserId === user.id) return;
    if (roleChangeChannel) client.removeChannel(roleChangeChannel);
    roleChangeChannelUserId = user.id;
    roleChangeChannel = client.channel("dynamic-role-changes-" + user.id)
      .on("postgres_changes", {
        event: "*", schema: "public", table: "relationships"
      }, payload => {
        const row = payload.new || payload.old;
        // New invitations are not in the local relationship list yet. Refresh
        // whenever the changed row belongs to the signed-in participant.
        if (row?.id && user?.id && [row.initiator_id,row.invitee_id].includes(user.id)) load();
      })
      .on("postgres_changes", {
        event: "*", schema: "public", table: "relationship_role_change_requests"
      }, payload => {
        const row = payload.new || payload.old;
        if (row?.relationship_id && relationships.some(r => r.id === row.relationship_id)) load();
      })
      .on("postgres_changes", {
        event: "*", schema: "public", table: "relationship_permission_requests"
      }, payload => {
        const row = payload.new || payload.old;
        if (row?.relationship_id && relationships.some(r => r.id === row.relationship_id)) load();
      })
      .on("postgres_changes", {
        event: "*", schema: "public", table: "relationship_schedule_items"
      }, payload => {
        const row = payload.new || payload.old;
        if (row?.relationship_id && relationships.some(r => r.id === row.relationship_id)) load();
      })
      .on("postgres_changes", {
        event: "*", schema: "public", table: "relationship_point_entries"
      }, payload => {
        const row=payload.new||payload.old;
        if(row?.relationship_id&&relationships.some(r=>r.id===row.relationship_id))load();
      })
      .on("postgres_changes", {
        event: "*", schema: "public", table: "relationship_point_actions"
      }, payload => {
        const row=payload.new||payload.old;
        if(row?.relationship_id&&relationships.some(r=>r.id===row.relationship_id))load();
      })
      .on("postgres_changes", {
        event: "*", schema: "public", table: "relationship_point_threshold_events"
      }, payload => {
        const row=payload.new||payload.old;
        if(row?.relationship_id&&relationships.some(r=>r.id===row.relationship_id))load();
      })
      .on("postgres_changes", {
        event: "*", schema: "public", table: "relationship_ask_requests"
      }, payload => {
        const row=payload.new||payload.old;
        if(row?.relationship_id&&relationships.some(r=>r.id===row.relationship_id))load();
      })
      .subscribe();
  }

  function syncTaskRealtime() {
    if (!client || !user) return;
    if (taskChannel && taskChannelUserId === user.id) return;
    if (taskChannel) client.removeChannel(taskChannel);
    taskChannelUserId = user.id;
    // Keep task delivery isolated from the broader relationship channel.
    // A dedicated channel avoids coupling inbox refreshes to unrelated
    // relationship/control-room subscriptions.
    taskChannel = client.channel("dynamic-task-updates-" + user.id)
      .on("postgres_changes", {
        event: "*", schema: "public", table: "relationship_tasks"
      }, payload => {
        // Realtime has already applied the table's participant RLS policy.
        // Do not make inbox refresh depend on optional row fields in the
        // broadcast payload: INSERT/UPDATE events can be delivered while the
        // relationship list is being refreshed or before its local snapshot
        // contains the relationship. A visible task event is sufficient to
        // reload the signed-in user's RLS-filtered relationship/task view.
        if (!user?.id || !payload) return;
        load();
      })
      .subscribe();
  }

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
      controlRoomSequence++;
      selectedRelationshipId = null;
      window.dominusActiveRelationshipId = null;
      window.dispatchEvent(new CustomEvent("dominus:relationship-context-updated",{detail:{id:null,status:null}}));
      if (roleChangeChannel) client.removeChannel(roleChangeChannel);
      roleChangeChannel = null;
      roleChangeChannelUserId = null;
      if (taskChannel) client.removeChannel(taskChannel);
      taskChannel = null;
      taskChannelUserId = null;
      say("Log ind for at bruge DYNAMIC.");
      card("Relationer og opgaver vises, når du er logget ind.");
      return;
    }
    const {data: verified,error: verifyError} = await client.rpc("can_submit_profile_consent");
    // Auth can change while the consent check is in flight. Never let a stale
    // session clear or overwrite the relationship context of the newer user.
    if (requestId !== loadSequence || user?.id !== sessionData.session?.user?.id) return;
    if (verifyError || verified !== true) {
      controlRoomSequence++;
      selectedRelationshipId = null;
      window.dominusActiveRelationshipId = null;
      window.dispatchEvent(new CustomEvent("dominus:relationship-context-updated",{detail:{id:null,status:null}}));
      say("DYNAMIC kræver 18+-bekræftelse. Bekræft din 18+-erklæring for at fortsætte.");
      card("Relationer og opgaver er låst, indtil 18+-bekræftelse er gennemført.");
      return;
    }

    const relResult = await client.from("relationships")
      .select("id,initiator_id,invitee_id,status,created_at,accepted_at,ended_at,initiator_relation_role,invitee_relation_role,submissive_message_limit,submissive_silenced_until")
      .order("created_at",{ascending:false}).limit(100);
    if (requestId !== loadSequence || user?.id !== sessionData.session?.user?.id) return;
    if (relResult.error) {
      say("Relationer kunne ikke hentes lige nu. Prøv igen senere.","error");
      card("DYNAMIC-databasen er endnu ikke klar.");
      return;
    }
    relationships = relResult.data || [];
    if (relationships.length) {
      const roleChanges = await client.from("relationship_role_change_requests")
        .select("id,relationship_id,requested_by,requested_initiator_role,requested_invitee_role,status,created_at")
        .in("relationship_id",relationships.map(r=>r.id))
        .eq("status","pending");
      if (requestId !== loadSequence || user?.id !== sessionData.session?.user?.id) return;
      roleChangeLoadError = !!roleChanges.error;
      roleChangeRequests = roleChanges.error ? [] : (roleChanges.data || []);
    } else {
      roleChangeRequests = [];
      roleChangeLoadError = false;
    }
    syncRoleChangeRealtime();
    syncTaskRealtime();
    const otherIds = [...new Set(relationships.map(r => r.initiator_id === user.id ? r.invitee_id : r.initiator_id))];
    if (otherIds.length) {
      const peopleResult = await client.from("profiles").select("id,handle,display_name,city").in("id",otherIds);
      if (requestId !== loadSequence || user?.id !== sessionData.session?.user?.id) return;
      visibleProfiles = peopleResult.error ? [] : (peopleResult.data || []);
    } else {
      visibleProfiles = [];
    }
    if (requestId !== loadSequence || user?.id !== sessionData.session?.user?.id) return;
    render();
    const selected = relationships.find(item => item.id === selectedRelationshipId);
    window.dispatchEvent(new CustomEvent("dominus:relationship-context-updated",{
      detail:selected ? {
        id:selected.id,
        status:selected.status,
        initiatorRole:selected.initiator_relation_role,
        inviteeRole:selected.invitee_relation_role
      } : {id:null,status:null}
    }));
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
    window.dominusActiveRelationshipId = selectedRelationshipId;
    const roomChooser = el("div","card relationship-room-chooser");
    roomChooser.append(el("span","eyebrow","DOMINUS · RELATIONSRUM"));
    roomChooser.append(el("h3","","Vælg relation"));
    roomChooser.append(el("p","small muted","Hver relation har sit eget regelsæt, sine egne opgaver og sin egen historik. Roulette åbnes fra relationens profil i chatten."));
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
      roomActions.append(el("span","pill",roleName(roles.mine)+" · "+roleName(roles.other)+" · "+(current.status==="active"?"Aktiv":current.status==="paused"?"På pause":"Afsluttet")));
      roomChooser.append(el("strong","","Relationsrum · "+(person?.display_name || person?.handle || "Relation")));
      roomChooser.append(roomActions);
      window.dominusActiveRelationshipId = selectedRelationshipId;
    }
    host.append(roomChooser);
    if (selectedRelationshipId) {
      const selectedRoom = active.find(r => r.id === selectedRelationshipId);
      if (selectedRoom) {
        const partner = visibleProfiles.find(p => p.id === (selectedRoom.initiator_id === user.id ? selectedRoom.invitee_id : selectedRoom.initiator_id));
        renderRelationshipBoundaryList(selectedRoom, partner);
        renderRelationshipPrivatePhoto(selectedRoom, partner);
        renderOwnGalleryAccess(selectedRoom);
        renderControlRoom(selectedRoom, partner).catch(error => {
          console.error("DOMINUS control room render failed", error);
          say("Kontrolrummet kunne ikke indlæses. Prøv at genåbne DYNAMIC.","error");
        });
      }
    }
    if (roleChangeLoadError) card("Rolleændringer kunne ikke indlæses. Nye rolleforslag er midlertidigt låst.");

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
        ["dominant","Jeg vil være styrende part (Hersker/Herskerinde)"],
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
      [["all","Alle"],["slave","Slaver"],["dominant","Styrende parter"],["undefined","Ubestemt"]].forEach(([value,label]) => {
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
        ["dominant","Styrende parter"],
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

  async function renderTaskPlanningPanel(relationship,target,roles,person) {
    const panel=el("section","task-planning-panel");
    panel.append(el("strong","","Opret og administrér opgaver"));
    const bothUndecided=roles.mine==="undefined" && roles.other==="undefined";
    const canAssign=roles.mine==="dominant" || bothUndecided;
    panel.append(el("p","small muted",bothUndecided
      ?"I er begge Ubestemt. I kan derfor begge foreslå opgaver til hinanden, indtil I har aftalt roller."
      :"Opgaver foreslås af den styrende part og sendes til modpartens frivillige accept."));
    if(!canAssign) {
      panel.append(el("p","small muted","Opgaveoprettelse er ikke tilgængelig med den nuværende rollefordeling."));
    } else if(relationship.status!=="active") {
      panel.append(el("p","small muted","Opgaver kan kun oprettes i en aktiv relation."));
    } else {
      const title=el("input","task-plan-title");title.type="text";title.maxLength=100;title.placeholder="Opgavens titel";
      title.setAttribute("aria-label","Opgavens titel");
      const description=el("textarea","task-plan-description");description.rows=4;description.maxLength=2000;
      description.placeholder="Beskriv opgaven konkret, herunder hvad der skal gøres, rammerne og præcis hvornår opgaven er gennemført.";
      description.setAttribute("aria-label","Opgavebeskrivelse og færdigkriterium");
      const due=el("input","task-plan-due");due.type="datetime-local";due.setAttribute("aria-label","Deadline (valgfri)");
      const mode=el("select","task-plan-mode");
      [["hybrid","Remote eller fysisk"],["remote","Remote"],["in_person","Fysisk"]].forEach(([value,label])=>{const option=el("option","",label);option.value=value;mode.append(option);});
      const intensity=el("select","task-plan-intensity");
      [["low","Lav intensitet"],["moderate","Moderat intensitet"],["high","Høj intensitet"]].forEach(([value,label])=>{const option=el("option","",label);option.value=value;intensity.append(option);});
      const evidenceRequired=el("input","task-evidence-required");
      evidenceRequired.type="checkbox";
      evidenceRequired.setAttribute("aria-label","Opgaven kræver dokumentation ved indsendelse");
      const submit=btn("Send opgave til accept","",async()=>{
        if(!title.value.trim()||!description.value.trim()){
          say("Udfyld titel og beskrivelse med et tydeligt færdigkriterium.","error");return;
        }
        if(busy)return;
        busy=true;submit.disabled=true;
        const requestedUserId=user?.id;
        try {
          const {error}=await client.from("relationship_tasks").insert({
            relationship_id:relationship.id,created_by:requestedUserId,
            assigned_to:(relationship.initiator_id===requestedUserId?relationship.invitee_id:relationship.initiator_id),title:title.value.trim(),description:description.value.trim(),
            due_at:due.value?new Date(due.value).toISOString():null,mode:mode.value,intensity:intensity.value,status:"proposed",approval_required:true,evidence_required:false,
            approval_required:true,evidence_required:evidenceRequired.checked
          });
          if(user?.id!==requestedUserId)return;
          if(error){say("Opgaven kunne ikke sendes. Kontrollér relationens roller og status.","error");return;}
          say("Opgaven er sendt. Den vises hos modparten, som selv vælger, om den accepteres.","success");
          await load();
        } catch {
          if(user?.id===requestedUserId)say("Opgaven kunne ikke sendes på grund af en forbindelsesfejl.","error");
        } finally {busy=false;submit.disabled=false;}
      });
      const form=el("div","task-plan-form");
      form.append(el("label","small muted","Titel"),title,el("label","small muted","Instruktion og tydeligt færdigkriterium"),description,
        el("label","small muted","Deadline (valgfri)"),due,el("label","small muted","Udførelse"),mode,
        el("label","small muted","Intensitet"),intensity,
        el("label","small muted","Kræver opgaven dokumentation ved indsendelse?"),evidenceRequired,submit);
      panel.append(form);
    }
    const sent=el("div","task-sent-list");
    panel.append(el("h4","section","Sendte opgaver"),sent);
    target.append(panel);
    const requestedUserId=user?.id;
    const {data:tasks,error}=await client.from("relationship_tasks")
      .select("id,title,description,due_at,mode,intensity,status,response_note,decline_reason,created_at,accepted_at,completed_at,cancelled_at,approval_required,evidence_required,approved_at,revision_reason,submission_count")
      .eq("relationship_id",relationship.id).eq("created_by",requestedUserId)
      .order("created_at",{ascending:false}).limit(30);
    if(!panel.isConnected||user?.id!==requestedUserId)return;
    if(error){sent.append(el("p","small muted","Sendte opgaver kunne ikke indlæses."));return;}
    if(!(tasks||[]).length){sent.append(el("p","small muted","Du har endnu ikke sendt opgaver i denne relation."));return;}
    const labels={proposed:"Afventer accept",accepted:"Accepteret · afventer indsendelse",submitted:"Indsendt · afventer godkendelse",revision_requested:"Ændringer ønskes",approved:"Godkendt",completed:"Færdigmeldt",declined:"Afslået",cancelled:"Stoppet"};
    (tasks||[]).forEach(async task=>{
      const row=el("article","task-inbox-card");
      row.append(el("strong","",task.title),el("p","small muted",labels[task.status]||task.status));
      if(task.description)row.append(el("p","",task.description));
      if(task.due_at)row.append(el("p","small muted","Deadline: "+new Date(task.due_at).toLocaleString("da-DK",{dateStyle:"medium",timeStyle:"short"})));
      if(task.response_note)row.append(el("p","small muted","Tilbagemelding: "+task.response_note));
      if(task.approval_required)row.append(el("p","small muted",task.evidence_required?"Dokumentation kræves ved indsendelse.":"Dokumentation er valgfri."));
      if(task.revision_reason)row.append(el("p","notice","Ændring ønskes: "+task.revision_reason));
      if(task.decline_reason)row.append(el("p","small muted","Begrundelse for afslag: "+task.decline_reason));
      if(task.approval_required && ["submitted","revision_requested","approved"].includes(task.status)) {
        const [submissionResult,eventResult]=await Promise.all([
          client.from("relationship_task_submissions").select("id,submission_number,submission_text,evidence_object_path,created_at").eq("task_id",task.id).order("submission_number",{ascending:false}).limit(10),
          client.from("relationship_task_events").select("event_type,reason,created_at").eq("task_id",task.id).order("created_at",{ascending:false}).limit(12)
        ]);
        if(submissionResult.error)row.append(el("p","small muted","Indsendelser kunne ikke indlæses."));
        else (submissionResult.data||[]).forEach(item=>{
          const block=el("div","task-submission-history");
          block.append(el("strong","","Indsendelse "+item.submission_number),
            el("span","small muted",new Date(item.created_at).toLocaleString("da-DK")));
          if(item.submission_text)block.append(el("p","",item.submission_text));
          if(item.evidence_object_path)block.append(btn("Hent privat dokumentation","secondary",async()=>{
            const {data,error}=await client.storage.from("relationship-task-evidence").download(item.evidence_object_path);
            if(error||!data){say("Dokumentationen er ikke længere tilgængelig.","error");return;}
            const url=URL.createObjectURL(data),a=document.createElement("a");
            a.href=url;a.download=item.evidence_object_path.split("/").pop()||"dokumentation";
            document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),30000);
          }));
          row.append(block);
        });
        if(!eventResult.error && eventResult.data?.length) {
          const history=el("details","task-event-history");
          history.append(el("summary","","Vis beslutningshistorik"));
          eventResult.data.forEach(event=>history.append(el("p","small muted",
            new Date(event.created_at).toLocaleString("da-DK")+" · "+
            ({proposed:"Oprettet",accepted:"Accepteret",submitted:"Indsendt",revision_requested:"Ændring ønsket",approved:"Godkendt",declined:"Afslået",cancelled:"Stoppet"}[event.event_type]||event.event_type)+
            (event.reason?" · "+event.reason:""))));
          row.append(history);
        }
      }
      if(task.approval_required && task.status==="submitted") {
        const reason=el("textarea","task-review-reason");reason.rows=2;reason.maxLength=1000;
        reason.placeholder="Begrundelse, hvis opgaven skal revideres";
        reason.setAttribute("aria-label","Begrundelse for ønske om ændringer");
        row.append(reason);
        row.append(btn("Bed om ændringer","secondary",async()=>{
          if(!reason.value.trim()){say("Skriv en begrundelse for ændringsønsket.","error");return;}
          const {error}=await client.rpc("request_relationship_task_revision",{target_task_id:task.id,target_reason:reason.value.trim()});
          if(error){say("Ændringsønsket kunne ikke gemmes.","error");return;}
          say("Opgaven er sendt tilbage med din begrundelse.","success");await load();
        }));
        row.append(btn("Godkend opgave","",async()=>{
          const {error}=await client.rpc("approve_relationship_task",{target_task_id:task.id});
          if(error){say("Opgaven kunne ikke godkendes. Kontrollér, at den stadig afventer din godkendelse.","error");return;}
          say("Opgaven er godkendt.","success");await load();
        }));
      }
      if(task.completed_at)row.append(el("p","small muted","Færdigmeldt: "+new Date(task.completed_at).toLocaleString("da-DK",{dateStyle:"medium",timeStyle:"short"})));
      if(["proposed","accepted","submitted","revision_requested"].includes(task.status)){
        row.append(btn(task.status==="proposed"?"Træk opgave tilbage":"Stop opgaven","secondary",async()=>{
          if(!window.confirm(task.status==="proposed"?"Vil du trække opgaven tilbage?":"Vil du stoppe den aktive opgave?"))return;
          const {error}=await client.from("relationship_tasks").update({status:"cancelled"}).eq("id",task.id);
          if(error){say("Opgaven kunne ikke stoppes.","error");return;}
          say("Opgaven er stoppet.","success");await load();
        }));
      }
      sent.append(row);
    });
  }

  async function renderRelationshipBoundaryList(relationship, person) {
    const panel = el("section","card relationship-boundary-list");
    panel.append(el("h3","","Grænseliste · "+(person?.display_name || person?.handle || "Din relation")));
    panel.append(el("p","small muted","En personlig oversigt til forståelse og dialog. Listen er ikke en automatisk blokering af opgaver."));
    host.append(panel);

    if (relationship.status !== "active") {
      panel.append(el("p","small muted","Grænselisten vises kun, mens relationen er aktiv."));
      return;
    }

    const {data,error}=await client.rpc("get_my_relationship_boundary_list",{
      target_relationship_id:relationship.id
    });
    if (selectedRelationshipId !== relationship.id || !host.contains(panel)) return;
    if (error) {
      panel.append(el("p","small muted","Grænselisten kunne ikke indlæses lige nu."));
      return;
    }
    if (!data?.active) {
      panel.append(el("p","small muted","Din relation har ikke delt en aktiv grænseliste."));
      return;
    }

    const labels={
      physical_contact:"Fysisk kontakt",
      public_setting:"Offentlige rammer",
      body_exposure:"Kropslig eksponering",
      pain:"Smerte",
      restraint:"Fastholdelse",
      humiliation:"Ydmygelse",
      financial_commitment:"Økonomisk forpligtelse"
    };
    const values={
      none:"Ingen",
      non_intimate:"Ikke-intim",
      intimate:"Intim",
      private:"Privat",
      public:"Offentlig",
      partial:"Delvis",
      full:"Fuld",
      mild:"Lav",
      high:"Høj",
      light:"Let",
      restrictive:"Begrænsende",
      low:"Lav"
    };
    const list=el("ul","boundary-shared-items");
    (data.items||[]).forEach(item=>{
      const key=item.attribute_key;
      list.append(el("li","", (labels[key]||String(key).replaceAll("_"," ")) + ": " + (values[item.value]||item.value)));
    });
    if (!(data.items||[]).length) {
      panel.append(el("p","small muted","Der er ingen registrerede punkter på den delte liste."));
    } else {
      panel.append(list);
    }
    panel.append(el("p","small muted","Listen blev senest opdateret "+new Date(data.updated_at).toLocaleDateString("da-DK")+"."));
  }

  async function renderRelationshipPrivatePhoto(relationship, person) {
    const previousPanel=host.querySelector(".relationship-private-photo");
    if(previousPanel?.dataset.objectUrl)URL.revokeObjectURL(previousPanel.dataset.objectUrl);
    previousPanel?.remove();
    const panel=el("section","card relationship-private-photo");
    panel.append(el("h3","","Relationsprofilbillede"));
    panel.append(el("p","small muted","Dette billede vises kun for jer to i denne relation."));
    host.append(panel);
    if(relationship.status!=="active") {
      panel.append(el("p","small muted","Relationsprofilbilledet vises kun i en aktiv relation."));
      return;
    }
    const requestedUserId=user?.id;
    const {data,error}=await client.rpc("get_my_relationship_private_profile_photo",{
      p_relationship_id:relationship.id
    });
    if(!panel.isConnected||user?.id!==requestedUserId||selectedRelationshipId!==relationship.id)return;
    if(error) {
      panel.append(el("p","small muted","Relationsprofilbilledet kunne ikke indlæses lige nu."));
      return;
    }
    if(!data?.object_path) {
      panel.append(el("p","small muted","Der er endnu ikke valgt et særligt relationsprofilbillede."));
      return;
    }
    const {data:blob,error:downloadError}=await client.storage.from("private-galleries").download(data.object_path);
    if(!panel.isConnected||user?.id!==requestedUserId||selectedRelationshipId!==relationship.id)return;
    if(downloadError||!blob) {
      panel.append(el("p","small muted","Billedet er ikke længere tilgængeligt i privatgalleriet."));
      return;
    }
    const image=document.createElement("img");
    image.className="relationship-private-photo-image";
    image.alt="Privat relationsprofilbillede for "+(person?.display_name||person?.handle||"relationen");
    image.src=URL.createObjectURL(blob);
    panel.dataset.objectUrl=image.src;
    image.style.width="112px";
    image.style.height="112px";
    image.style.objectFit="cover";
    image.style.borderRadius="50%";
    image.style.display="block";
    image.style.margin="8px 0";
    panel.append(image);
    if(data.caption)panel.append(el("p","small muted",data.caption));
  }

  function renderOwnGalleryAccess(relationship) {
    if (relationship.status !== "active") return;
    const roles=relationshipRoles(relationship);
    // Only the governing participant and an undecided participant control
    // access to their own gallery. A Sub/Slave cannot change relation access.
    if (!["dominant","undefined"].includes(roles.mine)) return;
    const panel = el("section","card relationship-own-gallery-access");
    panel.append(el("h3","","Privat galleri"));
    const setting=el("label","relationship-online-setting");
    const toggle=document.createElement("input");
    toggle.type="checkbox";
    toggle.setAttribute("aria-label","Giv modparten adgang til mit private galleri");
    setting.append(toggle,el("span","","Giv modparten adgang til mit private galleri"));
    panel.append(setting);
    panel.append(el("p","small muted","Du bestemmer, om modparten må se dit private galleri i denne relation. Den styrende part har altid adgang til den undergivne parts galleri."));
    host.append(panel);
    const requestedUserId=user?.id;
    client.from("relationship_gallery_permissions")
      .select("enabled")
      .eq("relationship_id",relationship.id).eq("owner_id",requestedUserId)
      .maybeSingle().then(({data,error})=>{
        if(error || !panel.isConnected || user?.id!==requestedUserId)return;
        toggle.checked=data?.enabled===true;
      });
    toggle.addEventListener("change",async()=>{
      const currentUserId=user?.id,enabled=toggle.checked;
      toggle.disabled=true;
      try {
        const {data,error}=await client.rpc("set_relationship_gallery_access",{
          p_relationship_id:relationship.id,p_enabled:enabled
        });
        if(user?.id!==currentUserId)return;
        if(error || data!==true) {
          toggle.checked=!enabled;
          say("Galleriadgangen kunne ikke ændres. Dit tidligere valg er bevaret.","error");
          return;
        }
        say(enabled?"Modparten har nu adgang til dit galleri i denne relation.":"Galleriadgangen er låst i denne relation.","success");
      } catch {
        if(user?.id===currentUserId) {
          toggle.checked=!enabled;
          say("Galleriadgangen kunne ikke ændres på grund af en forbindelsesfejl.","error");
        }
      } finally { toggle.disabled=false; }
    });
  }

  async function renderControlRoom(relationship, person) {
    const roles = relationshipRoles(relationship);
    const otherId=relationship.initiator_id===user.id?relationship.invitee_id:relationship.initiator_id;
    if (!["dominant","undefined"].includes(roles.mine)) return;
    const sequence = ++controlRoomSequence;
    const root = el("section","card dominus-control-room");
    // Mount the control room before any optional remote reads. Core controls
    // (especially task planning) must not wait for private-gallery requests.
    host.insertBefore(root,host.children[1] || null);
    root.append(el("span","eyebrow",roles.mine==="undefined"?"FÆLLES RELATIONSOVERBLIK":"DEN STYRENDE PARTS OVERBLIK"));
    root.append(el("h3","","Kontrolrum"));
    root.append(el("p","small muted","Et samlet overblik over opgaver og aftaler i relationen med "+(person?.display_name || person?.handle || "din relation")+". Private Roulette-resultater vises ikke her, medmindre du selv har adgang til dem."));
    // Render task planning before awaiting optional gallery or history data.
    const scheduleHost = el("div","control-room-activity");
    root.append(el("h4","section","Opgaveplanlægning"),scheduleHost);
    renderTaskPlanningPanel(relationship,scheduleHost,roles,person);
    const protocol = el("div","control-room-protocol");
    protocol.append(el("strong","","Protokoloversigt"));
    const bothUndecided=roles.mine==="undefined" && roles.other==="undefined";
    const limitText=relationship.submissive_message_limit
      ? "Beskedgrænse: "+relationship.submissive_message_limit+" beskeder i træk."+(bothUndecided?" (gælder først ved en eventuel Sub/Slave-rolle).":"")
      : "Beskedgrænse: ingen fast grænse.";
    const silenceDate=relationship.submissive_silenced_until ? new Date(relationship.submissive_silenced_until) : null;
    const silenceText=silenceDate && silenceDate.getTime()>Date.now()
      ? (bothUndecided?"Planlagt skammekrog til ":"Skammekrog aktiv til ")+silenceDate.toLocaleString("da-DK",{dateStyle:"short",timeStyle:"short"})+(bothUndecided?" (ingen af jer begrænses endnu).":".")
      : "Ingen aktiv chatpause.";
    protocol.append(el("p","small muted","Rollefordeling: "+rolePairLabel(relationship.initiator_relation_role,relationship.invitee_relation_role)+". Relation: "+(relationship.status==="active"?"Aktiv":relationship.status==="paused"?"På pause":"Afsluttet")+". "+limitText+" "+silenceText));
    const protocolModes=el("div","control-room-activity");
    protocol.append(protocolModes);
    root.append(protocol);
    if (relationship.status === "active" && ["dominant","undefined"].includes(roles.mine || "undefined")) {
      const onlineSetting = el("label","relationship-online-setting");
      const onlineToggle = document.createElement("input");
      onlineToggle.type = "checkbox";
      onlineToggle.dataset.relationshipOnlineToggle = relationship.id;
      onlineToggle.setAttribute("aria-label","Vis min online-status i denne relation");
      const onlineLabel = el("span","","Vis min online-status i denne relation");
      onlineSetting.append(onlineToggle,onlineLabel);
      root.append(onlineSetting);
      root.append(el("p","small muted","Kun denne relationspartner kan se markeringen. Den forsvinder automatisk, når du er offline, og kan slås fra igen her."));
      const visibilityUserId=user?.id;
      client.rpc("get_my_online_visibility").then(({data,error})=>{
        if(error || !root.isConnected || user?.id!==visibilityUserId)return;
        onlineToggle.checked=(data||[]).some(item=>item.relationship_id===relationship.id && item.enabled===true);
      });
      onlineToggle.addEventListener("change",async()=>{
        const requestedUserId=user?.id;
        const enabled=onlineToggle.checked;
        onlineToggle.disabled=true;
        try {
          const {data,error}=await client.rpc("set_relationship_online_visibility",{
            p_relationship_id:relationship.id,
            p_enabled:enabled
          });
          if(user?.id!==requestedUserId)return;
          if(error || data!==true) {
            onlineToggle.checked=!enabled;
            say("Online-status kunne ikke opdateres. Dit tidligere valg er bevaret.","error");
            return;
          }
          say(enabled?"Online-status vises nu i denne relation.":"Online-status er skjult i denne relation.","success");
          window.dispatchEvent(new CustomEvent("dominus:online-preference-changed"));
        } catch {
          if(user?.id===requestedUserId) {
            onlineToggle.checked=!enabled;
            say("Online-status kunne ikke opdateres på grund af en forbindelsesfejl.","error");
          }
        } finally {
          onlineToggle.disabled=false;
        }
      });
    }
    if (relationship.status === "active" && ["sub","slave"].includes(roles.other)) {
      const photoHost=el("div","control-room-activity");
      root.append(el("h4","section","Relationsprofilbillede"),photoHost);
      const photoUserId=user?.id;
      photoHost.append(el("p","small muted","Vælg et billede fra slavens private galleri. Valget ændrer ikke den almindelige Connect-profil."));
      const photoSelect=el("select","relationship-photo-select");
      photoSelect.setAttribute("aria-label","Vælg slavens relationsprofilbillede");
      photoSelect.add(new Option("Indlæser privatgalleri…",""));
      photoHost.append(photoSelect);
      const photoActions=el("div","control-room-activity");
      const savePhoto=btn("Brug som relationsprofilbillede","",async()=>{
        if(!photoSelect.value)return;
        savePhoto.disabled=true;
        const {data,error}=await client.rpc("set_relationship_private_profile_photo",{
          p_relationship_id:relationship.id,p_gallery_item_id:photoSelect.value
        });
        if(user?.id!==photoUserId)return;
        if(error||data!==true) {
          say("Relationsprofilbilledet kunne ikke ændres. Kontrollér, at billedet stadig findes i privatgalleriet.","error");
          savePhoto.disabled=false;
          return;
        }
        say("Relationsprofilbilledet er opdateret. Det er kun synligt for jer to.","success");
        renderRelationshipPrivatePhoto(relationship,person);
        savePhoto.disabled=false;
      });
      const resetPhoto=btn("Nulstil relationsprofilbillede","secondary",async()=>{
        resetPhoto.disabled=true;
        const {data,error}=await client.rpc("set_relationship_private_profile_photo",{
          p_relationship_id:relationship.id,p_gallery_item_id:null
        });
        if(user?.id!==photoUserId)return;
        if(error||data!==true) {
          say("Relationsprofilbilledet kunne ikke nulstilles.","error");
          resetPhoto.disabled=false;
          return;
        }
        say("Relationsprofilbilledet er nulstillet.","success");
        renderRelationshipPrivatePhoto(relationship,person);
        resetPhoto.disabled=false;
      });
      photoActions.append(savePhoto,resetPhoto);
      photoHost.append(photoActions);
      const [galleryResult,currentPhotoResult]=await Promise.all([
        client.from("private_gallery_items").select("id,caption,created_at")
          .eq("owner_id",otherId).order("created_at",{ascending:false}).limit(100),
        client.rpc("get_my_relationship_private_profile_photo",{p_relationship_id:relationship.id})
      ]);
      if(sequence!==controlRoomSequence||!root.isConnected||user?.id!==photoUserId)return;
      photoSelect.replaceChildren();
      if(galleryResult.error) {
        photoHost.append(el("p","small muted","Slavens privatgalleri kunne ikke indlæses. Kontrollér galleriets delingsadgang."));
        photoSelect.add(new Option("Galleri ikke tilgængeligt",""));
        savePhoto.disabled=true;
      } else {
        const items=galleryResult.data||[];
        photoSelect.add(new Option(items.length?"Vælg et billede…":"Privatgalleriet er tomt",""));
        items.forEach(item=>{
          const label=item.caption?.trim()||("Billede · "+new Date(item.created_at).toLocaleDateString("da-DK"));
          photoSelect.add(new Option(label,item.id));
        });
        const currentId=currentPhotoResult.data?.gallery_item_id;
        if(currentId)photoSelect.value=currentId;
        if(!items.length)savePhoto.disabled=true;
      }
      if(currentPhotoResult.error) {
        photoHost.append(el("p","small muted","Det nuværende relationsprofilbillede kunne ikke kontrolleres."));
      }
    }

    const permissionHost = el("div","control-room-activity");
    const historyHost = el("div","control-room-activity");
    root.append(el("h4","section","Tilladelsescenter"),permissionHost,
      el("h4","section","Historik"),historyHost);
    const pendingRoleChange=roleChangeRequests.find(item=>item.relationship_id===relationship.id);
    if(pendingRoleChange) {
      const roleNotice=el("div","notice");
      const proposed=rolePairLabel(pendingRoleChange.requested_initiator_role,pendingRoleChange.requested_invitee_role);
      roleNotice.textContent=pendingRoleChange.requested_by===user.id
        ? "Dit rolleforslag ("+proposed+") afventer den anden parts godkendelse."
        : "Modpartens rolleforslag ("+proposed+") afventer din stillingtagen.";
      root.append(roleNotice);
    }
    const stats = el("div","control-room-stats");
    const taskHost = el("div","control-room-activity");
    const rulesHost = el("div","control-room-activity");
    root.append(stats,el("h4","section","Seneste Roulette-aktivitet"),taskHost,el("h4","section","Regelsæt"),rulesHost);
    if (relationship.status !== "active") {
      root.append(el("p","small muted","Kontrolrummet er skrivebeskyttet, fordi relationen ikke er aktiv."));
    }
    const [tasksResult,rulesResult,currentRemoteRulesetResult,currentPhysicalRulesetResult,permissionResult,roleHistoryResult,scheduleResult,scheduleHistoryResult] = await Promise.all([
      client.from("roulette_sessions")
        .select("id,title,status,mode,interaction_mode,delivery_mode,task_sent_at,created_at,resolved_at")
        .eq("relationship_id",relationship.id)
        .order("created_at",{ascending:false}).limit(20),
      client.from("relationship_rulesets")
        .select("id,title,status,version,mode,created_at,assigned_to,created_by")
        .eq("relationship_id",relationship.id)
        .order("created_at",{ascending:false}).limit(12),
      client.from("relationship_rulesets")
        .select("id,title,status,version,mode,created_at")
        .eq("relationship_id",relationship.id).eq("mode","remote").eq("status","accepted")
        .order("version",{ascending:false}).limit(1).maybeSingle(),
      client.from("relationship_rulesets")
        .select("id,title,status,version,mode,created_at")
        .eq("relationship_id",relationship.id).eq("mode","in_person").eq("status","accepted")
        .order("version",{ascending:false}).limit(1).maybeSingle(),
      client.from("relationship_permission_requests")
        .select("id,request_category,title,details,status,requested_for,requester_follow_up,response_note,requested_by,created_at,responded_at")
        .eq("relationship_id",relationship.id)
        .order("created_at",{ascending:false}).limit(20),
      client.from("relationship_role_change_requests")
        .select("id,requested_by,status,requested_initiator_role,requested_invitee_role,created_at,responded_at,applied_at")
        .eq("relationship_id",relationship.id)
        .order("created_at",{ascending:false}).limit(20),
      client.from("relationship_schedule_items")
        .select("id,item_kind,title,details,start_at,end_at,recurrence,recurrence_until,status,created_by,response_note,created_at,responded_at,cancelled_at")
        .eq("relationship_id",relationship.id)
        .order("start_at",{ascending:false}).limit(30),
      client.from("relationship_schedule_items")
        .select("id,item_kind,title,details,start_at,end_at,recurrence,recurrence_until,status,created_by,response_note,created_at,responded_at,cancelled_at")
        .eq("relationship_id",relationship.id)
        .order("created_at",{ascending:false}).limit(30)
    ]);
    if (sequence !== controlRoomSequence || selectedRelationshipId !== relationship.id || !root.isConnected) return;
    if (tasksResult.error) {
      taskHost.append(el("p","small muted","Roulette-overblikket kunne ikke indlæses lige nu."));
    } else {
      const tasks = tasksResult.data || [];
      const pending = tasks.filter(task=>["revealed","waiting"].includes(task.status));
      const accepted = tasks.filter(task=>task.status==="accepted");
      const completed = tasks.filter(task=>["declined","cancelled"].includes(task.status));
      [[pending.length,"Afventer svar"],[accepted.length,"Accepteret"],[completed.length,"Afslået / annulleret"]].forEach(([value,label])=>{
        const item=el("div","control-room-stat");
        item.append(el("strong","",String(value)),el("span","small muted",label));
        stats.append(item);
      });
      if (!tasks.length) taskHost.append(el("p","small muted","Der er endnu ingen Roulette-aktivitet i denne relation."));
      else tasks.slice(0,6).forEach(task=>{
        const row=el("div","control-room-row");
        const title=task.title || "Roulette-aktivitet";
        const statusLabel=({waiting:"Afventer klarhed",revealed:"Afventer svar",accepted:"Accepteret",declined:"Afslået",cancelled:"Annulleret"})[task.status]||task.status;
        const visibility=task.delivery_mode==="local"?"Privat":"chat";
        row.append(el("strong","",title),el("span","small muted",statusLabel+" · "+(task.interaction_mode==="in_person"?"Fysisk":"Remote")+" · "+visibility));
        taskHost.append(row);
      });
    }
    if (rulesResult.error) {
      rulesHost.append(el("p","small muted","Regelsætstatus kunne ikke indlæses lige nu."));
      protocolModes.append(el("p","small muted","Protokolstatus kunne ikke indlæses lige nu."));
    } else {
      const rulesets=rulesResult.data||[];
      const outstanding=rulesets.filter(rule=>["proposed","changes_requested","draft"].includes(rule.status));
      if (!rulesets.length) rulesHost.append(el("p","small muted","Der er endnu ikke oprettet et regelsæt."));
      else rulesets.slice(0,4).forEach(rule=>{
        const row=el("div","control-room-row");
        const label=({draft:"Kladde",proposed:"Afventer accept",changes_requested:"Ændringer ønskes",accepted:"Accepteret",declined:"Afslået",withdrawn:"Trukket tilbage"})[rule.status]||rule.status;
        const modeLabel=rule.mode==="in_person"?"Fysisk":rule.mode==="remote"?"Remote":"";
        row.append(el("strong","",rule.title||"Fælles regelsæt"),el("span","small muted","Version "+rule.version+(modeLabel?" · "+modeLabel:"")+" · "+label));
        rulesHost.append(row);
      });
      ["remote","in_person"].forEach(mode=>{
        const modeRules=rulesets.filter(rule=>rule.mode===mode);
        const currentResult=mode==="remote"?currentRemoteRulesetResult:currentPhysicalRulesetResult;
        const accepted=currentResult?.data || null;
        const pending=modeRules.filter(rule=>["draft","proposed","changes_requested"].includes(rule.status))
          .sort((a,b)=>(b.version-a.version)||new Date(b.created_at)-new Date(a.created_at))[0];
        const row=el("div","control-room-row");
        const label=mode==="remote"?"Remote · På afstand":"Fysisk · Samme sted";
        const currentText=currentResult?.error
          ?"Gældende version kunne ikke indlæses"
          :accepted?"Gældende version "+accepted.version:"Intet accepteret regelsæt";
        const pendingText=pending
          ? " · "+({draft:"Kladde",proposed:"Afventer accept",changes_requested:"Ændringer ønskes"}[pending.status])+" · version "+pending.version
          : "";
        row.append(el("strong","",label),el("span","small muted",modeRules.length?currentText+pendingText:"Intet regelsæt oprettet"));
        protocolModes.append(row);
      });
      if(outstanding.length) root.insertBefore(el("p","notice",outstanding.length+" regelsæt kræver opmærksomhed."),rulesHost);
    }
    renderSchedulePanel(relationship,scheduleHost,scheduleResult.data||[],scheduleResult.error);
    if(permissionResult.error) {
      permissionHost.append(el("p","small muted","Tilladelsesforespørgsler kunne ikke indlæses lige nu."));
    } else {
      const requests=permissionResult.data||[];
      const pendingPermissions=requests.filter(item=>item.status==="pending" && item.requested_by!==user.id);
      permissionHost.append(el("p","small muted",pendingPermissions.length+" indgående forespørgsel(ler) afventer din stillingtagen."));
      if(!requests.length) permissionHost.append(el("p","small muted","Der er endnu ingen tilladelsesforespørgsler i relationen."));
      requests.forEach(item=>{
        const row=el("div","control-room-row permission-request-row");
        const category=({activity:"Aktivitet",schedule:"Planlægning",purchase:"Køb",communication:"Kommunikation",other:"Andet"})[item.request_category]||"Forespørgsel";
        const state=item.status==="pending"
          ? (item.requested_by===user.id?"Afventer modparten":"Afventer dig")
          : ({approved:"Godkendt",declined:"Afslået",clarification_requested:"Uddybning ønskes",withdrawn:"Trukket tilbage",superseded:"Forældet efter rolleafklaring"})[item.status]||item.status;
        row.append(el("strong","",item.title+" · "+category),el("span","small muted",state));
        row.append(el("p","small muted",item.details));
        if(item.requester_follow_up) row.append(el("p","small muted","Uddybning: "+item.requester_follow_up));
        if(item.response_note) row.append(el("p","small muted","Seneste svar: "+item.response_note));
        if(item.requested_for) row.append(el("p","small muted","Ønsket tidspunkt: "+new Date(item.requested_for).toLocaleString("da-DK",{dateStyle:"short",timeStyle:"short"})));
        if(relationship.status==="active" && item.status==="clarification_requested" && item.requested_by===user.id) {
          const followUp=el("textarea","permission-request-details");
          followUp.rows=2;followUp.maxLength=1200;
          followUp.placeholder="Skriv den ønskede uddybning";
          followUp.setAttribute("aria-label","Uddybning af din tilladelsesforespørgsel");
          row.append(followUp,btn("Send uddybning","secondary",()=>revisePermissionRequest(item.id,followUp.value)));
        }
        if(relationship.status==="active" && item.status==="pending" && item.requested_by!==user.id) {
          const controls=el("div","row permission-request-actions");
          controls.append(btn("Godkend","",()=>respondPermissionRequest(item.id,"approve")));
          controls.append(btn("Afslå","secondary",()=>respondPermissionRequest(item.id,"decline")));
          controls.append(btn("Bed om uddybning","secondary",()=>respondPermissionRequest(item.id,"clarification")));
          row.append(controls);
        }
        permissionHost.append(row);
      });
    }
    const historyItems=[];
    if(!tasksResult.error) (tasksResult.data||[]).forEach(item=>{
      historyItems.push({at:item.created_at,title:"Roulette · "+(item.title||"Aktivitet"),detail:({waiting:"Afventer",revealed:"Sendt til chat",accepted:"Accepteret",declined:"Afslået",cancelled:"Annulleret"})[item.status]||item.status});
      if(item.resolved_at && ["accepted","declined","cancelled"].includes(item.status)) historyItems.push({at:item.resolved_at,title:"Roulette-afslutning",detail:(item.title||"Aktivitet")+" · "+item.status});
    });
    if(!rulesResult.error) (rulesResult.data||[]).forEach(item=>{
      historyItems.push({at:item.created_at,title:"Regelsæt · "+(item.title||"Fælles regelsæt"),detail:"Version "+item.version+" · "+(({draft:"Kladde",proposed:"Afventer",changes_requested:"Ændringer ønskes",accepted:"Accepteret",declined:"Afslået",withdrawn:"Trukket tilbage"})[item.status]||item.status)});
    });
    if(!permissionResult.error) (permissionResult.data||[]).forEach(item=>{
      historyItems.push({at:item.created_at,title:"Tilladelsesforespørgsel · "+item.title,detail:({pending:"Afventer",approved:"Godkendt",declined:"Afslået",clarification_requested:"Uddybning ønskes",withdrawn:"Trukket tilbage",superseded:"Forældet efter rolleafklaring"})[item.status]||item.status});
      if(item.responded_at) historyItems.push({at:item.responded_at,title:item.status==="superseded"?"Lukket ved rolleafklaring · "+item.title:"Beslutning · "+item.title,detail:item.response_note||(({approved:"Godkendt",declined:"Afslået",clarification_requested:"Uddybning ønskes",superseded:"Forældet efter rolleafklaring"})[item.status]||item.status)});
    });
    if(!roleHistoryResult.error) (roleHistoryResult.data||[]).forEach(item=>{
      const proposedPair=rolePairLabel(item.requested_initiator_role,item.requested_invitee_role);
      historyItems.push({at:item.created_at,title:"Rolleforslag",detail:proposedPair+" · "+({pending:"Afventer",approved:"Godkendt",declined:"Afslået",cancelled:"Trukket tilbage"})[item.status]});
      if(item.responded_at) historyItems.push({at:item.responded_at,title:"Rollebeslutning",detail:({approved:"Godkendt",declined:"Afslået",cancelled:"Trukket tilbage"})[item.status]||item.status});
      if(item.applied_at) historyItems.push({at:item.applied_at,title:"Rollefordeling trådt i kraft",detail:proposedPair});
    });
    if(roleHistoryResult.error) historyHost.append(el("p","small muted","Rollehistorikken kunne ikke indlæses fuldt ud."));
    if(!scheduleHistoryResult.error) (scheduleHistoryResult.data||[]).forEach(item=>{
      historyItems.push({at:item.created_at,title:(item.item_kind==="routine"?"Rutine · ":"Aftale · ")+item.title,detail:"Foreslået"});
      if(item.responded_at) historyItems.push({at:item.responded_at,title:"Planlægningssvar · "+item.title,detail:item.response_note||({accepted:"Aftalt",declined:"Afslået"}[item.status]||item.status)});
      if(item.cancelled_at) historyItems.push({at:item.cancelled_at,title:"Aftale annulleret · "+item.title,detail:"Annulleret"});
    });
    historyItems.sort((a,b)=>new Date(b.at||0)-new Date(a.at||0));
    if(scheduleHistoryResult.error) historyHost.append(el("p","small muted","Kalenderhændelser kunne ikke indlæses fuldt ud."));
    if(!historyItems.length) historyHost.append(el("p","small muted",scheduleHistoryResult.error?"Historikken kunne ikke indlæses lige nu.":"Der er endnu ingen registrerede hændelser."));
    else historyItems.slice(0,15).forEach(item=>{
      const row=el("div","control-room-row");
      row.append(el("strong","",item.title),el("span","small muted",(item.at?new Date(item.at).toLocaleString("da-DK",{dateStyle:"short",timeStyle:"short"}):"")+(item.detail?" · "+item.detail:"")));
      historyHost.append(row);
    });
    historyHost.append(el("p","small muted","Historikken viser registrerede hændelser og beslutninger – ikke chatindhold eller private Roulette-resultater, som du ikke har adgang til."));
    const actions=el("div","control-room-actions");
    actions.append(btn("Åbn relationsprofil","secondary",()=>{
      window.dominusOpenRelationshipRoom?.(relationship.id,"dynamic");
    }));
    root.append(actions);
  }



  function renderSchedulePanel(relationship,target,items=null,loadError=null) {
    const panel=el("div","dynamic-accordion relationship-schedule-panel");
    panel.append(el("strong","","Kalender og rutiner"));
    panel.append(el("p","small muted","Foreslå aftaler eller gentagne rutiner. Den anden part skal godkende, før de bliver fælles aftaler. Begge kan annullere en aftale."));
    const kind=el("select","schedule-kind");
    [["appointment","Enkelt aftale"],["routine","Gentagen rutine"]].forEach(([value,label])=>{const option=el("option","",label);option.value=value;kind.append(option);});
    const title=el("input","schedule-title");title.type="text";title.maxLength=100;title.placeholder="Titel på aftalen";
    const details=el("textarea","schedule-details");details.rows=3;details.maxLength=1200;details.placeholder="Beskriv formål og rammer for aftalen.";
    const start=el("input","schedule-start");start.type="datetime-local";
    const end=el("input","schedule-end");end.type="datetime-local";
    const recurrence=el("select","schedule-recurrence");
    [["none","Gentages ikke"],["daily","Dagligt"],["weekly","Ugentligt"],["monthly","Månedligt"]]
      .forEach(([value,label])=>{const option=el("option","",label);option.value=value;recurrence.append(option);});
    const until=el("input","schedule-until");until.type="date";
    const recurrenceFields=el("div","schedule-recurrence-fields");
    recurrenceFields.append(el("label","small muted","Gentag indtil"),until);
    recurrence.addEventListener("change",()=>{recurrenceFields.hidden=recurrence.value==="none";});
    recurrenceFields.hidden=true;
    const submit=btn("Foreslå aftale","",async()=>{
      if(!title.value.trim() || !details.value.trim() || !start.value) {
        say("Udfyld titel, beskrivelse og starttidspunkt.","error");return;
      }
      if(kind.value==="routine" && recurrence.value==="none") {
        say("En rutine skal have en gentagelsesfrekvens.","error");return;
      }
      if(recurrence.value!=="none" && !until.value) {
        say("Vælg en slutdato for den gentagne rutine.","error");return;
      }
      if(end.value && new Date(end.value)<=new Date(start.value)) {
        say("Sluttidspunktet skal ligge efter starttidspunktet.","error");return;
      }
      if(busy)return;
      busy=true;submit.disabled=true;
      const requestedUserId=user?.id;
      try {
        const {data,error}=await client.rpc("propose_relationship_schedule_item",{
          target_relationship_id:relationship.id,
          chosen_kind:kind.value,
          chosen_title:title.value.trim(),
          chosen_details:details.value.trim(),
          chosen_start_at:new Date(start.value).toISOString(),
          chosen_end_at:end.value?new Date(end.value).toISOString():null,
          chosen_recurrence:recurrence.value,
          chosen_recurrence_until:until.value?new Date(until.value+"T23:59:59").toISOString():null
        });
        if(user?.id!==requestedUserId)return;
        if(error || !data){say("Aftalen kunne ikke foreslås. Kontrollér oplysningerne, og prøv igen.","error");return;}
        say("Forslaget er sendt til den anden part til godkendelse.","success");
        await load();
      } catch {
        if(user?.id===requestedUserId)say("Aftalen kunne ikke foreslås på grund af en forbindelsesfejl.","error");
      } finally {busy=false;submit.disabled=false;}
    });
    const canEditSchedule=relationship.status==="active";
    [kind,title,details,start,end,recurrence,until,submit].forEach(control=>{control.disabled=!canEditSchedule;});
    if(!canEditSchedule)panel.append(el("p","small muted","Kalenderen er skrivebeskyttet, fordi relationen ikke er aktiv."));
    panel.append(kind,title,details,start,end,recurrence,recurrenceFields,submit);
    const list=el("div","schedule-items-list");
    panel.append(el("h4","section","Aftaler og rutiner"),list);
    target.append(panel);
    const renderItems=(rows)=>{
      if(!rows?.length){list.append(el("p","small muted","Der er ingen aftaler eller rutiner endnu."));return;}
      const now=Date.now();
      const priority=item=>{
        const startsAt=new Date(item.start_at).getTime();
        if(item.status==="accepted" && startsAt>=now)return 0;
        if(item.status==="pending")return 1;
        if(item.status==="accepted")return 2;
        return 3;
      };
      rows.slice().sort((a,b)=>{
        const order=priority(a)-priority(b);
        if(order!==0)return order;
        const delta=new Date(a.start_at)-new Date(b.start_at);
        return priority(a)>=2?-delta:delta;
      }).forEach(item=>{
        const row=el("div","control-room-row schedule-item-row");
        const state=({pending:"Afventer godkendelse",accepted:"Aftalt",declined:"Afslået",cancelled:"Annulleret",completed:"Gennemført"})[item.status]||item.status;
        const repeat=({none:"Én gang",daily:"Dagligt",weekly:"Ugentligt",monthly:"Månedligt"})[item.recurrence]||item.recurrence;
        row.append(el("strong","",(item.item_kind==="routine"?"Rutine · ":"Aftale · ")+item.title));
        row.append(el("span","small muted",new Date(item.start_at).toLocaleString("da-DK",{dateStyle:"medium",timeStyle:"short"})+" · "+repeat+" · "+state));
        row.append(el("p","small muted",item.details));
        if(item.recurrence_until)row.append(el("span","small muted","Gentager indtil "+new Date(item.recurrence_until).toLocaleDateString("da-DK")));
        if(item.response_note)row.append(el("p","small muted","Seneste svar: "+item.response_note));
        const actions=el("div","row schedule-item-actions");
        if(relationship.status==="active" && item.status==="pending" && item.created_by!==user.id) {
          actions.append(btn("Godkend","",()=>respondScheduleItem(item.id,"accept")));
          actions.append(btn("Afslå","secondary",()=>respondScheduleItem(item.id,"decline")));
        }
        if(relationship.status==="active" && ["pending","accepted"].includes(item.status)) {
          actions.append(btn("Annullér","secondary",()=>cancelScheduleItem(item.id)));
        }
        if(relationship.status==="active" && item.status==="accepted" && item.recurrence==="none" && new Date(item.start_at)<=new Date()) {
          actions.append(btn("Markér gennemført","secondary",()=>completeScheduleItem(item.id)));
        }
        if(actions.children.length)row.append(actions);
        list.append(row);
      });
    };
    if(items!==null) {
      if(loadError)list.append(el("p","small muted","Kalenderen kunne ikke indlæses lige nu."));
      else renderItems(items);
    } else {
      client.from("relationship_schedule_items")
        .select("id,item_kind,title,details,start_at,end_at,recurrence,recurrence_until,status,created_by,response_note,created_at,responded_at,cancelled_at")
        .eq("relationship_id",relationship.id).order("start_at",{ascending:false}).limit(30)
        .then(({data,error})=>{if(!panel.isConnected)return;if(error)list.append(el("p","small muted","Kalenderen kunne ikke indlæses lige nu."));else renderItems(data||[]);});
    }
  }

  function renderPermissionRequestForm(relationship,target) {
    const panel=el("div","dynamic-accordion permission-request-panel");
    panel.append(el("strong","","Tilladelsescenter"));
    panel.append(el("p","small muted","Send en konkret forespørgsel til relationens styrende part. Den anden part kan godkende, afslå eller bede om uddybning. En forespørgsel er ikke en automatisk tilladelse."));
    const category=el("select","permission-request-category");
    [["activity","Aktivitet"],["schedule","Planlægning"],["purchase","Køb"],["communication","Kommunikation"],["other","Andet"]]
      .forEach(([value,label])=>{const option=el("option","",label);option.value=value;category.append(option);});
    category.setAttribute("aria-label","Kategori");
    const title=el("input","permission-request-title");
    title.type="text";title.maxLength=100;title.placeholder="Kort overskrift";
    title.setAttribute("aria-label","Overskrift på forespørgsel");
    const details=el("textarea","permission-request-details");
    details.maxLength=1200;details.rows=3;details.placeholder="Beskriv præcist, hvad du spørger om, og eventuelle relevante rammer.";
    details.setAttribute("aria-label","Beskrivelse af forespørgsel");
    const requestedFor=el("input","permission-request-date");
    requestedFor.type="datetime-local";
    requestedFor.setAttribute("aria-label","Ønsket tidspunkt, valgfrit");
    const submit=btn("Send forespørgsel","",async()=>{
      if(!title.value.trim() || !details.value.trim()) {
        say("Udfyld både overskrift og beskrivelse.","error");return;
      }
      if(busy)return;
      busy=true;submit.disabled=true;
      const requestedUserId=user?.id;
      try {
        const {data,error}=await client.rpc("request_relationship_permission",{
          target_relationship_id:relationship.id,
          request_category:category.value,
          request_title:title.value.trim(),
          request_details:details.value.trim(),
          requested_for:requestedFor.value?new Date(requestedFor.value).toISOString():null
        });
        if(user?.id!==requestedUserId)return;
        if(error || !data) {say("Forespørgslen kunne ikke sendes. Kontrollér indholdet, og prøv igen.","error");return;}
        say("Forespørgslen er sendt til relationens styrende part.","success");
        await load();
      } catch {
        if(user?.id===requestedUserId)say("Forespørgslen kunne ikke sendes på grund af en forbindelsesfejl.","error");
      } finally {busy=false;submit.disabled=false;}
    });
    panel.append(category,title,details,requestedFor,submit);
    const history=el("div","permission-request-history");
    panel.append(el("h4","section","Dine forespørgsler"),history);
    target.append(panel);
    client.from("relationship_permission_requests")
      .select("id,title,request_category,status,requested_for,requester_follow_up,response_note,created_at")
      .eq("relationship_id",relationship.id).eq("requested_by",user.id)
      .order("created_at",{ascending:false}).limit(10)
      .then(({data,error})=>{
        if(!panel.isConnected)return;
        if(error){history.append(el("p","small muted","Dine forespørgsler kunne ikke indlæses."));return;}
        if(!data?.length){history.append(el("p","small muted","Du har endnu ikke sendt en forespørgsel."));return;}
        data.forEach(item=>{
          const row=el("div","control-room-row");
          const state=({pending:"Afventer svar",approved:"Godkendt",declined:"Afslået",clarification_requested:"Uddybning ønskes",withdrawn:"Trukket tilbage",superseded:"Forældet efter rolleafklaring"})[item.status]||item.status;
          row.append(el("strong","",item.title),el("span","small muted",state));
          if(item.response_note)row.append(el("p","small muted","Svar: "+item.response_note));
          if(item.requester_follow_up)row.append(el("p","small muted","Din uddybning: "+item.requester_follow_up));
          if(item.status==="clarification_requested") {
            const follow=el("textarea","permission-request-details");
            follow.rows=2;follow.maxLength=1200;follow.placeholder="Skriv den ønskede uddybning";
            follow.setAttribute("aria-label","Uddybning af din tilladelsesforespørgsel");
            const send=btn("Send uddybning","secondary",()=>revisePermissionRequest(item.id,follow.value));
            row.append(follow,send);
          }
          if(["pending","clarification_requested"].includes(item.status)) {
            row.append(btn("Træk forespørgslen tilbage","secondary",()=>withdrawPermissionRequest(item.id)));
          }
          history.append(row);
        });
      });
  }

  function renderPointsPanel(relationship,target,ownRole) {
    const relationRoleState=relationshipRoles(relationship);
    const canManagePoints=ownRole==="dominant"||
      (relationRoleState.mine==="undefined"&&relationRoleState.other==="undefined");
    const panel=el("details","dynamic-accordion points-panel");
    const summary=el("summary","","Pointssystem");
    const content=el("div","ruleset-content");
    panel.append(summary,content);target.append(panel);
    const labels={
      skammekrog:"Skammekrog",write_list:"Skrivestraf på huskeliste",extra_roulette:"Ekstra Roulette-opgave",
      lower_message_limit:"Sænket beskedgrænse",hide_online:"Skjult online-status",lock_gallery:"Låst galleri",
      apology_letter:"Undskyldningsbrev",recovery_task:"Genoprettelsesopgave",extra_messages:"Ekstra beskeder",
      gallery_access_offer:"Tilbud om galleriadgang",special_task:"Særlig opgave"
    };
    let saving=false;
    async function refresh(){
      const [stateResult,settingsResult,entriesResult,actionsResult]=await Promise.all([
        client.rpc("get_relationship_points_state",{target_relationship_id:relationship.id}),
        client.rpc("get_relationship_control_settings",{target_relationship_id:relationship.id}),
        client.from("relationship_point_entries").select("id,delta,reason,created_at")
          .eq("relationship_id",relationship.id).order("created_at",{ascending:false}).limit(12),
        client.from("relationship_point_actions").select("id,created_by,action_type,action_code,reason,created_at,expires_at,paused_at,revoked_at")
          .eq("relationship_id",relationship.id).order("created_at",{ascending:false}).limit(12)
      ]);
      if(!panel.isConnected)return;
      content.replaceChildren();
      if(stateResult.error||settingsResult.error){
        content.append(el("p","small muted","Pointssystemets status kunne ikke indlæses lige nu."));
        return;
      }
      const state=stateResult.data||{},settings=settingsResult.data?.points||{};
      const entries=entriesResult.data||[],actions=actionsResult.data||[];
      const line=el("div","control-room-row");
      line.append(el("strong","",String(state.balance??0)+" point"),
        el("span","small muted","Nulstilling: "+({never:"Aldrig",day:"Dagligt",week:"Ugentligt",month:"Månedligt",year:"Årligt"}[state.reset_period]||"—")+" · "+(state.timezone||"Europe/Copenhagen")));
      content.append(line);
      if(!state.enabled){
        content.append(el("p","small muted","Pointssystemet er ikke slået til i det senest accepterede Remote-regelsæt. Top kan foreslå indstillinger i en ny version; de træder først i kraft efter accept."));
      }else{
        const negative=Number(state.punishment_threshold),positive=Number(state.reward_threshold),balance=Number(state.balance||0);
        const statusText=balance<=negative
          ?"Straffetærsklen er nået · Top skal selv vælge, om der skal handles."
          :balance>=positive
            ?"Belønningstærsklen er nået · Top skal selv vælge, om der skal handles."
            :"Straffetærskel: "+negative+" ("+(balance-negative)+" point til grænsen) · Belønningstærskel: +"+positive+" ("+(positive-balance)+" point tilbage).";
        content.append(el("p","notice",statusText));
      }
      if(entriesResult.error)content.append(el("p","small muted","Point-historikken kunne ikke indlæses."));
      else if(!entries.length)content.append(el("p","small muted","Der er endnu ingen pointposter."));
      else{
        content.append(el("strong","","Historik"));
        entries.forEach(entry=>{
          const row=el("div","control-room-row");
          row.append(el("strong","",(entry.delta>0?"+":"")+entry.delta+" point"),
            el("span","small muted",new Date(entry.created_at).toLocaleString("da-DK",{dateStyle:"short",timeStyle:"short"})));
          row.append(el("p","small muted",entry.reason));
          content.append(row);
        });
      }
      if(actionsResult.error)content.append(el("p","small muted","Pointkonsekvenser kunne ikke indlæses."));
      else if(actions.length){
        content.append(el("strong","","Konsekvenser og belønninger"));
        actions.forEach(action=>{
          const stateLabel=action.revoked_at?"Trukket tilbage":action.paused_at?"Frosset under pause":action.expires_at&&new Date(action.expires_at)>new Date()?"Aktiv":"Udløbet";
          const row=el("div","control-room-row");
          row.append(el("strong","",labels[action.action_code]||action.action_code),
            el("span","small muted",stateLabel+(action.expires_at?" · til "+new Date(action.expires_at).toLocaleString("da-DK",{dateStyle:"short",timeStyle:"short"}):"")));
          row.append(el("p","small muted",action.reason));
          if(canManagePoints&&action.created_by===user.id&&action.action_type==="punishment"&&!action.revoked_at&&action.expires_at&&new Date(action.expires_at)>new Date()){
            row.append(btn("Træk tilbage","secondary",async()=>{
              const {error}=await client.rpc("revoke_relationship_point_action",{target_action_id:action.id});
              if(error){say("Konsekvensen kunne ikke trækkes tilbage.","error");return;}
              say("Konsekvensen er trukket tilbage.","success");await refresh();
            }));
          }
          content.append(row);
        });
      }
      if(canManagePoints&&relationship.status==="active"&&state.enabled){
        const pointForm=el("div","control-room-activity");
        pointForm.append(el("strong","","Registrér point"));
        const amount=el("input");amount.type="number";amount.min="1";amount.max="100";amount.step="1";amount.value="1";amount.setAttribute("aria-label","Antal point");
        const reason=el("textarea");reason.rows=2;reason.maxLength=500;reason.placeholder="Påkrævet begrundelse";reason.setAttribute("aria-label","Begrundelse for point");
        const pointActions=el("div","row");
        const add=(delta,buttonLabel)=>{
          const actionButton=btn(buttonLabel,"secondary",async()=>{
            if(saving||!reason.value.trim()||!amount.value)return;
            saving=true;actionButton.disabled=true;
            const {error}=await client.rpc("add_relationship_points",{
              target_relationship_id:relationship.id,target_delta:delta*Number(amount.value),target_reason:reason.value.trim()
            });
            saving=false;actionButton.disabled=false;
            if(error){say("Pointene kunne ikke registreres. Kontrollér begrundelse og aktivt regelsæt.","error");return;}
            reason.value="";say("Pointposten er registreret.","success");await refresh();
          });
          pointActions.append(actionButton);
        };
        add(1,"Giv pluspoint");add(-1,"Giv minuspoint");
        pointForm.append(amount,reason,pointActions);content.append(pointForm);

        const catalogue=el("div","control-room-activity");
        catalogue.append(el("strong","","Vælg en konsekvens eller belønning"));
        const select=el("select");
        const addGroup=(kind,items)=>{
          (items||[]).filter(code=>kind==="punishment"
            ?["skammekrog","lower_message_limit","hide_online","lock_gallery"].includes(code)
            :["extra_messages"].includes(code)).forEach(code=>{
            const option=el("option","",(kind==="punishment"?"Straf · ":"Belønning · ")+(labels[code]||code));
            option.value=kind+":"+code;select.append(option);
          });
        };
        addGroup("punishment",settings.punishments);addGroup("reward",settings.rewards);
        const duration=el("input");duration.type="number";duration.min="1";duration.max="10080";duration.value="60";duration.setAttribute("aria-label","Varighed i minutter");
        const configValue=el("input");configValue.type="number";configValue.min="1";configValue.max="3";configValue.value="1";configValue.setAttribute("aria-label","Beskedantal eller grænse");
        const actionReason=el("textarea");actionReason.rows=2;actionReason.maxLength=500;actionReason.placeholder="Påkrævet begrundelse for valget";
        const apply=btn("Registrér valg","",async()=>{
          if(saving||!select.value||!actionReason.value.trim())return;
          const [type,code]=select.value.split(":");
          const config=code==="lower_message_limit"?{limit:Number(configValue.value)}:code==="extra_messages"?{count:Number(configValue.value)}:{};
          saving=true;apply.disabled=true;
          const {error}=await client.rpc("apply_relationship_point_action",{
            target_relationship_id:relationship.id,target_action_type:type,target_action_code:code,
            target_reason:actionReason.value.trim(),target_duration_minutes:Number(duration.value),target_action_config:config
          });
          saving=false;apply.disabled=false;
          if(error){say("Valget kunne ikke registreres. Kontrollér katalog, varighed og indstillinger.","error");return;}
          actionReason.value="";say("Valget er registreret. Det udløber automatisk.","success");await refresh();
        });
        catalogue.append(select,duration,configValue,actionReason,apply);
        if(!select.options.length)catalogue.append(el("p","small muted","Der er ingen aktive katalogvalg i det accepterede regelsæt."));
        content.append(catalogue);
      }
    }
    refresh();
  }

  function renderAskPermissionPanel(relationship,target,ownRole){
    const relationRoleState=relationshipRoles(relationship);
    const canRespondToAsk=ownRole==="dominant"||
      (relationRoleState.mine==="undefined"&&relationRoleState.other==="undefined");
    const panel=el("details","dynamic-accordion ask-permission-panel");
    panel.append(el("summary","","Anmod om lov til at spørge"));
    const content=el("div","ruleset-content");panel.append(content);target.append(panel);
    async function refresh(){
      const [settingsResult,requestsResult]=await Promise.all([
        client.rpc("get_relationship_control_settings",{target_relationship_id:relationship.id}),
        client.from("relationship_ask_requests").select("id,requester_id,status,created_at,expires_at,responded_at,response_note,grant_type,grant_expires_at")
          .eq("relationship_id",relationship.id).order("created_at",{ascending:false}).limit(10)
      ]);
      if(!panel.isConnected)return;
      content.replaceChildren();
      if(settingsResult.error||requestsResult.error){content.append(el("p","small muted","Anmodningsstatus kunne ikke indlæses."));return;}
      const enabled=settingsResult.data?.ask_permission?.enabled===true;
      if(!enabled){content.append(el("p","small muted","Funktionen er ikke slået til i det senest accepterede Remote-regelsæt."));return;}
      const requests=requestsResult.data||[];
      if(!requests.length)content.append(el("p","small muted","Der er endnu ingen anmodninger."));
      requests.forEach(item=>{
        const mine=item.requester_id===user.id;
        const expired=item.status==="pending"&&new Date(item.expires_at)<=new Date();
        const state=expired?"Udløbet":({pending:"Afventer Top",allowed:item.grant_type==="single_message"?"Én besked tilladt":"Tidsvindue åbnet",declined:"Ikke nu",consumed:"Tilladelsen brugt",expired:"Udløbet",cancelled:"Annulleret"})[item.status]||item.status;
        const row=el("div","control-room-row");
        row.append(el("strong","",mine?"Din anmodning":"Anmodning fra modparten"),
          el("span","small muted",state+" · "+new Date(item.created_at).toLocaleString("da-DK",{dateStyle:"short",timeStyle:"short"})));
        if(item.response_note)row.append(el("p","small muted",item.response_note));
        if(item.grant_expires_at&&item.status==="allowed")row.append(el("p","small muted","Tilladelsen udløber "+new Date(item.grant_expires_at).toLocaleString("da-DK",{dateStyle:"short",timeStyle:"short"})));
        if(canRespondToAsk&&relationship.status==="active"&&item.status==="pending"&&!expired&&!mine){
          const minutes=el("input");minutes.type="number";minutes.min="1";minutes.max="1440";minutes.value="15";minutes.setAttribute("aria-label","Tidsvindue i minutter");
          const note=el("input");note.type="text";note.maxLength=240;note.placeholder="Kort besked ved afslag (valgfri)";
          row.append(minutes,note,
            btn("Tillad én besked","",()=>respond(item.id,"allow","single_message",1,null)),
            btn("Tillad tidsvindue","secondary",()=>respond(item.id,"allow","time_window",Number(minutes.value),null)),
            btn("Ikke nu","secondary",()=>respond(item.id,"decline",null,null,note.value.trim()||null)));
        }
        content.append(row);
      });
    }
    async function respond(id,decision,grantType,minutes,note){
      const {error}=await client.rpc("respond_permission_to_ask",{
        target_request_id:id,target_decision:decision,target_grant_type:grantType,
        target_grant_minutes:minutes,target_response_note:note
      });
      if(error){say("Anmodningen kunne ikke behandles. Kontrollér, at den stadig er aktiv.","error");return;}
      say(decision==="allow"?"Tilladelsen er givet.":"Anmodningen er afslået.","success");await refresh();
    }
    refresh();
  }

  async function renderAssignedTaskModule(relationship,target) {
    const panel=el("details","dynamic-accordion slave-task-module");
    panel.open=true;
    const heading=el("summary","");
    heading.append(el("strong","","Mine opgaver"));
    panel.append(heading);
    panel.append(el("p","small muted","Her finder du opgaver, der er sendt direkte til dig i denne relation. Du bestemmer selv, om du vil acceptere eller afslå. Accepterede opgaver kan altid stoppes."));
    if(relationship.status!=="active")panel.append(el("p","small muted","Relationen er ikke aktiv. Opgaverne vises som historik; nye opgaver kan ikke accepteres eller færdigmeldes."));
    const list=el("div","task-inbox-list");
    panel.append(list);
    target.append(panel);
    const requestedUserId=user?.id;
    const {data:tasks,error}=await client.from("relationship_tasks")
      .select("id,title,description,due_at,mode,intensity,status,response_note,created_by,created_at,accepted_at,completed_at,cancelled_at,approval_required,evidence_required,approved_at,revision_reason,decline_reason,submission_count")
      .eq("relationship_id",relationship.id)
      .eq("assigned_to",requestedUserId)
      .order("created_at",{ascending:false})
      .limit(50);
    if(!panel.isConnected || user?.id!==requestedUserId)return;
    if(error){
      list.append(el("p","small muted","Dine opgaver kunne ikke indlæses lige nu."));
      return;
    }
    const items=tasks||[];
    const pending=items.filter(task=>task.status==="proposed");
    const active=items.filter(task=>["accepted","submitted","revision_requested"].includes(task.status));
    const history=items.filter(task=>["approved","completed","declined","cancelled"].includes(task.status));
    const statusLabels={proposed:"Afventer dit svar",accepted:"Accepteret · afventer indsendelse",submitted:"Indsendt · afventer godkendelse",revision_requested:"Ændringer ønskes",approved:"Godkendt",completed:"Afsluttet",declined:"Afslået",cancelled:"Stoppet"};
    const modeLabels={remote:"Remote",in_person:"Fysisk",hybrid:"Remote eller fysisk"};
    const intensityLabels={low:"Lav",moderate:"Moderat",high:"Høj"};
    const dateLabel=value=>value?new Date(value).toLocaleString("da-DK",{dateStyle:"medium",timeStyle:"short"}):"Ikke angivet";
    async function changeTask(task,patch,successMessage){
      const controls=panel.querySelectorAll("button,textarea");
      controls.forEach(control=>control.disabled=true);
      const {data,error}=await client.from("relationship_tasks")
        .update(patch).eq("id",task.id).select("id").maybeSingle();
      if(error||!data){
        controls.forEach(control=>control.disabled=false);
        say("Opgaven kunne ikke opdateres. Kontrollér relationens status, og prøv igen.","error");
        return;
      }
      say(successMessage,"success");
      panel.remove();
      renderAssignedTaskModule(relationship,target);
    }
    function renderGroup(label,group){
      const section=el("section","task-inbox-group");
      section.append(el("h4","section",label+" · "+group.length));
      if(!group.length){
        section.append(el("p","small muted",label==="Afventer dit svar"?"Der er ingen opgaver, der venter på dig.":label==="I gang"?"Du har ingen aktive opgaver.":"Der er endnu ingen afsluttede opgaver."));
      }
      group.forEach(async task=>{
        const card=el("article","task-inbox-card");
        const meta=el("p","small muted",statusLabels[task.status]+" · "+(modeLabels[task.mode]||task.mode)+" · Intensitet: "+(intensityLabels[task.intensity]||task.intensity));
        card.append(el("strong","",task.title),meta);
        if(task.description)card.append(el("p","",task.description));
        card.append(el("p","small muted","Deadline: "+dateLabel(task.due_at)));
        if(task.approval_required) {
          const [submissionResult,eventResult]=await Promise.all([
            client.from("relationship_task_submissions").select("id,submission_number,submission_text,evidence_object_path,created_at")
              .eq("task_id",task.id).order("submission_number",{ascending:false}).limit(10),
            client.from("relationship_task_events").select("event_type,reason,created_at")
              .eq("task_id",task.id).order("created_at",{ascending:false}).limit(20)
          ]);
          if(submissionResult.error||eventResult.error) {
            card.append(el("p","small muted","Opgavens indsendelseshistorik kunne ikke indlæses."));
          } else {
            const history=el("details","task-event-history");
            history.append(el("summary","","Indsendelser og beslutninger"));
            (submissionResult.data||[]).forEach(item=>{
              const entry=el("div","task-submission-history");
              entry.append(el("strong","","Indsendelse "+item.submission_number),
                el("span","small muted",dateLabel(item.created_at)));
              if(item.submission_text)entry.append(el("p","",item.submission_text));
              if(item.evidence_object_path)entry.append(btn("Hent privat dokumentation","secondary",async()=>{
                const {data,error}=await client.storage.from("relationship-task-evidence").download(item.evidence_object_path);
                if(error||!data){say("Dokumentationen er ikke længere tilgængelig.","error");return;}
                const url=URL.createObjectURL(data),a=document.createElement("a");
                a.href=url;a.download=item.evidence_object_path.split("/").pop()||"dokumentation";
                document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),30000);
              }));
              history.append(entry);
            });
            (eventResult.data||[]).forEach(event=>{
              history.append(el("p","small muted",dateLabel(event.created_at)+" · "+
                ({proposed:"Oprettet",accepted:"Accepteret",submitted:"Indsendt",revision_requested:"Ændring ønsket",approved:"Godkendt",declined:"Afslået",cancelled:"Stoppet"}[event.event_type]||event.event_type)+
                (event.reason?" · "+event.reason:"")));
            });
            card.append(history);
          }
        }
        if(task.status==="proposed"){
          const actions=el("div","row");
          const acceptButton=btn("Acceptér opgave","",()=>changeTask(task,{status:"accepted"},"Opgaven er accepteret."));
          acceptButton.disabled=relationship.status!=="active";
          actions.append(acceptButton);
          actions.append(btn("Afslå","secondary",()=>{
            const reason=window.prompt("Hvorfor afslår du opgaven? Begrundelsen gemmes i historikken.");
            if(!reason?.trim()){say("En begrundelse er nødvendig for at afslå opgaven.","error");return;}
            (async()=>{const {error}=await client.rpc("decline_relationship_task",{target_task_id:task.id,target_reason:reason.trim()});if(error){say("Opgaven kunne ikke afslås. Kontrollér, at den stadig afventer dit svar.","error");return;}say("Opgaven er afslået.","success");await load();})();
          }));
          card.append(actions);
        }else if(task.approval_required && ["accepted","revision_requested","submitted"].includes(task.status)){
          if(task.status==="submitted") {
            card.append(el("p","notice","Din indsendelse afventer den styrende parts godkendelse."));
            card.append(btn("Stop opgaven","secondary",()=>{
              if(window.confirm("Vil du stoppe denne opgave? Den bliver registreret som stoppet.")){
                changeTask(task,{status:"cancelled"},"Opgaven er stoppet.");
              }
            }));
          } else {
          if(task.revision_reason)card.append(el("p","notice","Ændringer ønskes: "+task.revision_reason));
          const submissionText=el("textarea","task-submission-text");
          submissionText.rows=3;submissionText.maxLength=3000;
          submissionText.placeholder="Valgfri status eller forklaring til indsendelsen";
          submissionText.setAttribute("aria-label","Tekst til opgaveindsendelse");
          const evidence=el("input","task-submission-evidence");
          evidence.type="file";evidence.accept="image/jpeg,image/png,image/webp,application/pdf";
          evidence.setAttribute("aria-label","Valgfri privat dokumentation");
          const evidenceLabel=el("label","small muted",task.evidence_required?"Dokumentation (påkrævet)":"Dokumentation (valgfri)");
          card.append(el("label","small muted","Din indsendelse"),submissionText,evidenceLabel,evidence);
          const submitButton=btn("Indsend til godkendelse","",async()=>{
            if(relationship.status!=="active"){say("Opgaver kan kun indsendes i en aktiv relation.","error");return;}
            const file=evidence.files?.[0]||null;
            if(task.evidence_required&&!file){say("Denne opgave kræver dokumentation.","error");return;}
            if(file && (file.size>10*1024*1024 || !["image/jpeg","image/png","image/webp","application/pdf"].includes(file.type))){
              say("Dokumentationen skal være JPG, PNG, WebP eller PDF og højst 10 MB.","error");return;
            }
            const controls=panel.querySelectorAll("button,input,textarea");
            controls.forEach(control=>control.disabled=true);
            let objectPath=null;
            try {
              if(file){
                const safeName=file.name.replace(/[^a-zA-Z0-9._-]/g,"_").slice(-100)||"evidence";
                objectPath=relationship.id+"/"+task.id+"/"+user.id+"/"+crypto.randomUUID()+"-"+safeName;
                const {error:uploadError}=await client.storage.from("relationship-task-evidence").upload(objectPath,file,{contentType:file.type,upsert:false});
                if(uploadError)throw uploadError;
              }
              const {error}=await client.rpc("submit_relationship_task",{
                target_task_id:task.id,
                target_submission_text:submissionText.value.trim()||null,
                target_evidence_object_path:objectPath
              });
              if(error)throw error;
              say("Din indsendelse er sendt til godkendelse.","success");
              panel.remove();renderAssignedTaskModule(relationship,target);
            } catch(error) {
              if(objectPath)await client.storage.from("relationship-task-evidence").remove([objectPath]).catch(()=>null);
              controls.forEach(control=>control.disabled=false);
              say(error?.message?.includes("Evidence is required")?"Denne opgave kræver dokumentation.":"Indsendelsen kunne ikke gemmes. Kontrollér relationen og prøv igen.","error");
            }
          });
          submitButton.disabled=relationship.status!=="active";
          card.append(submitButton);
          card.append(btn("Stop opgaven","secondary",()=>{
            if(window.confirm("Vil du stoppe denne opgave? Den bliver registreret som stoppet.")){
              changeTask(task,{status:"cancelled"},"Opgaven er stoppet.");
            }
          }));
          }
        }else if(task.status==="accepted"){ 
          const response=el("textarea","task-response-note");
          response.maxLength=1000;
          response.rows=3;
          response.placeholder="Valgfri tilbagemelding til den styrende part";
          response.value=task.response_note||"";
          card.append(el("label","", "Din tilbagemelding"),response);
          const actions=el("div","row");
          actions.append(btn("Gem tilbagemelding","secondary",()=>changeTask(task,{response_note:response.value},"Din tilbagemelding er gemt.")));
          const completeButton=btn("Markér som udført","",()=>changeTask(task,{status:"completed"},"Opgaven er markeret som udført."));
          completeButton.disabled=relationship.status!=="active";
          actions.append(completeButton);
          actions.append(btn("Stop opgaven","secondary",()=>{
            if(window.confirm("Vil du stoppe denne opgave? Den bliver registreret som stoppet.")){
              changeTask(task,{status:"cancelled"},"Opgaven er stoppet.");
            }
          }));
          card.append(actions);
          }
        }else if(task.status==="submitted"){
          card.append(el("p","small muted","Din indsendelse afventer den styrende parts gennemgang."));
        }else{
          if(task.response_note)card.append(el("p","small muted","Din tilbagemelding: "+task.response_note));
          if(task.decline_reason)card.append(el("p","small muted","Begrundelse for afslag: "+task.decline_reason));
          if(task.decline_reason)card.append(el("p","small muted","Begrundelse: "+task.decline_reason));
          if(task.approved_at)card.append(el("p","small muted","Godkendt: "+dateLabel(task.approved_at)));
          if(task.completed_at)card.append(el("p","small muted","Afsluttet: "+dateLabel(task.completed_at)));
          if(task.cancelled_at)card.append(el("p","small muted","Stoppet: "+dateLabel(task.cancelled_at)));
        }
        section.append(card);
      });
      list.append(section);
    }
    renderGroup("Afventer dit svar",pending);
    renderGroup("Indsendt til godkendelse",submitted);
    renderGroup("I gang",active);
    renderGroup("Historik",history);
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
    const bothUndecided=ownRelationRole==="undefined"&&partnerRelationRole==="undefined";
    const canManagePause=ownRelationRole==="dominant"||bothUndecided;
    const canPauseRelationship=canManagePause;
    identity.append(el("span","small muted",rolePairLabel(r.initiator_relation_role,r.invitee_relation_role)+(person?.city?" · "+person.city:"")));
    heading.append(identity,el("span","pill relationship-state",r.status === "active" ? "AKTIV" : r.status === "paused" ? "SAT PÅ PAUSE" : "AFSLUTTET"));
    relationship.append(heading);
    const body = el("div","relationship-body");
    const actions = el("div","row relationship-actions");
    if (r.status === "active" && canPauseRelationship) actions.append(btn("Sæt på pause","secondary",() => updateRelationship(r.id,"paused")));
    if (r.status === "paused" && canManagePause) actions.append(btn("Genoptag","",() => updateRelationship(r.id,"active")));
    if (r.status === "active" && ["sub","slave"].includes(ownRelationRole)) {
      actions.append(el("p","small muted","Du kan altid afslutte relationen. Pause og genoptagelse styres af Top."));
    }
    if (r.status !== "ended") actions.append(btn("Afslut relation","secondary",() => updateRelationship(r.id,"ended")));
    if (r.status === "ended") body.append(el("p","small muted","Denne relation er afsluttet. Du kan se tidligere opgaver og regelsæt, men ikke oprette eller ændre aftaler."));
    body.append(actions);

    if (r.status === "active") {
      const pendingRoleChange = roleChangeRequests.find(q=>q.relationship_id===r.id);
      const rolePanel = el("div","dynamic-accordion role-change-panel");
      rolePanel.append(el("strong","","Rollefordeling"));
      if (pendingRoleChange) {
        const proposed = rolePairLabel(pendingRoleChange.requested_initiator_role,pendingRoleChange.requested_invitee_role);
        if (pendingRoleChange.requested_by === user.id) {
          rolePanel.append(el("p","small muted","Dit forslag ("+proposed+") afventer den anden parts godkendelse."));
          rolePanel.append(btn("Træk rolleforslaget tilbage","secondary",()=>respondRoleChange(pendingRoleChange.id,"cancel")));
        } else {
          rolePanel.append(el("p","small muted","Den anden part foreslår en ny rollefordeling: "+proposed+". Den træder først i kraft, hvis du godkender."));
          const responseActions=el("div","row");
          responseActions.append(btn("Godkend rolleændring","",()=>respondRoleChange(pendingRoleChange.id,"approve")));
          responseActions.append(btn("Afslå","secondary",()=>respondRoleChange(pendingRoleChange.id,"decline")));
          rolePanel.append(responseActions);
        }
      } else if (roleChangeLoadError) {
        rolePanel.append(el("p","small muted","Rolleændringer er låst, indtil status kan kontrolleres."));
      } else {
        const roleLabel=el("label","role-choice-label","Foreslå din ønskede rolle");
        const roleChoice=el("select","role-choice-select");
        [["undefined","Ubestemt"],["dominant","Styrende part (Hersker/Herskerinde)"],["sub","Sub"],["slave","Slave"]]
          .forEach(([value,label])=>{const option=el("option","",label);option.value=value;roleChoice.append(option);});
        roleChoice.value=ownRelationRole==="undefined"?"undefined":ownRelationRole;
        roleLabel.append(roleChoice);
        rolePanel.append(roleLabel);
        rolePanel.append(btn("Foreslå rolleændring","secondary",()=>requestRoleChange(r.id,roleChoice.value)));
        rolePanel.append(el("p","small muted","Ingen ændring sker, før den anden part har godkendt forslaget. I kan altid afslå."));
      }
      body.append(rolePanel);
    }

    renderPointsPanel(r,body,ownRelationRole);
    renderAskPermissionPanel(r,body,ownRelationRole);

    const tasks = el("div","dynamic-accordion");
    tasks.append(el("strong","","Opgaver fra Roulette"));
    tasks.append(el("p","small muted","Roulette-resultater håndteres her. Direkte tildelte opgaver findes i opgavemodulet nedenfor og kan accepteres eller afslås uafhængigt af Roulette."));
    body.append(tasks);
    if(["sub","slave","undefined"].includes(ownRelationRole)) {
      renderAssignedTaskModule(r,body);
      if(r.status==="active" && ["sub","slave"].includes(ownRelationRole))renderPermissionRequestForm(r,body);
    }
    // The governing participant and both Ubestemt participants get the shared calendar in the control room.
    // Only the assigned Sub/Slave needs the relationship-card entry point.
    if(r.status==="active" && ["sub","slave"].includes(ownRelationRole)) {
      renderSchedulePanel(r,body);
    }

    const rules = el("details","dynamic-accordion ruleset-panel");
    const rulesHeading = el("summary","");
    rulesHeading.append(el("strong","","Regelsæt"),el("span","small muted","Remote og fysisk – hver for sig"));
    const rulesContent = el("div","ruleset-content");
    rules.append(rulesHeading,rulesContent);
    body.append(rules);
    relationship.append(body);
    target.append(relationship);
    if (r.status !== "active") rulesContent.append(el("p","small muted",r.status === "paused" ? "Relationen er på pause. Regelsættet vises kun til læsning, indtil relationen genoptages." : "Relationen er afsluttet. Regelsættet vises som historik."));
    renderRuleset(r,person,otherId,rulesContent);
  }


  const RULESET_BANKS = {
    in_person: [
      ["physical_greeting","Hilsen","Hvordan skal Sub/Slave hilse på den styrende part?",["Kysser fødder efter udtrykkeligt ja","Bukker","Nejer","Knæler kort ved hilsen","Giver hånd","Aftalt verbal hilsen","Ingen fast hilsen"]],
      ["physical_arrival","Hjemkomst","Hvordan skal Sub/Slave modtage den styrende part ved hjemkomst?",["Går i møde","Afventer ved indgangen","Bruger aftalt hilsen","Afventer instruktion","Ingen fast rutine"]],
      ["physical_farewell","Afsked","Hvordan skal Sub/Slave tage fysisk afsked?",["Bukker eller nejer","Aftalt verbal afsked","Kysser hånd efter udtrykkeligt ja","Almindelig afsked","Ingen fast rutine"]],
      ["physical_public_greeting","Offentligt","Hvordan gælder hilsereglen foran andre?",["Samme hilsen som privat","Diskret hilsen","Kun efter konkret aftale","Almindelig social hilsen"]],
      ["physical_title","Tiltale","Hvordan skal Sub/Slave tiltale den styrende part?",["Herre","Hersker","Herskerinde","Master","Mistress","Sir","Ma'am","Fornavn","Anden aftalt titel"]],
      ["physical_interrupt","Afbrydelser","Må Sub/Slave afbryde den styrende part?",["Kun ved akut behov","Beder først om ordet","Ved praktisk behov","Frit","Ingen fast regel"]],
      ["physical_response","Svarform","Hvordan skal Sub/Slave svare på spørgsmål?",["Kort og præcist","Uddybende","Med aftalt tiltale","Almindeligt og respektfuldt"]],
      ["physical_leave_room","Forlade rummet","Skal Sub/Slave give besked før rummet forlades?",["Altid","Ved bestemte situationer","Kun ved fælles aktiviteter","Nej"]],
      ["physical_position","Position","Hvordan placerer Sub/Slave sig, når den styrende part sidder?",["Sidder ved siden af","Sidder på en aftalt plads","Sidder på gulvet efter aftale","Afventer instruktion","Ingen fast regel"]],
      ["physical_standing","Stående","Hvordan står Sub/Slave ved samtale?",["Almindelig afslappet stilling","Hænder samlet foran","Hænder bag ryggen","Aftalt position","Ingen fast regel"]],
      ["physical_eye_contact","Øjenkontakt","Hvilken regel gælder for øjenkontakt?",["Fri øjenkontakt","Øjenkontakt under samtale","Afventer invitation","Ingen fast regel"]],
      ["physical_positions","Positioner","Skal bestemte positioner kunne aftales?",["Ja, navngivne positioner","Kun enkelte positioner","Kun efter konkret anmodning","Nej"]],
      ["physical_clothing_authority","Påklædning","Hvordan træffes beslutning om påklædning?",["Sub/Slave vælger selv","Fælles beslutning","Den styrende part foreslår inden for aftalte rammer","Ingen fast regel"]],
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
      ["remote_first_message","Første hilsen","Hvordan indleder Sub/Slave dagens første besked?",["Aftalt titel og hilsen","Fast morgenhilsen","Kort status på dagen","Afventer besked fra den styrende part","Ingen fast hilsen"]],
      ["remote_title","Tiltale","Hvordan tiltaler Sub/Slave den styrende part digitalt?",["Herre","Hersker","Herskerinde","Master","Mistress","Sir","Ma'am","Fornavn","Anden aftalt titel"]],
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
    form_of_address:["Hersker/Herskerinde","Fornavn","Aftalt titel"],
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
  function buildRulesetDocument(answers = {}, rules = {}, mode, hideAfterAcceptance, structuredRules = [], controlSettings = null) {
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
      (mode==="in_person" && hideAfterAcceptance ? "VISNING: Efter accept vises regelsættet kun på opretterens enhed.\\n\\n" : "")+
      "KONKRETE REGLER\\n"+(concrete.length ? concrete.join("\\n\\n") : "Ingen grundlæggende regelvalg")+
      "\\n\\nREGLER FRA SPØRGESKEMA\\n"+(selected.length ? selected.map(rule=>rule.label+"\\n"+rule.value.trim()).join("\\n\\n") : "Ingen yderligere valg")+
      "\\n\\nAFTALEGRUNDLAG\\n"+notes.join("\\n\\n")+
      (mode==="remote"&&controlSettings ? "\\n\\nKONTROLINDSTILLINGER (AKTIVERES FØRST EFTER ACCEPT)\\n"+
        "Pointssystem: "+(controlSettings.points?.enabled?"Aktiveret":"Deaktiveret")+
        " · Nulstilling: "+(controlSettings.points?.reset_period||"never")+
        " · Straffetærskel: "+controlSettings.points?.punishment_threshold+
        " · Belønningstærskel: "+controlSettings.points?.reward_threshold+
        " · Tidszone: "+(controlSettings.points?.timezone||"Europe/Copenhagen")+
        "\\nStraffekatalog: "+(controlSettings.points?.punishments||[]).join(", ")+
        "\\nBelønningskatalog: "+(controlSettings.points?.rewards||[]).join(", ")+
        "\\nAnmod om lov til at spørge: "+(controlSettings.ask_permission?.enabled?"Aktiveret":"Deaktiveret")+
        " · Udløb: "+(controlSettings.ask_permission?.request_expiry_hours||24)+" timer"+
        " · Ventetid: "+(controlSettings.ask_permission?.cooldown_minutes||60)+" minutter\\n\\n" : "")+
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
    const bothUndecided=relationRoles.mine==="undefined" && relationRoles.other==="undefined";
    const isDominant=relationRoles.mine==="dominant" || bothUndecided;
    const isSubmissive=["sub","slave"].includes(relationRoles.mine);
    const partnerIsDominant=relationRoles.other==="dominant";
    const partnerIsSubmissive=["sub","slave"].includes(relationRoles.other);
    const panel=el("details","ruleset-mode");
    panel.open=mode==="remote";
    panel.append(el("summary","",mode==="remote"?"Remote · På afstand":"Fysisk · Samme sted"));
    const host=el("div","ruleset-mode-content");
    panel.append(host);
    root.append(panel);
    const rulesetFields="id,version,created_by,assigned_to,title,answers,questionnaire_answers,structured_rules,concrete_rules,document,status,mode,hide_after_acceptance,control_settings,created_at";
    const [latestResult,acceptedResult]=await Promise.all([
      client.from("relationship_rulesets").select(rulesetFields)
        .eq("relationship_id",relationship.id).eq("mode",mode)
        .order("version",{ascending:false}).order("created_at",{ascending:false}).limit(1),
      client.from("relationship_rulesets").select(rulesetFields)
        .eq("relationship_id",relationship.id).eq("mode",mode).eq("status","accepted")
        .order("version",{ascending:false}).order("created_at",{ascending:false}).limit(1)
    ]);
    if(latestResult.error||acceptedResult.error){host.append(el("p","small muted","Regelsættet kunne ikke hentes lige nu. Prøv igen senere."));return;}
    const latest=latestResult.data?.[0]||null;
    const latestAuthorRole=latest
      ? (latest.created_by===relationship.initiator_id
        ? (relationship.initiator_relation_role||"undefined")
        : (relationship.invitee_relation_role||"undefined"))
      : null;
    const latestRecipientRole=latest
      ? (latest.assigned_to===relationship.initiator_id
        ? (relationship.initiator_relation_role||"undefined")
        : (relationship.invitee_relation_role||"undefined"))
      : null;
    const latestHasCurrentAuthority=!!latest && (
      bothUndecided || (latestAuthorRole==="dominant" && ["sub","slave"].includes(latestRecipientRole))
    );
    if(!latest){
      if(readOnly){host.append(el("p","small muted","Der findes endnu ikke et regelsæt i denne kategori."));return;}
      if(isDominant && (partnerIsSubmissive || bothUndecided)){
        host.append(el("p","small muted","Udarbejd et konkret forslag. Det bliver først gældende, når din relation har accepteret det."));
        host.append(createRulesetForm(relationship,otherId,null,mode));
      } else if (isSubmissive && partnerIsDominant) {
        host.append(el("p","small muted","Den styrende part kan oprette og foreslå et regelsæt. Skriv i chatten, hvis du ønsker at drøfte rammer eller ændringer."));
      } else {
        host.append(el("p","small muted","Der er endnu ikke oprettet et "+(mode==="remote"?"Remote":"fysisk")+" regelsæt."));
      }
      return;
    }
    const label={draft:"Kladde",proposed:"Afventer accept",changes_requested:"Ændringer ønskes",accepted:"Accepteret",declined:"Afslået",withdrawn:"Trukket tilbage"}[latest.status]||latest.status;
    host.append(el("div","pill","Version "+latest.version+" · "+label));
    const acceptedVersion=acceptedResult.data?.[0]||null;
    if(!readOnly && latest.status!=="accepted" && acceptedVersion) {
      host.append(el("div","notice success","Gældende regelsæt · version "+acceptedVersion.version));
      const acceptedHidden=acceptedVersion.hide_after_acceptance&&acceptedVersion.created_by!==user.id;
      host.append(acceptedHidden
        ? el("p","small muted","Det gældende fysiske regelsæt er skjult på din enhed efter aftale.")
        : el("pre","ruleset-document",acceptedVersion.document||"Ingen dokumenttekst gemt."));
    }
    if(readOnly){
      const currentVersion=latest.status==="accepted"?latest:acceptedVersion;
      if(!currentVersion){
        host.append(el("p","small muted","Der findes endnu ikke et accepteret regelsæt i denne kategori."));
        return;
      }
      const hiddenFromRecipient=currentVersion.hide_after_acceptance&&currentVersion.created_by!==user.id;
      host.append(hiddenFromRecipient
        ? el("p","small muted","Det gældende regelsæt er skjult på din enhed efter aftale.")
        : el("pre","ruleset-document",currentVersion.document||"Ingen dokumenttekst gemt."));
      return;
    }
    if(["declined","withdrawn"].includes(latest.status)){
      if(!acceptedVersion) host.append(el("p","small muted",latest.status==="declined"
        ? "Det seneste forslag blev afslået. Der er ikke et accepteret regelsæt i denne kategori."
        : "Det seneste forslag blev trukket tilbage. Der er ikke et nyt forslag til gennemgang."));
      else host.append(el("p","small muted","Det seneste forslag blev "+(latest.status==="declined"?"afslået":"trukket tilbage")+". Det senest accepterede regelsæt er fortsat gældende."));
      if(isDominant && (partnerIsSubmissive || bothUndecided)){
        host.append(btn("Opret nyt forslag","secondary",()=>host.append(createRulesetForm(relationship,otherId,null,mode,acceptedVersion||latest))));
      } else if(latest.created_by===user.id) {
        host.append(el("p","small muted","Rollefordelingen er ændret. Kun den nuværende styrende part kan oprette eller indsende et nyt regelsæt."));
      }
      return;
    }
    if(latest.created_by===user.id && ["draft","changes_requested"].includes(latest.status)){
      if(isDominant && (partnerIsSubmissive || bothUndecided)) {
        host.append(createRulesetForm(relationship,otherId,latest,mode));
      } else {
        host.append(el("p","small muted","Rollefordelingen er ændret. Denne kladde kan ikke længere redigeres eller indsendes af dig."));
        host.append(btn("Træk kladden tilbage","secondary",()=>respondRuleset(latest.id,"withdrawn")));
      }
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
      if(latestHasCurrentAuthority) {
        actions.append(btn("Acceptér","",()=>respondRuleset(latest.id,"accepted")));
      } else {
        host.append(el("p","small muted","Forslaget blev oprettet under en anden rollefordeling og kan ikke accepteres efter de nuværende rettigheder."));
      }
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
      if(isDominant && (partnerIsSubmissive || bothUndecided))host.append(btn("Foreslå ny version","secondary",()=>host.append(createRulesetForm(relationship,otherId,null,mode,latest))));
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
    const wizardProgress=el("div","small muted ruleset-wizard-progress-label");
    wizardProgress.setAttribute("role","status");
    wizardProgress.setAttribute("aria-live","polite");
    wizardProgress.setAttribute("aria-atomic","true");
    const wizardTrack=el("div","ruleset-wizard-track");
    wizardTrack.setAttribute("role","progressbar");
    wizardTrack.setAttribute("aria-label","Fremskridt i regelsæt");
    wizardTrack.setAttribute("aria-valuemin","0");
    wizardTrack.setAttribute("aria-valuemax",String(wizardSteps.length));
    const wizardFill=el("span","");
    wizardTrack.append(wizardFill);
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
      wizardTrack.setAttribute("aria-valuenow",String(wizardIndex+1));
      wizardFill.style.width=((wizardIndex+1)/wizardSteps.length*100)+"%";
      previousQuestion.disabled=wizardIndex===0;
      nextQuestion.textContent=wizardIndex===wizardSteps.length-1?"Gennemgå regelsættet":"Næste";
    }
    wizardNav.append(previousQuestion,el("div","ruleset-wizard-progress",wizardTrack),wizardProgress,nextQuestion);
    if(wizardSteps.length){form.append(wizardNav);showWizardStep();}

    const hideWrap=el("label","auth-age","Efter accept: vis kun dette fysiske regelsæt på din enhed");
    const hide=document.createElement("input");hide.type="checkbox";hide.checked=source?.hide_after_acceptance===true;hide.disabled=mode!=="in_person";
    hideWrap.prepend(hide);if(mode==="in_person")form.append(hideWrap);

    const defaultControlSettings={
      points:{enabled:false,reset_period:"never",timezone:"Europe/Copenhagen",punishment_threshold:-10,reward_threshold:100,
        punishments:["skammekrog","lower_message_limit","hide_online","lock_gallery"],
        rewards:["extra_messages"]},
      ask_permission:{enabled:false,request_expiry_hours:24,cooldown_minutes:60}
    };
    const sourceControlSettings=source?.control_settings||defaultControlSettings;
    const canEditControlSettings=mode==="remote"&&(relationRoles(relationship).mine==="dominant"||bothUndecided);
    const controlInputs={};
    if(canEditControlSettings){
      const settingsPanel=el("details","ruleset-question-group");
      const settingsSummary=el("summary","","Kontrolindstillinger · gælder efter accept");
      const settingsBody=el("div","ruleset-question-list");
      settingsPanel.append(settingsSummary,settingsBody);
      const points=sourceControlSettings.points||defaultControlSettings.points;
      const ask=sourceControlSettings.ask_permission||defaultControlSettings.ask_permission;
      const addCheckbox=(key,label,checked,parent=settingsBody)=>{
        const wrap=el("label","auth-age",label);
        const input=document.createElement("input");input.type="checkbox";input.checked=checked===true;
        wrap.prepend(input);parent.append(wrap);controlInputs[key]=input;
      };
      const addNumber=(key,label,value,min,max,parent=settingsBody)=>{
        const wrap=el("label","ruleset-question",label);
        const input=el("input");input.type="number";input.min=String(min);input.max=String(max);input.step="1";input.required=true;input.value=String(value);
        wrap.append(input);parent.append(wrap);controlInputs[key]=input;
      };
      const addSelect=(key,label,value,options,parent=settingsBody)=>{
        const wrap=el("label","ruleset-question",label);
        const select=el("select","ruleset-answer");
        options.forEach(([v,t])=>{const option=el("option","",t);option.value=v;select.append(option);});
        select.value=value;wrap.append(select);parent.append(wrap);controlInputs[key]=select;
      };
      const addText=(key,label,value,parent=settingsBody)=>{
        const wrap=el("label","ruleset-question",label);
        const input=el("input");input.type="text";input.maxLength=80;input.required=true;input.value=value;
        wrap.append(input);parent.append(wrap);controlInputs[key]=input;
      };
      settingsBody.append(el("p","small muted","Disse indstillinger er forslag. De aktiveres først, når modtageren accepterer denne Remote-version."));
      settingsBody.append(el("strong","","Pointssystem"));
      addCheckbox("points_enabled","Aktivér pointssystem",points.enabled);
      addSelect("points_reset","Nulstilling",points.reset_period,[["never","Aldrig"],["day","Dagligt"],["week","Ugentligt"],["month","Månedligt"],["year","Årligt"]]);
      addText("points_timezone","Relationens tidszone",points.timezone||"Europe/Copenhagen");
      addNumber("points_punishment_threshold","Straffetærskel (minuspoint)",points.punishment_threshold??-10,-10000,-1);
      addNumber("points_reward_threshold","Belønningstærskel (pluspoint)",points.reward_threshold??100,1,10000);
      const punishmentOptions=[["skammekrog","Skammekrog (maks. 24 timer)"],["lower_message_limit","Sænket beskedgrænse"],["hide_online","Midlertidigt skjult online-status"],["lock_gallery","Midlertidigt låst galleri"]];
      const rewardOptions=[["extra_messages","Ekstra beskeder"]];
      settingsBody.append(el("p","small muted","Katalogerne er uafhængige. Du kan vælge flere eller færre straffe end belønninger."));
      punishmentOptions.forEach(([key,label])=>addCheckbox("punishment_"+key,label,(points.punishments||[]).includes(key)));
      settingsBody.append(el("strong","","Belønninger"));
      rewardOptions.forEach(([key,label])=>addCheckbox("reward_"+key,label,(points.rewards||[]).includes(key)));
      settingsBody.append(el("strong","","Anmod om lov til at spørge"));
      addCheckbox("ask_enabled","Aktivér anmodning om at spørge",ask.enabled);
      addNumber("ask_expiry","Anmodningen udløber efter timer",ask.request_expiry_hours??24,1,72);
      addNumber("ask_cooldown","Ventetid mellem anmodninger (minutter)",ask.cooldown_minutes??60,15,1440);
      form.append(settingsPanel);
    }
    const getControlSettings=()=>{
      if(!canEditControlSettings)return defaultControlSettings;
      const value=key=>controlInputs[key]?.value;
      const checked=key=>controlInputs[key]?.checked===true;
      return {
        points:{
          enabled:checked("points_enabled"),reset_period:value("points_reset"),timezone:value("points_timezone").trim(),
          punishment_threshold:Number(value("points_punishment_threshold")),reward_threshold:Number(value("points_reward_threshold")),
          punishments:["skammekrog","lower_message_limit","hide_online","lock_gallery"].filter(key=>checked("punishment_"+key)),
          rewards:["extra_messages"].filter(key=>checked("reward_"+key))
        },
        ask_permission:{
          enabled:checked("ask_enabled"),request_expiry_hours:Number(value("ask_expiry")),cooldown_minutes:Number(value("ask_cooldown"))
        }
      };
    };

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
        hide:mode==="in_person"&&hide.checked,
        controlSettings:getControlSettings()
      };
    };
    const preview=btn("Vis regelsættet","secondary",()=>{
      if(!form.reportValidity())return;
      const v=getValues();
      const pre=el("pre","ruleset-document ruleset-preview",buildRulesetDocument(v.answers,v.concrete,mode,v.hide,v.structured,v.controlSettings));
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
        control_settings:getControlSettings(),
        document:buildRulesetDocument(v.answers,v.concrete,mode,v.hide,v.structured,v.controlSettings)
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



  async function respondScheduleItem(itemId,decision) {
    if(!user || busy)return;
    if(!window.confirm(decision==="accept"?"Godkend aftalen?":"Afslå aftalen?"))return;
    busy=true;const requestedUserId=user.id;
    try {
      const {data,error}=await client.rpc("respond_relationship_schedule_item",{
        target_item_id:itemId,decision,response_note:null
      });
      if(user?.id!==requestedUserId)return;
      if(error || data!==(decision==="accept"?"accepted":"declined")){say("Aftalens status kunne ikke ændres.","error");return;}
      say(decision==="accept"?"Aftalen er nu godkendt.":"Aftalen er afslået.","success");await load();
    } catch {if(user?.id===requestedUserId)say("Aftalen kunne ikke behandles på grund af en forbindelsesfejl.","error");}
    finally {busy=false;}
  }

  async function cancelScheduleItem(itemId) {
    if(!user || busy || !window.confirm("Annullér aftalen eller rutinen?"))return;
    busy=true;const requestedUserId=user.id;
    try {
      const {data,error}=await client.rpc("cancel_relationship_schedule_item",{target_item_id:itemId});
      if(user?.id!==requestedUserId)return;
      if(error || data!=="cancelled"){say("Aftalen kunne ikke annulleres.","error");return;}
      say("Aftalen er annulleret.","success");await load();
    } catch {if(user?.id===requestedUserId)say("Aftalen kunne ikke annulleres på grund af en forbindelsesfejl.","error");}
    finally {busy=false;}
  }

  async function completeScheduleItem(itemId) {
    if(!user || busy || !window.confirm("Markér aftalen som gennemført?"))return;
    busy=true;const requestedUserId=user.id;
    try {
      const {data,error}=await client.rpc("complete_relationship_schedule_item",{target_item_id:itemId});
      if(user?.id!==requestedUserId)return;
      if(error || data!=="completed"){say("Aftalen kunne ikke markeres som gennemført.","error");return;}
      say("Aftalen er markeret som gennemført.","success");await load();
    } catch {if(user?.id===requestedUserId)say("Aftalen kunne ikke opdateres på grund af en forbindelsesfejl.","error");}
    finally {busy=false;}
  }

  async function respondPermissionRequest(requestId,decision) {
    if(!user || busy)return;
    const labels={approve:"Godkend forespørgslen?",decline:"Afslå forespørgslen?",clarification:"Bed om uddybning?"};
    if(!window.confirm(labels[decision]||"Behandl forespørgslen?"))return;
    let note=null;
    if(decision==="clarification") {
      note=window.prompt("Hvilken konkret uddybning har du brug for?");
      if(note===null)return;
      if(note.trim().length<3){say("Skriv en kort og konkret anmodning om uddybning.","error");return;}
    }
    busy=true;
    const requestedUserId=user.id;
    try {
      const {data,error}=await client.rpc("respond_relationship_permission",{
        target_request_id:requestId,decision,response_note:note
      });
      if(user?.id!==requestedUserId)return;
      const expected={approve:"approved",decline:"declined",clarification:"clarification_requested"}[decision];
      if(error || data!==expected){say("Forespørgslen kunne ikke behandles. Status er ikke ændret.","error");return;}
      say(decision==="approve"?"Forespørgslen er godkendt.":decision==="decline"?"Forespørgslen er afslået.":"Der er bedt om uddybning.","success");
      await load();
    } catch {
      if(user?.id===requestedUserId)say("Forespørgslen kunne ikke behandles på grund af en forbindelsesfejl.","error");
    } finally {busy=false;}
  }

  async function revisePermissionRequest(requestId,followUp) {
    if(!user || busy)return;
    if(followUp.trim().length<3){say("Skriv en uddybning på mindst tre tegn.","error");return;}
    busy=true;
    const requestedUserId=user.id;
    try {
      const {data,error}=await client.rpc("revise_relationship_permission_request",{
        target_request_id:requestId,follow_up:followUp.trim()
      });
      if(user?.id!==requestedUserId)return;
      if(error || data!=="pending"){say("Uddybningen kunne ikke sendes. Prøv igen.","error");return;}
      say("Din uddybning er sendt. Forespørgslen afventer nu svar igen.","success");
      await load();
    } catch {
      if(user?.id===requestedUserId)say("Uddybningen kunne ikke sendes på grund af en forbindelsesfejl.","error");
    } finally {busy=false;}
  }

  async function withdrawPermissionRequest(requestId) {
    if(!user || busy || !window.confirm("Træk forespørgslen tilbage?"))return;
    busy=true;
    const requestedUserId=user.id;
    try {
      const {data,error}=await client.rpc("withdraw_relationship_permission_request",{
        target_request_id:requestId
      });
      if(user?.id!==requestedUserId)return;
      if(error || data!=="withdrawn"){say("Forespørgslen kunne ikke trækkes tilbage.","error");return;}
      say("Forespørgslen er trukket tilbage.","success");
      await load();
    } catch {
      if(user?.id===requestedUserId)say("Forespørgslen kunne ikke trækkes tilbage på grund af en forbindelsesfejl.","error");
    } finally {busy=false;}
  }

  async function requestRoleChange(relationshipId,myRole) {
    if (!user || busy || roleChangeLoadError) return;
    busy=true;
    const requestedUserId=user.id;
    try {
      const {data,error}=await client.rpc("request_relationship_role_change",{
        target_relationship_id:relationshipId,chosen_my_role:myRole
      });
      if(user?.id!==requestedUserId)return;
      if(error || !data) {
        say("Rolleforslaget kunne ikke sendes. Kontrollér relationen, og prøv igen.","error");
        return;
      }
      say("Dit rolleforslag er sendt og afventer den anden parts godkendelse.","success");
      await load();
    } catch {
      if(user?.id===requestedUserId)say("Rolleforslaget kunne ikke sendes på grund af en forbindelsesfejl.","error");
    } finally { busy=false; }
  }

  async function respondRoleChange(requestId,response) {
    if (!user || busy) return;
    const prompts={approve:"Godkend den nye rollefordeling? Adgangen til funktioner ændres først, når godkendelsen er gennemført.",decline:"Afslå rolleforslaget?",cancel:"Træk dit rolleforslag tilbage?"};
    if(!window.confirm(prompts[response]))return;
    busy=true;
    const requestedUserId=user.id;
    try {
      const {data,error}=await client.rpc("respond_relationship_role_change",{
        target_request_id:requestId,response
      });
      if(user?.id!==requestedUserId)return;
      if(error || data!==({approve:"approved",decline:"declined",cancel:"cancelled"}[response])) {
        say("Rolleforslaget kunne ikke behandles. Det er ikke ændret.","error");
        return;
      }
      say(response==="approve"?"Den nye rollefordeling er nu godkendt.":response==="decline"?"Rolleforslaget er afslået.":"Rolleforslaget er trukket tilbage.","success");
      await load();
      window.dispatchEvent(new CustomEvent("dominus:relationship-state-change"));
    } catch {
      if(user?.id===requestedUserId)say("Rolleforslaget kunne ikke behandles på grund af en forbindelsesfejl.","error");
    } finally { busy=false; }
  }

  async function updateRelationship(id,state,rolePair=null) {
    if (!user || busy) return;
    if (state === "ended" && !window.confirm("Afslut relationen? Det kan ikke fortrydes.")) return;
    const requestedUserId=user.id;
    const current = relationships.find(r=>r.id===id);
    if (!current) return;
    if (state==="active" && current.status==="paused") {
      const roles=relationshipRoles(current);
      const bothUndecided=roles.mine==="undefined"&&roles.other==="undefined";
      if (roles.mine!=="dominant"&&!bothUndecided) {
        say("Genoptagelse styres af den tildelte styrende part.","error");
        return;
      }
    }
    busy = true;
    try {
      let error = null;
      if (["active","counter_proposed","accept_counter","declined"].includes(state)) {
        const args={target_relationship_id:id,response:null,chosen_initiator_role:null,chosen_invitee_role:null};
        if(state==="counter_proposed") {
          if(current.status!=="pending" || current.invitee_id!==requestedUserId || !rolePair) {
            say("Kun modtageren kan sende et modforslag.","error"); return;
          }
          args.response="counter";
          args.chosen_initiator_role=rolePair.initiator_relation_role;
          args.chosen_invitee_role=rolePair.invitee_relation_role;
        } else if(state==="active") {
          if(current.status!=="pending" || current.invitee_id!==requestedUserId) {
            say("Kun modtageren kan acceptere den oprindelige invitation.","error"); return;
          }
          args.response="accept";
        } else if(state==="accept_counter") {
          if(current.status!=="counter_proposed" || current.initiator_id!==requestedUserId) {
            say("Kun den oprindelige afsender kan godkende modforslaget.","error"); return;
          }
          args.response="accept_counter";
        } else {
          if(!["pending","counter_proposed"].includes(current.status) || ![current.initiator_id,current.invitee_id].includes(requestedUserId)) {
            say("Invitationen kan ikke afslås af denne bruger.","error"); return;
          }
          args.response="decline";
        }
        const result=await client.rpc("respond_to_relationship_invitation",args);
        error=result.error;
      } else {
        const result=await client.from("relationships").update({status:state}).eq("id",id);
        error=result.error;
      }
      if(user?.id!==requestedUserId) return;
      if (error) {
        say("Relationens status kunne ikke ændres. Kontrollér forbindelsen, og prøv igen.","error");
        return;
      }
      const message = state==="active" || state==="accept_counter" ? "Rollefordelingen er godkendt. Relationen er nu aktiv."
        : state==="counter_proposed" ? "Dit modforslag er sendt og afventer den oprindelige afsenders accept."
        : state==="paused" ? "Relationen er sat på pause."
        : state==="declined" ? "Invitationen er afslået."
        : "Relationen er afsluttet.";
      say(message,"success");
      await load();
    } catch {
      if(user?.id===requestedUserId) say("Handlingen kunne ikke gennemføres på grund af en forbindelsesfejl. Dine valg er ikke bekræftet – prøv igen.","error");
    } finally {
      busy=false;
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
  let openRelationshipSequence = 0;
  window.addEventListener("dominus:open-relationship",event=>{
    const id=event.detail?.relationshipId;
    if(!id)return;
    const requestId=++openRelationshipSequence;
    const requestedUserId=user?.id||null;
    const selectRequestedRelationship=()=>{
      if(requestId!==openRelationshipSequence || (requestedUserId && user?.id!==requestedUserId))return;
      if(!relationships.some(r=>r.id===id))return;
      selectedRelationshipId=id;
      render();
    };
    if(relationships.some(r=>r.id===id)){
      selectRequestedRelationship();
    }else{
      load().then(selectRequestedRelationship);
    }
  });
  // auth-ui emits this after it has reflected the current session in the app.
  // Refresh DYNAMIC when the app-level session identity changes as well as on
  // Supabase auth events, avoiding a stale age-gate result after signup/login.
  window.addEventListener("dominus:auth-state-changed",event=>{
    const nextUserId=event.detail?.userId||null;
    if(nextUserId!==(user?.id||null)){
      loadSequence++;
      window.setTimeout(load,0);
    }
  });
  window.addEventListener("dominus:age-declaration-updated",()=>{
    loadSequence++;
    window.setTimeout(load,0);
  });
  client?.auth.onAuthStateChange(() => { loadSequence++; window.setTimeout(load,0); });
  load();
})();
