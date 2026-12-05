(() => {
  const client = window.dominusSupabase;
  const host = document.getElementById("dynamicContent");
  const status = document.getElementById("dynamicStatus");
  if (!host || !status) return;
  let user = null, ownRole = null, relationships = [], matches = [], visibleProfiles = [], selectedRelationship = null, busy = false;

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
  const roleName = role => ({dominant:"Dominant",sub:"Sub",slave:"Slave",switch:"Switch",other:"Andet"}[role] || "Medlem");
  const card = (message) => host.append(el("div","card muted",message));

  async function load() {
    host.replaceChildren();
    if (!client) return say("DYNAMIC er ikke forbundet til databasen.","error");
    const {data: sessionData,error: sessionError} = await client.auth.getSession();
    if (sessionError) return say("Loginstatus kunne ikke kontrolleres.","error");
    user = sessionData.session?.user || null;
    if (!user) {
      say("Log ind for at bruge DYNAMIC.");
      card("Relationer og opgaver vises, når du er logget ind.");
      return;
    }
    const {data: verified,error: verifyError} = await client.rpc("can_submit_profile_consent");
    if (verifyError || verified !== true) {
      say("DYNAMIC kræver uafhængig aldersverifikation. En 18+-erklæring er ikke nok.");
      card("Relationer og opgaver er låst, indtil aldersverifikation er gennemført.");
      return;
    }

    const [relResult,matchResult,ownProfileResult] = await Promise.all([
      client.from("relationships").select("id,initiator_id,invitee_id,status,created_at,accepted_at,ended_at").order("created_at",{ascending:false}).limit(100),
      client.from("matches").select("match_user_id,handle,display_name,role,city").limit(100),
      client.from("profiles").select("role").eq("id",user.id).maybeSingle()
    ]);
    if (relResult.error) {
      say("Relationer kunne ikke hentes. Kontrollér, at DYNAMIC-databasemigrationen er installeret.","error");
      card("DYNAMIC-databasen er endnu ikke klar.");
      return;
    }
    relationships = relResult.data || [];
    matches = matchResult.error ? [] : (matchResult.data || []);
    ownRole = ownProfileResult.data?.role || null;
    const otherIds = [...new Set(relationships.map(r => r.initiator_id === user.id ? r.invitee_id : r.initiator_id))];
    if (otherIds.length) {
      const peopleResult = await client.from("profiles").select("id,handle,display_name,role,city").in("id",otherIds);
      visibleProfiles = peopleResult.error ? [] : (peopleResult.data || []);
    } else {
      visibleProfiles = [];
    }
    render();
  }

  function render() {
    host.replaceChildren();
    const invitations = relationships.filter(r => r.status === "pending" && r.invitee_id === user.id);
    const sent = relationships.filter(r => r.status === "pending" && r.initiator_id === user.id);
    const active = relationships.filter(r => ["active","paused"].includes(r.status));

    host.append(el("h3","section","Invitationer til dig"));
    if (!invitations.length) card("Du har ingen afventende invitationer.");
    invitations.forEach(r => {
      const sender = matches.find(m => m.match_user_id === r.initiator_id) || visibleProfiles.find(p => p.id === r.initiator_id);
      const c = el("div","card");
      c.append(el("strong","",sender?.display_name || sender?.handle || "DOMINUS-medlem"));
      c.append(el("p","muted","En relation kræver et aktivt ja fra begge. Du kan acceptere eller afslå uden forklaring."));
      const actions = el("div","row");
      actions.append(btn("Acceptér", "", () => updateRelationship(r.id,"active")));
      actions.append(btn("Afslå","secondary",() => updateRelationship(r.id,"declined")));
      c.append(actions); host.append(c);
    });

    host.append(el("h3","section","Dine invitationer"));
    if (!sent.length) card("Du har ingen afventende invitationer sendt.");
    sent.forEach(r => {
      const target = matches.find(m => m.match_user_id === r.invitee_id) || visibleProfiles.find(p => p.id === r.invitee_id);
      const c = el("div","card");
      c.append(el("strong","",target?.display_name || target?.handle || "DOMINUS-medlem"));
      c.append(el("p","muted","Afventer den anden parts frivillige svar."));
      c.append(btn("Annullér invitation","secondary",() => updateRelationship(r.id,"cancelled")));
      host.append(c);
    });

    host.append(el("h3","section","Aktive relationer"));
    if (!active.length) card("Ingen aktive relationer endnu. Du kan invitere en person, du har et gensidigt match med.");
    active.forEach(r => renderRelationship(r));

    host.append(el("h3","section","Invitér fra dine matches"));
    const eligibleMatches = matches.filter(m => !relationships.some(r =>
      [r.initiator_id,r.invitee_id].includes(user.id) &&
      [r.initiator_id,r.invitee_id].includes(m.match_user_id) &&
      ["pending","active","paused"].includes(r.status)
    ));
    if (!eligibleMatches.length) card("Der er ingen nye matches at invitere lige nu.");
    eligibleMatches.forEach(m => {
      const c = el("div","card");
      c.append(el("strong","",m.display_name || m.handle));
      c.append(el("div","small muted",roleName(m.role) + (m.city ? " · " + m.city : "")));
      c.append(el("p","muted","En invitation er kun en forespørgsel. Den anden person skal selv acceptere."));
      c.append(btn("Send relationsinvitation","",() => invite(m.match_user_id)));
      host.append(c);
    });
    say("DYNAMIC er klar. Alle relationer og opgaver er frivillige og kan afslås eller stoppes.");
  }

  function renderRelationship(r) {
    const otherId = r.initiator_id === user.id ? r.invitee_id : r.initiator_id;
    const person = matches.find(m => m.match_user_id === otherId) || visibleProfiles.find(p => p.id === otherId);
    const c = el("div","card");
    c.append(el("strong","",person?.display_name || person?.handle || "Din relation"));
    c.append(el("div","pill",r.status === "active" ? "AKTIV" : "SAT PÅ PAUSE"));
    const actions = el("div","row");
    if (r.status === "active") actions.append(btn("Sæt på pause","secondary",() => updateRelationship(r.id,"paused")));
    if (r.status === "paused") actions.append(btn("Genoptag","",() => updateRelationship(r.id,"active")));
    actions.append(btn("Afslut relation","secondary",() => updateRelationship(r.id,"ended")));
    c.append(actions);
    const taskHost = el("div","dynamic-tasks");
    c.append(taskHost);
    host.append(c);
    loadTasks(r.id,taskHost,r.status === 'active');
    if (r.status === "active") renderRuleset(r,person,otherId,c);
    if (r.status === "active") {
      const form = document.createElement("form");
      form.className = "dynamic-task-form";
      const titleLabel = el("label","","Opgave");
      const title = el("input");
      title.required = true; title.maxLength = 120; title.placeholder = "Kort og konkret opgave";
      titleLabel.append(title);
      const descLabel = el("label","","Beskrivelse (valgfri)");
      const desc = el("textarea");
      desc.maxLength = 3000; desc.rows = 3; descLabel.append(desc);
      const modeLabel = el("label","","Format");
      const mode = el("select");
      [["remote","På afstand"],["in_person","Fysisk møde"],["hybrid","Begge dele"]].forEach(([v,t]) => { const o=el("option","",t);o.value=v;mode.append(o); });
      modeLabel.append(mode);
      const intensityLabel = el("label","","Intensitet");
      const intensity = el("select");
      [["low","Lav"],["moderate","Moderat"],["high","Høj"]].forEach(([v,t]) => { const o=el("option","",t);o.value=v;intensity.append(o); });
      intensityLabel.append(intensity);
      const dueLabel = el("label","","Frist (valgfri)");
      const due = el("input"); due.type="datetime-local"; dueLabel.append(due);
      const assigneeLabel = el("label","","Tildel til");
      const assignee = el("select");
      const option = el("option","", "Den anden part"); option.value=otherId; assignee.append(option);
      assigneeLabel.append(assignee);
      const submit = el("button","","Foreslå opgave"); submit.type="submit";
      form.append(titleLabel,descLabel,modeLabel,intensityLabel,dueLabel,assigneeLabel,submit);
      form.addEventListener("submit", async event => {
        event.preventDefault();
        if (!form.reportValidity() || busy) return;
        busy = true; submit.disabled = true;
        const {error} = await client.from("relationship_tasks").insert({
          relationship_id:r.id, created_by:user.id, assigned_to:otherId,
          title:title.value.trim(), description:desc.value.trim() || null,
          mode:mode.value, intensity:intensity.value,
          due_at:due.value ? new Date(due.value).toISOString() : null
        });
        busy = false; submit.disabled = false;
        if (error) say("Opgaven kunne ikke oprettes. Kontrollér, at relationen stadig er aktiv.","error");
        else { say("Opgaven er sendt. Den anden part skal acceptere den, før den kan gennemføres.","success"); loadTasks(r.id,taskHost); }
      });
      c.append(form);
    }
  }


  const RULESET_QUESTIONS = [
    ["purpose","Formål og retning","Hvad ønsker I, at jeres dynamik skal give jer? Hvilke fælles værdier skal være styrende?"],
    ["communication","Kommunikation","Hvordan ønsker I at tale sammen, give beskeder og håndtere uenighed?"],
    ["expectations","Forventninger","Hvilke forventninger har I til hinanden – og hvad er udtrykkeligt ikke en forventning?"],
    ["boundaries","Grænser og ønsker","Hvilke grænser, forbehold og ønsker skal respekteres? Hvad kræver en særskilt aftale?"],
    ["routines","Rutiner og struktur","Er der frivillige rutiner eller aftaler i hverdagen, som I ønsker at afprøve?"],
    ["responsibilities","Ansvar og opgaver","Hvilke ansvarsområder eller opgaver ønsker I at aftale? Beskriv dem konkret og realistisk."],
    ["privacy","Privatliv og diskretion","Hvad må deles, gemmes eller omtales – og hvad skal forblive privat?"],
    ["checkins","Trivsel og kontakt","Hvordan og hvor ofte vil I følge op på trivsel, behov og om aftalerne stadig fungerer?"],
    ["review","Evaluering og ændringer","Hvornår og hvordan vil I gennemgå eller ændre regelsættet?"],
    ["stop_signal","Pause og stop","Hvordan siger en af jer pause eller stop? Et stop skal altid respekteres straks og aldrig udløse straf."]
  ];

  function buildRulesetDocument(answers) {
    const sections = RULESET_QUESTIONS.map(([key,label]) => label.toUpperCase()+"\n"+answers[key].trim());
    return "DOMINUS · FORSLAG TIL FÆLLES REGELSÆT\n\nDette dokument er et forslag, udarbejdet på baggrund af svarene i spørgeskemaet. Det er frivilligt og får først status som fælles aftale, når modtageren har læst og accepteret det.\n\n"+sections.join("\n\n")+"\n\nVIGTIGT OM SAMTYKKE\nDette regelsæt erstatter aldrig løbende samtykke. Begge kan sige nej, ændre mening, bede om pause eller afslutte en aktivitet. Et stop skal respekteres straks og må aldrig udløse straf. Ingen formulering her giver automatisk samtykke til nye aktiviteter.";
  }

  async function renderRuleset(relationship, person, otherId, relationshipCard) {
    const rulesHost = el("div","ruleset-panel");
    relationshipCard.append(rulesHost);
    rulesHost.append(el("h4","section","Regelsæt (valgfrit)"));
    rulesHost.append(el("p","small muted","Et regelsæt er et frivilligt forslag. Det bliver først en fælles aftale, når modtageren har læst og accepteret det."));
    const {data,error} = await client.from("relationship_rulesets")
      .select("id,version,created_by,assigned_to,title,answers,document,status,created_at,proposed_at,accepted_at,responded_at")
      .eq("relationship_id",relationship.id).order("version",{ascending:false}).limit(10);
    if(error){rulesHost.append(el("p","small muted","Regelsæt er ikke tilgængelige endnu. Kontrollér, at migration 022 er installeret."));return;}
    const latest = data?.[0] || null;
    if(latest){
      const label = {draft:"Kladde",proposed:"Afventer din accept",changes_requested:"Ændringer ønskes",accepted:"Accepteret",declined:"Afslået",withdrawn:"Trukket tilbage"}[latest.status] || latest.status;
      rulesHost.append(el("div","pill","Version "+latest.version+" · "+label));
      rulesHost.append(el("h4","",latest.title));
      if(latest.created_by === user.id && ["draft","changes_requested"].includes(latest.status)){
        rulesHost.append(el("p","small muted",latest.status==="draft"?"Din kladde er ikke sendt endnu.":"Modtageren har bedt om ændringer. Du kan tilpasse svarene og sende forslaget igen."));
        rulesHost.append(createRulesetForm(relationship,otherId,latest));
      } else {
        rulesHost.append(el("pre","ruleset-document",latest.document));
        if(latest.status==="proposed" && latest.assigned_to===user.id){
          const actions=el("div","row");
          actions.append(btn("Acceptér regelsættet","",()=>respondRuleset(latest.id,"accepted")));
          actions.append(btn("Bed om ændringer","secondary",()=>respondRuleset(latest.id,"changes_requested")));
          actions.append(btn("Afslå","secondary",()=>respondRuleset(latest.id,"declined")));
          rulesHost.append(actions);
        } else if(latest.status==="proposed" && latest.created_by===user.id){
          rulesHost.append(el("p","small muted","Forslaget er sendt og afventer, at modtageren læser og tager stilling."));
          rulesHost.append(btn("Træk forslaget tilbage","secondary",()=>respondRuleset(latest.id,"withdrawn")));
        } else if(latest.status==="accepted"){
          rulesHost.append(el("p","small muted","Begge kan altid bede om at ændre eller stoppe en aftale. En ny version kræver en ny accept."));
          if(latest.created_by===user.id) rulesHost.append(createRulesetFormButton(relationship,otherId,rulesHost));
        } else if(latest.status==="declined" || latest.status==="withdrawn"){
          rulesHost.append(el("p","small muted","Dette forslag er afsluttet. Et nyt regelsæt kan oprettes som en ny version."));
          if(latest.created_by===user.id) rulesHost.append(createRulesetFormButton(relationship,otherId,rulesHost));
        }
      }
    } else if(ownRole==="dominant" && ["sub","slave"].includes(person?.role)){
      rulesHost.append(el("p","small muted","Besvar spørgsmålene, så samler DOMINUS dine svar i et læsbart forslag, som den anden part kan gennemgå og acceptere eller afslå."));
      rulesHost.append(createRulesetForm(relationship,otherId,null));
    } else if(ownRole==="sub" || ownRole==="slave"){
      rulesHost.append(el("p","small muted","Den anden part kan vælge at udarbejde et regelsæt. Det er helt frivilligt."));
    } else {
      rulesHost.append(el("p","small muted","Et regelsæt kan oprettes, når en Dominant og en Sub/Slave har en aktiv relation."));
    }
  }

  function createRulesetFormButton(relationship,otherId,hostNode){
    const wrapper=el("div","ruleset-new-version");
    wrapper.append(btn("Foreslå ny version","secondary",()=>{
      wrapper.replaceWith(createRulesetForm(relationship,otherId,null));
    }));
    return wrapper;
  }

  function createRulesetForm(relationship,otherId,existing){
    const form=document.createElement("form");
    form.className="ruleset-form";
    const titleLabel=el("label","","Titel på regelsættet");
    const title=el("input");title.required=true;title.maxLength=100;title.value=existing?.title||"Fælles regelsæt";titleLabel.append(title);form.append(titleLabel);
    const fields={};
    RULESET_QUESTIONS.forEach(([key,label,help])=>{
      const wrap=el("label","",label);
      wrap.append(el("span","small muted",help));
      const input=document.createElement("textarea");
      input.required=true;input.maxLength=1000;input.rows=3;
      input.value=existing?.answers?.[key]||"";
      input.placeholder="Skriv jeres ønskede aftale eller princip…";
      wrap.append(input);form.append(wrap);fields[key]=input;
    });
    const preview=btn("Vis forslag","secondary",()=>{
      if(!form.reportValidity())return;
      const answers=Object.fromEntries(Object.entries(fields).map(([k,v])=>[k,v.value.trim()]));
      const previewNode=el("pre","ruleset-document ruleset-preview",buildRulesetDocument(answers));
      const old=form.querySelector(".ruleset-preview");if(old)old.remove();
      form.append(previewNode);
    });
    const submit=el("button","",existing?.status==="changes_requested"?"Send revideret forslag":"Send regelsæt til gennemgang");
    submit.type="submit";
    form.append(preview,submit);
    form.addEventListener("submit",async event=>{
      event.preventDefault();
      if(!form.reportValidity()||busy)return;
      const answers=Object.fromEntries(Object.entries(fields).map(([k,v])=>[k,v.value.trim()]));
      const documentText=buildRulesetDocument(answers);
      busy=true;submit.disabled=true;
      let result;
      if(existing){
        result=await client.from("relationship_rulesets").update({title:title.value.trim(),answers,document:documentText,status:"proposed"}).eq("id",existing.id);
      }else{
        const {data:versions,error:versionError}=await client.from("relationship_rulesets").select("version").eq("relationship_id",relationship.id).order("version",{ascending:false}).limit(1);
        if(versionError){busy=false;submit.disabled=false;say("Versionshistorikken kunne ikke hentes.","error");return;}
        const version=(versions?.[0]?.version||0)+1;
        const inserted=await client.from("relationship_rulesets").insert({relationship_id:relationship.id,version,created_by:user.id,assigned_to:otherId,title:title.value.trim(),answers,document:documentText});
        result=inserted.error?inserted:await client.from("relationship_rulesets").update({status:"proposed"}).eq("relationship_id",relationship.id).eq("version",version);
      }
      busy=false;submit.disabled=false;
      if(result.error){say("Regelsættet kunne ikke gemmes. Kontrollér, at relationen stadig er aktiv og migration 022 er installeret.","error");return;}
      say("Regelsættet er sendt til gennemgang. Det er ikke aktivt, før modtageren accepterer.","success");
      await load();
    });
    return form;
  }

  async function respondRuleset(id,nextStatus){
    if(busy)return;
    const promptText=nextStatus==="accepted"?"Accepter dette regelsæt? Det bliver en fælles aftale, men kan altid ændres eller stoppes.":nextStatus==="changes_requested"?"Bed om ændringer? Du kan altid afslå i stedet.":nextStatus==="declined"?"Afslå regelsættet?":"Træk forslaget tilbage?";
    if(!window.confirm(promptText))return;
    busy=true;
    const {error}=await client.from("relationship_rulesets").update({status:nextStatus}).eq("id",id);
    busy=false;
    if(error){say("Regelsættets status kunne ikke ændres.","error");return;}
    say(nextStatus==="accepted"?"Regelsættet er accepteret.":"Dit svar er registreret.","success");
    await load();
  }

  async function loadTasks(relationshipId, target, relationshipActive) {
    target.replaceChildren();
    const {data,error} = await client.from("relationship_tasks")
      .select("id,created_by,assigned_to,title,description,mode,intensity,status,due_at,created_at")
      .eq("relationship_id",relationshipId).order("created_at",{ascending:false}).limit(100);
    if (error) { target.append(el("p","small muted","Opgaver er endnu ikke tilgængelige. Migration 010 skal installeres.")); return; }
    target.append(el("h4","section","Opgaver"));
    if (!data?.length) { target.append(el("p","small muted","Ingen opgaver endnu.")); return; }
    data.forEach(task => {
      const item = el("div","card");
      item.append(el("strong","",task.title));
      item.append(el("div","small muted",task.status.toUpperCase() + " · " + task.mode + " · " + task.intensity));
      if (task.description) item.append(el("p","muted",task.description));
      if (task.due_at) item.append(el("div","small muted","Frist: " + new Date(task.due_at).toLocaleString("da-DK")));
      const actions = el("div","row");
      if (relationshipActive && task.status === "proposed" && task.assigned_to === user.id) {
        actions.append(btn("Acceptér", "", () => updateTask(task.id,"accepted",relationshipId,target)));
        actions.append(btn("Afslå","secondary",() => updateTask(task.id,"declined",relationshipId,target)));
      }
      if (task.status === "proposed" && task.created_by === user.id) actions.append(btn("Annullér","secondary",() => updateTask(task.id,"cancelled",relationshipId,target)));
      if (relationshipActive && task.status === "accepted" && task.assigned_to === user.id) actions.append(btn("Markér udført","",() => updateTask(task.id,"completed",relationshipId,target)));
      if (task.status === "accepted") actions.append(btn("Annullér","secondary",() => updateTask(task.id,"cancelled",relationshipId,target)));
      if (actions.childNodes.length) item.append(actions);
      target.append(item);
    });
  }

  async function updateTask(id,state,relationshipId,target) {
    if (busy) return;
    busy = true;
    const {error} = await client.from("relationship_tasks").update({status:state}).eq("id",id);
    busy = false;
    if (error) say("Opgavens status kunne ikke ændres. Kontrollér deltagernes rettigheder.","error");
    else { say("Opgaven er opdateret.","success"); await loadTasks(relationshipId,target,true); }
  }

  async function invite(inviteeId) {
    if (!user || busy) return;
    busy = true;
    const {error} = await client.from("relationships").insert({initiator_id:user.id,invitee_id:inviteeId});
    busy = false;
    if (error) say("Invitationen kunne ikke sendes. Et match og en aktiv aldersverifikation er påkrævet.","error");
    else { say("Invitation sendt. Relation aktiveres først, når den anden part accepterer.","success"); await load(); }
  }

  async function updateRelationship(id,state) {
    if (!user || busy) return;
    if (state === "ended" && !window.confirm("Afslut relationen? Det kan ikke fortrydes.")) return;
    busy = true;
    const {error} = await client.from("relationships").update({status:state}).eq("id",id);
    busy = false;
    if (error) say("Relationens status kunne ikke ændres.","error");
    else { say(state === "active" ? "Relationen er aktiv." : state === "paused" ? "Relationen er sat på pause." : state === "declined" ? "Invitationen er afslået." : "Relationen er afsluttet.","success"); await load(); }
  }

  client?.auth.onAuthStateChange(() => window.setTimeout(load,0));
  load();
})();
