(() => {
  const client = window.dominusSupabase;
  const status = document.getElementById("connectStatus");
  const profilesHost = document.getElementById("profiles");
  const matchesHost = document.getElementById("matches");
  const discoveryHost = document.getElementById("discoveryProfiles");
  const discoveryPanel = document.getElementById("discoveryPanel");
  const openDiscoveryButton = document.getElementById("openDiscovery");
  const closeDiscoveryButton = document.getElementById("closeDiscovery");
  const relationshipRoomsHost = document.getElementById("connectRelationshipRooms");
  const search = document.getElementById("connectSearch");
  const resultsCount = document.getElementById("connectResultsCount");
  const reportDialog = document.getElementById("reportDialog");
  const reportForm = document.getElementById("reportForm");
  const reportCategory = document.getElementById("reportCategory");
  const reportDetails = document.getElementById("reportDetails");
  const reportCancel = document.getElementById("reportCancel");
  const saveProfileBtn = document.getElementById("saveProfileBtn");
  if (!status || !profilesHost || !matchesHost) return;

  let user = null, profiles = [], discoveryProfiles = [], matches = [], liked = new Set(), passed = new Set(), busy = false, reportTarget = null, refreshSequence = 0, editorSequence = 0, relationships = [], relationshipPeople = [], searchSequence = 0, searchTimer = null, discoverySequence = 0, discoveryOpen = false, exactIdSearch = false, exactPublicId = null, discoveryTargetPreference = "all";
  const node = (tag, cls, value) => {
    const item = document.createElement(tag);
    if (cls) item.className = cls;
    if (value !== undefined) item.textContent = value;
    return item;
  };
  const button = (label, cls, fn) => {
    const item = node("button", cls, label);
    item.type = "button";
    item.addEventListener("click", fn);
    return item;
  };
  const say = (message, kind = "") => {
    status.textContent = message;
    status.className = "notice" + (kind ? " " + kind : "");
  };
  const roleName = role => ({dominant:"Styrende part (Hersker/Herskerinde)",sub:"Sub",slave:"Slave",switch:"Switch",other:"Andet"}[role] || "Andet");
  const cardMessage = (host, message) => host.append(node("div","card muted",message));

  async function refresh() {
    const sequence = ++refreshSequence;
    ++discoverySequence;
    profilesHost.replaceChildren();
    matchesHost.replaceChildren();
    if (!client) {
      say("Supabase-forbindelsen mangler. CONNECT er lukket.", "error");
      cardMessage(profilesHost,"Forbindelsen er ikke tilgængelig.");
      return;
    }
    try {
      const {data: sessionData,error: sessionError} = await client.auth.getSession();
      if (sequence !== refreshSequence) return;
      if (sessionError) {
        clearPrivateRelationshipContext();
        user = null;
        profiles = [];
        matches = [];
        discoveryProfiles = [];
        liked = new Set();
        passed = new Set();
        relationships = [];
        relationshipPeople = [];
        ++discoverySequence;
        if (discoveryHost) discoveryHost.replaceChildren();
        if (relationshipRoomsHost) relationshipRoomsHost.replaceChildren();
        profilesHost.replaceChildren();
        matchesHost.replaceChildren();
        say("Loginstatus kunne ikke kontrolleres. CONNECT er låst, indtil kontoen kan bekræftes.", "error");
        cardMessage(profilesHost,"Log ind igen, når forbindelsen er genoprettet.");
        cardMessage(matchesHost,"Matches er skjult, indtil loginstatus kan bekræftes.");
        if (discoveryHost) cardMessage(discoveryHost,"Opdagelse er midlertidigt låst.");
        if (relationshipRoomsHost) cardMessage(relationshipRoomsHost,"Relationer er skjult, indtil loginstatus kan bekræftes.");
        return;
      }
      const requestedUser = sessionData.session?.user || null;
      user = requestedUser;
      if (!user) {
        clearPrivateRelationshipContext();
        profiles = [];
        matches = [];
        discoveryProfiles = [];
        liked = new Set();
        relationships = [];
        relationshipPeople = [];
        passed = new Set();
        ++discoverySequence;
        if(discoveryHost)discoveryHost.replaceChildren(node("div","card muted","Log ind for at opdage profiler."));
        cardMessage(profilesHost,"Log ind for at se profiler.");
        if (relationshipRoomsHost) cardMessage(relationshipRoomsHost,"Log ind for at se dine relationer.");
       if(discoveryHost)cardMessage(discoveryHost,"Log ind for at opdage profiler.");
        cardMessage(matchesHost,"Log ind for at se matches.");
        say("Opret en konto eller log ind øverst på CONNECT for at bruge funktionerne.");
        return;
      }

      say("Kontrollerer din 18+-bekræftelse…");
      const {data: eligible,error: eligibilityError} = await client.rpc("can_submit_profile_consent");
      if (sequence !== refreshSequence || user?.id !== requestedUser.id) return;
      if (eligibilityError || eligible !== true) {
        clearPrivateRelationshipContext();
        profiles = [];
        matches = [];
        discoveryProfiles = [];
        liked = new Set();
        relationships = [];
        relationshipPeople = [];
        passed = new Set();
        ++discoverySequence;
        if(discoveryHost)discoveryHost.replaceChildren(node("div","card muted","Opdagelse kræver aktiv 18+-bekræftelse."));
        if (relationshipRoomsHost) cardMessage(relationshipRoomsHost,"Relationer kræver 18+-bekræftelse.");
        say("CONNECT er låst. Adgang kræver en aktiv 18+-erklæring. Offentlig profilvisning kræver desuden profilens ejers aktive samtykke. Bekræft, at du er 18 år eller ældre, for at fortsætte.");
        cardMessage(profilesHost,"Profiler vises først, når din konto har en aktiv 18+-erklæring og det nødvendige samtykke.");
        cardMessage(matchesHost,"Matches vises, når din konto opfylder sikkerhedskravene.");
        return;
      }

      say("Henter dine relationer…");
      const {data: relData,error: relError} = await client.from("relationships")
        .select("id,initiator_id,invitee_id,status,created_at,accepted_at,ended_at,initiator_relation_role,invitee_relation_role,dominant_display_name,submissive_display_name")
        .order("created_at",{ascending:false}).limit(100);
      if (sequence !== refreshSequence || user?.id !== requestedUser.id) return;
      if (relError) {
        profiles = [];
        matches = [];
        discoveryProfiles = [];
        liked = new Set();
        relationships = [];
        relationshipPeople = [];
        passed = new Set();
        ++discoverySequence;
        if(discoveryHost)discoveryHost.replaceChildren(node("div","card muted","Opdagelse er midlertidigt utilgængelig."));
        say("Dine relationer kunne ikke indlæses. Adgangen er lukket, indtil fejlen er løst.", "error");
        cardMessage(profilesHost,"Søg efter en person via vedkommendes DOMINUS-ID.");
        cardMessage(matchesHost,"Relationer kunne ikke indlæses.");
        return;
      }
      profiles = [];
      liked = new Set();
      relationships = relData || [];
      const relationIds = [...new Set(relationships.flatMap(r => [r.initiator_id,r.invitee_id]).filter(id => id !== requestedUser.id))];
      if (relationIds.length) {
        const people = await client.from("profiles").select("id,handle,display_name,city,bio,avatar_path").in("id",relationIds);
        if (sequence !== refreshSequence || user?.id !== requestedUser.id) return;
        relationshipPeople = people.error ? [] : (people.data || []);
      } else {
        relationshipPeople = [];
      }
      const photoRows = [...(relationshipPeople || [])];
      await Promise.all(photoRows.map(async profile => {
        if (!profile.avatar_path) return;
        const { data: signed } = await client.storage.from("profile-photos").createSignedUrl(profile.avatar_path, 900);
        if (signed?.signedUrl) profile.avatar_url = signed.signedUrl;
      }));
      if (sequence !== refreshSequence || user?.id !== requestedUser.id) return;
      const [likeResult,passResult,matchResult] = await Promise.all([
        client.from("likes").select("recipient_id").eq("sender_id",requestedUser.id).limit(500),
        client.from("profile_passes").select("passed_user_id").eq("user_id",requestedUser.id).limit(1000),
        client.from("matches").select("match_user_id,handle,display_name,city,bio,avatar_path,matched_at,my_intent,their_intent").order("matched_at",{ascending:false}).limit(100),
      ]);
      if (sequence !== refreshSequence || user?.id !== requestedUser.id) return;
      if(likeResult.error || passResult.error) {
        matches = [];
        liked = new Set();
        passed = new Set();
        discoveryProfiles = [];
        ++discoverySequence;
        if(discoveryHost)discoveryHost.replaceChildren(node("div","card muted","Interesser eller swipehistorik kunne ikke indlæses sikkert. Opdagelse er derfor låst, indtil du prøver igen."));
        say("Din CONNECT-historik kunne ikke indlæses sikkert. Opdagelse er midlertidigt låst.", "error");
        return;
      }
      liked = new Set((likeResult.data || []).map(row=>row.recipient_id));
      passed = new Set((passResult.data || []).map(row=>row.passed_user_id));
      if (matchResult.error) {
        matches = [];
        discoveryProfiles = [];
        if (discoveryHost) discoveryHost.replaceChildren(node("div","card muted","Dine matches kunne ikke indlæses sikkert. Prøv at opdatere CONNECT."));
        if (sequence !== refreshSequence || user?.id !== requestedUser.id) return;
        renderProfiles();
        cardMessage(matchesHost,"Matchlisten er midlertidigt utilgængelig. Dine relationer er ikke ændret.");
        renderRelationshipRooms(requestedUser.id);
        say("Matchlisten kunne ikke indlæses. Prøv igen, før du fortsætter.","error");
        return;
      }
      matches = matchResult.data || [];
      await Promise.all(matches.map(async profile=>{
        if(!profile.avatar_path)return;
        const {data:signed}=await client.storage.from("profile-photos").createSignedUrl(profile.avatar_path,900);
        if(signed?.signedUrl)profile.avatar_url=signed.signedUrl;
      }));
      if (sequence !== refreshSequence || user?.id !== requestedUser.id) return;
      renderProfiles();
      renderMatches(matches);
      renderRelationshipRooms(requestedUser.id);
      discoveryOpen=true;
      discoveryPanel?.classList.remove("hidden");
      await loadDiscoveryProfiles();
      say("Swipe profiler, eller vælg præcist hvilket match du ønsker.");
    } catch {
      if (sequence !== refreshSequence) return;
      profiles = [];
      matches = [];
      discoveryProfiles = [];
      liked = new Set();
      passed = new Set();
      relationships = [];
      relationshipPeople = [];
      profilesHost.replaceChildren();
      matchesHost.replaceChildren();
      if (discoveryHost) discoveryHost.replaceChildren();
      if (relationshipRoomsHost) relationshipRoomsHost.replaceChildren();
      say("CONNECT kunne ikke opdateres på grund af en forbindelsesfejl. Matches, opdagelse og relationer er skjult, indtil data kan indlæses sikkert.", "error");
      cardMessage(profilesHost,"Profiler kunne ikke indlæses. Prøv igen.");
      cardMessage(matchesHost,"Matches kunne ikke indlæses. Prøv igen.");
      if (discoveryHost) cardMessage(discoveryHost,"Opdagelse er midlertidigt utilgængelig.");
      if (relationshipRoomsHost) cardMessage(relationshipRoomsHost,"Relationer kunne ikke indlæses. Prøv igen.");
    }
  }
  async function loadDiscoveryProfiles() {
    if(!discoveryHost || !user || !client)return;
    const sequence=++discoverySequence;
    const requestedUserId=user.id;
    discoveryProfiles=[];
    discoveryHost.replaceChildren(node("p","small muted","Henter synlige profiler…"));
    try {
      const targetIntent=discoveryTargetPreference==="all"?null:discoveryTargetPreference==="slave_pool"?"slave":"dominant";
      const interestPromise=client.rpc("get_connect_interest_pool",{target_intent:targetIntent});
      if(discoveryTargetPreference==="all") {
        const [profileResult,likeResult,passResult,interestResult]=await Promise.all([
          client.from("profiles").select("id,handle,display_name,city,bio,avatar_path,created_at").eq("is_visible",true).neq("id",requestedUserId).order("created_at",{ascending:false}).limit(100),
          client.from("likes").select("recipient_id").eq("sender_id",requestedUserId).limit(500),
          client.from("profile_passes").select("passed_user_id").eq("user_id",requestedUserId).limit(1000),
          interestPromise
        ]);
        if(sequence!==discoverySequence || user?.id!==requestedUserId)return;
        if(profileResult.error || likeResult.error || passResult.error || interestResult.error) throw (profileResult.error||likeResult.error||passResult.error||interestResult.error);
        const likedIds=new Set((likeResult.data||[]).map(x=>x.recipient_id));
        const incomingIntents=new Map((interestResult.data||[]).map(x=>[x.id,x.relation_intent]));
        passed=new Set((passResult.data||[]).map(x=>x.passed_user_id));
        const relatedIds=new Set(relationships.flatMap(r=>[r.initiator_id,r.invitee_id]));
        discoveryProfiles=(profileResult.data||[])
          .filter(p=>!likedIds.has(p.id)&&!passed.has(p.id)&&!relatedIds.has(p.id))
          .map(p=>({...p,incoming_intent:incomingIntents.get(p.id)||null}));
      } else {
        const [interestResult,likeResult,passResult]=await Promise.all([
          interestPromise,
          client.from("likes").select("recipient_id").eq("sender_id",requestedUserId).limit(500),
          client.from("profile_passes").select("passed_user_id").eq("user_id",requestedUserId).limit(1000)
        ]);
        if(sequence!==discoverySequence || user?.id!==requestedUserId)return;
        if(interestResult.error || likeResult.error || passResult.error) throw (interestResult.error||likeResult.error||passResult.error);
        const likedIds=new Set((likeResult.data||[]).map(x=>x.recipient_id));
        passed=new Set((passResult.data||[]).map(x=>x.passed_user_id));
        const relatedIds=new Set(relationships.flatMap(r=>[r.initiator_id,r.invitee_id]));
        discoveryProfiles=(interestResult.data||[])
          .filter(p=>!likedIds.has(p.id)&&!passed.has(p.id)&&!relatedIds.has(p.id));
      }
      await Promise.all(discoveryProfiles.map(async p=>{
        if(!p.avatar_path)return;
        const {data:signed}=await client.storage.from("profile-photos").createSignedUrl(p.avatar_path,900);
        if(signed?.signedUrl)p.avatar_url=signed.signedUrl;
      }));
      if(sequence!==discoverySequence || user?.id!==requestedUserId)return;
      renderDiscovery();
    } catch {
      if(sequence===discoverySequence && user?.id===requestedUserId) {
        discoveryProfiles=[];
        discoveryHost.replaceChildren(node("div","card muted","Opdagelse kunne ikke indlæses. Prøv igen."));
      }
    }
  }

  function renderDiscovery() {
    if(!discoveryHost)return;
    discoveryHost.replaceChildren();
    const targetFilter=node("label","discovery-target-filter","Vis profiler");
    const targetSelect=node("select","discovery-target-select");
    [["all","Alle"],["slave_pool","Vil være min slave"],["dominant_pool","Vil være min styrende part"]].forEach(([value,label])=>{
      const option=node("option","",label);option.value=value;targetSelect.append(option);
    });
    targetSelect.value=discoveryTargetPreference;
    targetSelect.addEventListener("change",()=>{
      discoveryTargetPreference=targetSelect.value;
      loadDiscoveryProfiles();
    });
    targetFilter.append(targetSelect);
    discoveryHost.append(targetFilter);
    if(!discoveryProfiles.length) {
      const emptyText=discoveryTargetPreference==="slave_pool"?"Ingen har endnu valgt at ville være slave for dig.":discoveryTargetPreference==="dominant_pool"?"Ingen har endnu valgt at ville være styrende part for dig.":"Du har set alle profiler, der aktuelt er synlige for dig. Kom tilbage senere.";
      cardMessage(discoveryHost,emptyText);
      return;
    }
    const p=discoveryProfiles[0];
    const card=node("article","card discover-card discovery-swipe-card");
    const visual=node("div","discover-card-visual");
    if(p.avatar_url) {
      const image=node("img","discover-card-avatar");
      image.src=p.avatar_url;image.alt="Profilbillede for "+(p.display_name||p.handle);visual.append(image);
    } else visual.append(node("div","discover-initials",(p.display_name||p.handle||"D").trim().charAt(0).toLocaleUpperCase("da")));
    card.append(visual);
    const body=node("div","discover-card-body");
    body.append(node("h2","",p.display_name||p.handle));
    body.append(node("div","small muted","@"+p.handle+(p.city?" · "+p.city:"")));
    if(p.bio)body.append(node("p","discover-bio",p.bio));
    const incomingLabel=p.incoming_intent==="slave"?"Har valgt at ville være slave for dig.":p.incoming_intent==="dominant"?"Har valgt at være styrende part for dig.":discoveryTargetPreference==="slave_pool"?"Denne person har aktivt valgt at ville være slave for dig.":discoveryTargetPreference==="dominant_pool"?"Denne person har aktivt valgt at være styrende part for dig.":"Har endnu ikke angivet et rolleønske til dig. Vælg, hvad du ønsker med netop denne person.";
    body.append(node("p","small muted",incomingLabel));
    const actions=node("div","discover-actions");
    actions.append(button("Jeg vil være slave for dig","discover-connect",()=>sendLike(p.id,"slave")));
    actions.append(button("Jeg vil være styrende part for dig","secondary",()=>sendLike(p.id,"dominant")));
    actions.append(button("Match" ,"secondary",()=>sendLike(p.id,"normal")));
    actions.append(button("Spring over","secondary",()=>skipProfile(p.id)));

    const more=node("details","discover-more");more.append(node("summary","","Flere muligheder"));
    const secondary=node("div","discover-secondary-actions");
    secondary.append(button("Bloker","secondary",()=>blockUser(p.id)),button("Rapportér","secondary",()=>reportUser(p.id)));
    more.append(secondary);
    body.append(actions,more);card.append(body);discoveryHost.append(card);
    enableCardSwipe(card,visual,p.id);
    const counter=document.getElementById("discoveryCount");if(counter)counter.textContent=(passed.size+liked.size+1)+" · "+discoveryProfiles.length+" tilbage";
  }

  openDiscoveryButton?.addEventListener("click",async()=>{
    discoveryOpen=true;discoveryPanel?.classList.remove("hidden");
    if(!discoveryProfiles.length)await loadDiscoveryProfiles();
    discoveryPanel?.scrollIntoView({behavior:"smooth",block:"start"});
  });
  closeDiscoveryButton?.addEventListener("click",()=>{
    discoveryOpen=false;discoveryPanel?.classList.add("hidden");
  });

  async function skipProfile(id) {
    if (!user || !client || busy || passed.has(id)) return;
    const requestedUserId = user.id;
    busy = true;
    try {
      const { error } = await client.from("profile_passes").insert({
        user_id: requestedUserId,
        passed_user_id: id
      });
      if (user?.id !== requestedUserId) return;
      // A duplicate means the pass was already saved on another device/session.
      if (error && error.code !== "23505") {
        say("Dit swipe kunne ikke gemmes. Profilen er ikke sprunget over.", "error");
        return;
      }
      passed.add(id);
      discoveryProfiles=discoveryProfiles.filter(p=>p.id!==id);
      renderDiscovery();
      say("Profilen er sprunget over og gemt på din konto.");
    } catch {
      if (user?.id === requestedUserId) say("Dit swipe kunne ikke gemmes på grund af en forbindelsesfejl.", "error");
    } finally {
      busy = false;
    }
  }

  function enableCardSwipe(card, visual, profileId) {
    let start = null;
    let activePointerId = null;
    card.style.touchAction = "pan-y";
    const reset = () => {
      start = null;
      activePointerId = null;
      window.removeEventListener("pointerup", finish, true);
      window.removeEventListener("pointercancel", reset, true);
      card.classList.remove("swipe-like", "swipe-pass");
      visual.classList.remove("swipe-like", "swipe-pass");
    };
    const finish = event => {
      if (!start || event.pointerId !== activePointerId) return;
      const dx = event.clientX - start.x;
      const dy = event.clientY - start.y;
      reset();
      if (Math.abs(dx) < 85 || Math.abs(dx) < Math.abs(dy) * 1.35) return;
      if (dx > 0) sendLike(profileId,"normal");
      else skipProfile(profileId);
    };
    card.addEventListener("pointerdown", event => {
      if (!event.isPrimary || event.button !== 0 || event.target.closest("button,a,input,summary,details")) return;
      start = { x: event.clientX, y: event.clientY };
      activePointerId = event.pointerId;
      // Capture the gesture and also finish at window level. The window
      // fallback survives card hit-testing changes and pointer-capture loss.
      try { card.setPointerCapture(event.pointerId); } catch {}
      window.addEventListener("pointerup", finish, true);
      window.addEventListener("pointercancel", reset, true);
      card.classList.remove("swipe-like", "swipe-pass");
      visual.classList.remove("swipe-like", "swipe-pass");
    });
    card.addEventListener("pointermove", event => {
      if (!start || event.pointerId !== activePointerId || !event.isPrimary) return;
      const dx = event.clientX - start.x;
      const dy = event.clientY - start.y;
      if (Math.abs(dx) < 12 || Math.abs(dx) < Math.abs(dy) * 1.25) return;
      card.classList.toggle("swipe-like", dx > 0);
      card.classList.toggle("swipe-pass", dx < 0);
      visual.classList.toggle("swipe-like", dx > 0);
      visual.classList.toggle("swipe-pass", dx < 0);
    });
  }

  async function searchProfilesOnServer() {
    const sequence = ++searchSequence;
    const entered = (search?.value || "").trim().toUpperCase();
    const publicId = entered.replace(/\s/g, "");
    if (!entered) {
      exactIdSearch = false;
      exactPublicId = null;
      profiles = [];
      renderProfiles();
      say("Indtast et personligt DOMINUS-ID for at finde en bruger.");
      return;
    }
    if (!user || !client) return;
    if (!/^DOM-[0-9A-F]{32}$/.test(publicId)) {
      exactIdSearch = false;
      exactPublicId = null;
      profiles = [];
      renderProfiles();
      say("Indtast det fulde DOMINUS-ID, som personen har delt med dig.");
      return;
    }
    const exactId = publicId;
    say("Kontrollerer DOMINUS-ID…");
    try {
      // Exact-ID lookup is private discovery, not the public directory. Both
      // users still need age verification and active consent; mutual blocks
      // always prevent results. No aliases or free-text search.
      const { data, error } = await client.rpc("lookup_profile_by_public_id", { p_public_id: exactId });
      if (sequence !== searchSequence || !user) return;
      if (error) {
        say("ID'et kunne ikke kontrolleres. Prøv igen.", "error");
        return;
      }
      const foundProfile = Array.isArray(data) ? data[0] : data;
      exactIdSearch = Boolean(foundProfile);
      exactPublicId = foundProfile ? exactId : null;
      profiles = foundProfile ? [foundProfile] : [];
      await Promise.all(profiles.map(async profile => {
        if (!profile.avatar_path) return;
        const { data: signed } = await client.storage.from("profile-photos").createSignedUrl(profile.avatar_path, 900);
        if (signed?.signedUrl) profile.avatar_url = signed.signedUrl;
      }));
      if (sequence !== searchSequence) return;
      renderProfiles();
      say(profiles.length
        ? "ID'et matcher en profil. Vælg, hvilken relation du ønsker at foreslå."
        : "Vi fandt ingen profil med det ID. Kontrollér ID'et med personen.");
    } catch {
      if (sequence === searchSequence) say("ID'et kunne ikke kontrolleres på grund af en forbindelsesfejl.", "error");
    }
  }

  function scheduleProfileSearch() {
    // Invalidate any in-flight request immediately so stale results cannot flash
    // while the debounce timer waits for the user's next keystroke.
    searchSequence++;
    exactIdSearch = false;
    exactPublicId = null;
    if (searchTimer) window.clearTimeout(searchTimer);
    searchTimer = window.setTimeout(searchProfilesOnServer, 300);
  }

  function renderProfiles() {
    profilesHost.replaceChildren();
    // The private-ID panel is an exact lookup, not a filtered discovery list.
    // Keep it independent of removed legacy profile-role and search-filter controls.
    const rows = exactIdSearch ? profiles.slice() : profiles.filter(p => !passed.has(p.id));
    if (resultsCount) resultsCount.textContent = rows.length === 1 ? "1 profil fundet via DOMINUS-ID." : rows.length + " profiler";
    if (!rows.length) {
      cardMessage(profilesHost, profiles.length ? "Ingen profiler matcher dine filtre." : "Der er endnu ingen profiler, som er synlige for dig.");
      return;
    }
    for (const p of rows) {
      const card = node("article","card discover-card");
      const visual = node("div","discover-card-visual");
      if (p.avatar_url) {
        const image = node("img","discover-card-avatar");
        image.src = p.avatar_url;
        image.alt = "Profilbillede for " + (p.display_name || p.handle);
        visual.append(image);
      } else {
        const initial = (p.display_name || p.handle || "D").trim().charAt(0).toLocaleUpperCase("da");
        visual.append(node("div","discover-initials",initial));
      }
      // Relationship roles are agreed per match, never inherited from a public profile.
      card.append(visual);
      const body = node("div","discover-card-body");
      body.append(node("h2","",p.display_name || p.handle));
      body.append(node("div","small muted","@" + p.handle + (p.city ? " · " + p.city : "")));
      if (p.bio) body.append(node("p","discover-bio",p.bio));
      const actions = node("div","discover-actions");
      actions.append(button("Jeg vil være slave for dig","discover-connect",() => sendConnectInvitation(p.id,"slave")));
      actions.append(button("Jeg vil være styrende part for dig","secondary",() => sendConnectInvitation(p.id,"dominant")));
      actions.append(button("Match normalt","secondary",() => sendConnectInvitation(p.id,"undefined")));
      const more = node("details","discover-more");
      more.append(node("summary","","Flere muligheder"));
      const secondaryActions = node("div","discover-secondary-actions");
      secondaryActions.append(button("Bloker","secondary",() => blockUser(p.id)),button("Rapportér","secondary",() => reportUser(p.id)));
      more.append(secondaryActions);
      body.append(actions,more);
      card.append(body);
      profilesHost.append(card);
    }
  }

  function renderMatches(rows) {
    matchesHost.replaceChildren();
    if (!rows.length) {
      cardMessage(matchesHost,"Dine gensidige likes vises her, når begge har vist interesse.");
      return;
    }
    for (const m of rows) {
      const card = node("article","card");
      card.dataset.onlineUserId = m.match_user_id;
      if (m.avatar_url) {
        const image = node("img","match-card-avatar");
        image.src = m.avatar_url;
        image.alt = "Profilbillede for " + (m.display_name || m.handle);
        card.append(image);
      }
      card.append(node("h3","",m.display_name || m.handle));
      card.append(node("div","small muted","@" + m.handle + (m.city ? " · " + m.city : "")));
      if (m.bio) card.append(node("p","muted",m.bio));
      const intentLabel = value => ({slave:"Vil være slave",dominant:"Vil være styrende part",normal:"Normalt match"}[value] || "Ikke angivet");
      card.append(node("p","small muted","Dit valg: "+intentLabel(m.my_intent)+" · Deres valg: "+intentLabel(m.their_intent)));
      card.append(node("p","notice","I har vist gensidig interesse. Et match er ikke samtykke til chat eller aktiviteter."));
      const existing = relationships.find(r =>
        [r.initiator_id,r.invitee_id].includes(user.id) &&
        [r.initiator_id,r.invitee_id].includes(m.match_user_id)
      );
      if (!existing) {
        const suggested=suggestedRoleFromIntents(m.my_intent,m.their_intent);
        card.append(node("p","small muted",suggested==="slave"
          ? "I har et match med et fælles rolleønske. Bekræft relationen nedenfor."
          : suggested==="dominant"
            ? "I har et match med et fælles rolleønske. Bekræft relationen nedenfor."
            : "Vælg, hvilken relation du ønsker med denne person. Den anden skal godkende forslaget."));
        card.append(button("Jeg vil være slave","",()=>sendConnectInvitation(m.match_user_id,"slave")));
        card.append(button("Jeg vil være styrende part","secondary",()=>sendConnectInvitation(m.match_user_id,"dominant")));
        card.append(button("Forbliv ubestemt","secondary",()=>sendConnectInvitation(m.match_user_id,"undefined")));
      } else if (existing.status === "pending") {
        card.append(node("p","small muted",existing.invitee_id===user.id
          ? "Denne person har sendt dig en relationsinvitation. Du kan besvare den under DYNAMIC."
          : "Din relationsinvitation afventer svar."));
      } else if (existing.status === "active" || existing.status === "paused") {
        card.append(node("p","small muted",existing.status==="active"?"I har allerede en aktiv relation.":"Jeres relation er sat på pause."));
        card.append(button("Åbn relationsrum","",()=>openRelationshipRoom(existing)));
      } else {
        card.append(node("p","small muted","I har tidligere haft en relation, som nu er afsluttet."));
      }
      card.append(button("Bloker","secondary",() => blockUser(m.match_user_id)));
      matchesHost.append(card);
    }
  }

  const roomDialog = document.getElementById("relationshipRoomDialog");
  const closeRoomDialog = document.getElementById("closeRelationshipRoom");
  const roomTitle = document.getElementById("relationshipRoomTitle");
  const roomRoles = document.getElementById("relationshipRoomRoles");
  const roomBio = document.getElementById("relationshipRoomBio");
  const roomPermissions = document.getElementById("relationshipRoomPermissions");
  const roomDynamic = document.getElementById("roomOpenDynamic");
  const roomRoulette = document.getElementById("roomOpenRoulette");
  const roomChat = document.getElementById("roomOpenChat");
  let openedRoomId = null;
  let roomOpenSequence = 0;

  function clearPrivateRelationshipContext() {
    roomOpenSequence++;
    openedRoomId = null;
    window.dominusActiveRelationshipId = null;
    if (roomDialog?.open) roomDialog.close();
    if (roomTitle) roomTitle.textContent = "";
    if (roomRoles) roomRoles.textContent = "";
    if (roomBio) roomBio.textContent = "";
    if (roomPermissions) roomPermissions.replaceChildren();
    window.dispatchEvent(new CustomEvent("dominus:relationship-change",{detail:{id:null,partnerId:null}}));
    window.dispatchEvent(new CustomEvent("dominus:relationship-context-updated",{detail:{id:null,status:null}}));
  }

  function relationshipPersonLabel(r,mine,person) {
    const fallback=person?.display_name||person?.handle||"DOMINUS-medlem";
    if(mine==="dominant") return "Din slave "+(r.submissive_display_name||fallback);
    if(["sub","slave"].includes(mine)) return "Din styrende part "+(r.dominant_display_name||fallback);
    return fallback;
  }

  async function openRelationshipRoom(r, source = "connect") {
    const requestId = ++roomOpenSequence;
    const currentUserId = user?.id;
    if (!currentUserId || !roomDialog) return;
    const otherId = r.initiator_id === currentUserId ? r.invitee_id : r.initiator_id;
    const person = relationshipPeople.find(p => p.id === otherId);
    const mine = r.initiator_id === currentUserId ? r.initiator_relation_role : r.invitee_relation_role;
    const theirs = r.initiator_id === currentUserId ? r.invitee_relation_role : r.initiator_relation_role;
    const bothUndecided=(mine||"undefined")==="undefined"&&(theirs||"undefined")==="undefined";
    const canManageDisplayNames=mine==="dominant"||bothUndecided;
    let ownProfile=null;
    if(canManageDisplayNames) {
      try {
        const {data}=await client.from("profiles").select("display_name,handle").eq("id",currentUserId).maybeSingle();
        ownProfile=data;
      } catch {}
      if(user?.id!==currentUserId || requestId!==roomOpenSequence)return;
    }
    if(user?.id!==currentUserId || requestId!==roomOpenSequence)return;
    const roleLabel = role => ({dominant:"Styrende part (Hersker/Herskerinde)",sub:"Sub",slave:"Slave",switch:"Switch",other:"Andet",undefined:"Ubestemt"}[role || "undefined"]);
    openedRoomId = r.id;
    window.dominusActiveRelationshipId = r.id;
    window.dispatchEvent(new CustomEvent("dominus:relationship-change",{detail:{id:r.id,partnerId:otherId}}));
    roomTitle.textContent = relationshipPersonLabel(r,mine,person);
    roomRoles.textContent = roleLabel(mine)+" · "+roleLabel(theirs)+(r.status === "paused" ? " · På pause" : r.status === "ended" ? " · Afsluttet" : "");
    roomBio.textContent = person?.bio || "Jeres private rum til denne relation.";

    const hasRouletteAccess=bothUndecided||(mine==="dominant"&&["sub","slave"].includes(theirs));
    if(roomRoulette) roomRoulette.hidden=source!=="chat"||r.status!=="active"||!hasRouletteAccess;
    if (roomPermissions) {
      roomPermissions.replaceChildren();
      const note=node("p","small muted",bothUndecided
        ? "I kan begge ændre de fælles visningsnavne, mens I er Ubestemte. Navnene beskriver en eventuel senere styrende part- og Sub/Slave-rolle."
        : mine==="dominant"
          ? "Du styrer relationens visningsnavne. Ændringer vises for begge og registreres i chatten."
          : ["sub","slave"].includes(mine)
            ? "Visningsnavne i relationen administreres af den styrende part. Du kan altid skrive om ønsker i chatten."
            : "Rollerne er endnu ikke afklaret.");
      roomPermissions.append(note);
      if(canManageDisplayNames) {
        const dominantLabel=node("label","",bothUndecided?"Fælles visningsnavn for den styrende part":"Dit navn, som din Sub/Slave ser");
        const dominantInput=node("input");
        dominantInput.maxLength=32;dominantInput.value=r.dominant_display_name||ownProfile?.display_name||ownProfile?.handle||"Styrende part";
        dominantLabel.append(dominantInput);
        const slaveLabel=node("label","",bothUndecided?"Fælles Sub/Slave-visningsnavn":"Din Sub/Slaves kaldenavn hos dig");
        const slaveInput=node("input");
        slaveInput.maxLength=32;slaveInput.value=r.submissive_display_name||person?.display_name||"";
        slaveLabel.append(slaveInput);
        const saveNames=button("Gem visningsnavne","",async()=>{
          if(busy || requestId!==roomOpenSequence || openedRoomId!==r.id)return;
          if(!dominantInput.value.trim()||!slaveInput.value.trim())return say("Begge navne skal udfyldes.","error");
          busy=true;saveNames.disabled=true;
          const {data,error}=await client.rpc("update_relationship_display_names",{
            target_relationship_id:r.id,
            target_dominant_name:dominantInput.value.trim(),
            target_submissive_name:slaveInput.value.trim()
          });
          busy=false;saveNames.disabled=false;
          if(requestId!==roomOpenSequence || openedRoomId!==r.id || user?.id!==currentUserId)return;
          if(error)return say("Visningsnavnene kunne ikke gemmes. Kontrollér relationen, og prøv igen.","error");
          r.dominant_display_name=data.dominant_display_name;
          r.submissive_display_name=data.submissive_display_name;
          say(bothUndecided?"De fælles visningsnavne er gemt og meddelt i chatten.":"Visningsnavnene er ændret og meddelt i chatten.","success");
          roomTitle.textContent=relationshipPersonLabel(r,mine,person);
          await refresh();
        });
        roomPermissions.append(dominantLabel,slaveLabel,saveNames);
      }
    }
    roomDialog.showModal();
  }
  window.dominusOpenRelationshipRoom = async (relationshipId, source = "connect") => {
    const relation=relationships.find(item=>item.id===relationshipId);
    if(!relation) {
      say("Relationsprofilen kunne ikke findes. Opdatér CONNECT og prøv igen.","error");
      return;
    }
    await openRelationshipRoom(relation,source);
  };
  closeRoomDialog?.addEventListener("click",() => {
    roomOpenSequence++;
    openedRoomId = null;
    roomDialog?.close();
  });
  roomDialog?.addEventListener("close",() => {
    roomOpenSequence++;
    openedRoomId = null;
  });
  roomDynamic?.addEventListener("click",() => {
    if (!openedRoomId) return;
    window.dominusActiveRelationshipId = openedRoomId;
    roomDialog?.close();
    document.querySelector('#tabs [data-tab="dynamic"]')?.click();
  });
  roomRoulette?.addEventListener("click",() => {
    if (!openedRoomId || typeof window.dominusOpenRoulette!=="function") return;
    const relationshipId=openedRoomId;
    window.dominusActiveRelationshipId=relationshipId;
    roomDialog?.close();
    window.dominusOpenRoulette(relationshipId);
  });
  roomChat?.addEventListener("click",() => {
    if (!openedRoomId) return;
    window.dominusActiveRelationshipId = openedRoomId;
    roomDialog?.close();
    document.querySelector('#tabs [data-tab="connect"]')?.click();
    const chatAccordion=document.querySelector(".chat-accordion");
    if (chatAccordion) {
      chatAccordion.open=true;
      chatAccordion.scrollIntoView({behavior:"smooth",block:"start"});
    }
  });

  function renderRelationshipRooms(currentUserId) {
    if (!relationshipRoomsHost) return;
    relationshipRoomsHost.replaceChildren();
    const active = relationships.filter(r => ["active","paused","ended"].includes(r.status));
    const pending = relationships.filter(r => r.status === "pending");
    if (!active.length && !pending.length) {
      cardMessage(relationshipRoomsHost,"Dine accepterede relationer vises her. Connect med en profil for at oprette en relation.");
      return;
    }
    const roleLabel = role => ({dominant:"Styrende part (Hersker/Herskerinde)",sub:"Sub",slave:"Slave",switch:"Switch",other:"Andet",undefined:"Ubestemt"}[role || "undefined"]);
    active.forEach(r => {
      const otherId = r.initiator_id === currentUserId ? r.invitee_id : r.initiator_id;
      const person = relationshipPeople.find(p => p.id === otherId);
      const mine = r.initiator_id === currentUserId ? r.initiator_relation_role : r.invitee_relation_role;
      const theirs = r.initiator_id === currentUserId ? r.invitee_relation_role : r.initiator_relation_role;
      const bothUndecided=(mine||"undefined")==="undefined"&&(theirs||"undefined")==="undefined";
      const canManagePause=mine==="dominant"||bothUndecided;
      const card = node("article","card relationship-room-card");
      card.dataset.onlineUserId = otherId;
      card.dataset.onlineRelationshipId = r.id;
      const header = node("div","relationship-room-heading");
      const identity = node("div","");
      identity.append(node("h3","",relationshipPersonLabel(r,mine,person)));
      identity.append(node("div","small muted","@" + (person?.handle || "medlem") + (person?.city ? " · " + person.city : "")));
      header.append(identity,node("span","pill",r.status === "active" ? "AKTIV" : r.status === "paused" ? "PAUSE" : "AFSLUTTET"));
      card.append(header);
      card.append(node("p","small muted",roleLabel(mine)+" · "+roleLabel(theirs)));
      if (r.status === "active" && ["dominant","undefined"].includes(mine || "undefined")) {
        const visibility = node("label","relationship-online-setting");
        const checkbox = node("input","");
        checkbox.type = "checkbox";
        checkbox.checked = false;
        checkbox.setAttribute("aria-label", "Vis mig som online for denne relation");
        checkbox.dataset.relationshipOnlineToggle = r.id;
        checkbox.addEventListener("change", async () => {
          const requestedUserId = currentUserId;
          const previousValue = !checkbox.checked;
          const enabled = checkbox.checked;
          checkbox.disabled = true;
          try {
            const { error } = await client.rpc("set_relationship_online_visibility", {
              p_relationship_id: r.id,
              p_enabled: enabled
            });
            if (user?.id !== requestedUserId || !checkbox.isConnected) return;
            if (error) {
              checkbox.checked = previousValue;
              say("Online-synligheden kunne ikke ændres. Dit tidligere valg er bevaret.", "error");
              return;
            }
            window.dispatchEvent(new CustomEvent("dominus:online-preference-changed"));
          } catch {
            if (user?.id === requestedUserId && checkbox.isConnected) {
              checkbox.checked = previousValue;
              say("Online-synligheden kunne ikke ændres på grund af en forbindelsesfejl.", "error");
            }
          } finally {
            if (user?.id === requestedUserId && checkbox.isConnected) checkbox.disabled = false;
          }
        });
        visibility.append(checkbox, node("span","small","Vis mig som online for denne relation"));
        card.append(
          visibility,
          node("p","small muted relationship-online-help",
            "Når du er online, vises en enkel Online-markering for denne relation. DOMINUS viser ikke, hvornår du sidst var aktiv.")
        );
      } else if (r.status === "active" && ["sub","slave"].includes(mine)) {
        card.append(node("p","small muted","Online-synlighed for denne relation styres af den styrende part."));
      }
      if (person?.bio) card.append(node("p","muted",person.bio));
      if (person?.avatar_url) {
        const avatar = node("img","relationship-list-avatar");
        avatar.src = person.avatar_url;
        avatar.alt = "Profilbillede for " + (person.display_name || person.handle || "medlem");
        card.prepend(avatar);
      }
      const actions = node("div","relationship-room-actions");
      actions.append(button("Åbn relationsrum","",() => openRelationshipRoom(r)));
      if (r.status === "active" && canManagePause) {
        actions.append(button("Sæt på pause","secondary",async () => {
          if (!window.confirm("Sæt relationen på pause? Den styrende part kan genoptage den senere.")) return;
          const requestedUserId = user?.id;
          const {error} = await client.from("relationships").update({status:"paused"}).eq("id",r.id);
          if (user?.id !== requestedUserId) return;
          if (error) return say("Relationen kunne ikke sættes på pause. Prøv igen.","error");
          say("Relationen er sat på pause. Roulette og nye aktiviteter er låst, indtil den styrende part genoptager den.","success");
          window.dispatchEvent(new CustomEvent("dominus:relationship-state-change",{detail:{id:r.id,status:"paused"}}));
          await refresh();
        }));
      } else if (r.status === "active" && !canManagePause && ["sub","slave"].includes(mine)) {
        actions.append(node("p","small muted","Pause og genoptagelse styres af den styrende part. Du kan altid afslutte relationen."));
      } else if (r.status === "paused" && canManagePause) {
        actions.append(button("Genoptag","secondary",async () => {
          const requestedUserId = user?.id;
          const {error} = await client.from("relationships").update({status:"active"}).eq("id",r.id);
          if (user?.id !== requestedUserId) return;
          if (error) return say("Relationen kunne ikke genoptages. Prøv igen.","error");
          say("Relationen er genoptaget.","success");
          window.dispatchEvent(new CustomEvent("dominus:relationship-state-change",{detail:{id:r.id,status:"active"}}));
          await refresh();
        }));
      }
      if (r.status !== "ended") actions.append(button("Afslut relation","danger",async () => {
        if (!window.confirm("Afslut relationen permanent? I kan ikke genoptage denne relation bagefter.")) return;
        const requestedUserId = user?.id;
        const {data: endedStatus,error} = await client.rpc("end_relationship", { target_relationship_id: r.id });
        if (user?.id !== requestedUserId) return;
        if (error || endedStatus !== "ended") return say("Relationen kunne ikke afsluttes. Prøv igen.","error");
        if (window.dominusActiveRelationshipId === r.id) window.dominusActiveRelationshipId = null;
        say("Relationen er afsluttet. Dens historik bevares, men nye aktiviteter kan ikke oprettes.","success");
        window.dispatchEvent(new CustomEvent("dominus:relationship-state-change",{detail:{id:r.id,status:"ended"}}));
        await refresh();
      }));
      card.append(actions);
      relationshipRoomsHost.append(card);
    });
    if (pending.length) relationshipRoomsHost.append(node("div","notice small",pending.length+" relationsinvitation(er) afventer svar. Håndtér dem under DYNAMIC."));
  }

  async function sendLike(id, relationIntent = "normal") {
    if (!user || busy || liked.has(id)) return;
    const requestedUserId = user.id;
    busy = true;
    try {
      const {error} = await client.from("likes").insert({sender_id:requestedUserId,recipient_id:id,relation_intent:relationIntent});
      if (user?.id !== requestedUserId) return;
      if (error) {
        say(error.code === "23505" ? "Du har allerede vist interesse." : "Interessen kunne ikke sendes.",error.code === "23505" ? "" : "error");
        return;
      }
      liked.add(id);
      discoveryProfiles=discoveryProfiles.filter(p=>p.id!==id);
      renderDiscovery();
      say(relationIntent==="slave"?"Dit ønske om at være slave for profilen er sendt.":relationIntent==="dominant"?"Dit ønske om at være styrende part for profilen er sendt.":"Din normale matchinteresse er sendt.","success");
      await refresh();
    } catch {
      if (user?.id === requestedUserId) say("Interessen kunne ikke sendes på grund af en forbindelsesfejl.","error");
    } finally {
      busy = false;
    }
  }

  function suggestedRoleFromIntents(mine,theirs) {
    if(mine==="slave" && theirs==="dominant") return "slave";
    if(mine==="dominant" && theirs==="slave") return "dominant";
    return "undefined";
  }

  async function sendConnectInvitation(id, suggestedRole = "undefined") {
    if (!user) { say("Log ind for at sende en Connect-anmodning.", "error"); return; }
    if (busy) { say("En anden handling er stadig i gang. Prøv igen om et øjeblik.", "error"); return; }
    const requestedUserId = user.id;
    // Role intent is selected on the individual profile action, not during Connect.
    const initiatorRole=suggestedRole;
    if (!["dominant","slave","undefined"].includes(initiatorRole) || user?.id !== requestedUserId) return;
    const inviteeRole=initiatorRole==="dominant"?"slave":initiatorRole==="slave"?"dominant":"undefined";
    busy = true;
    say("Sender Connect-anmodning…");
    try {
      let error=null;
      if (exactIdSearch && exactPublicId) {
        const {error:rpcError}=await client.rpc("create_connect_invitation_by_public_id",{
          target_public_id:exactPublicId,
          target_initiator_role:initiatorRole
        });
        error=rpcError;
      } else {
        const result=await client.from("relationships").insert({
          initiator_id:requestedUserId,invitee_id:id,
          initiator_relation_role:initiatorRole,
          invitee_relation_role:inviteeRole
        });
        error=result.error;
      }
      if (user?.id !== requestedUserId) return;
      if (error) {
        say(error.code === "23505" ? "Der findes allerede en afventende eller aktiv relation til profilen." : error.message?.includes("not available") ? "Denne profil er ikke tilgængelig for Connect." : "Connect-anmodningen kunne ikke sendes. Kontrollér 18+-bekræftelse, aktivt samtykke, det delte DOMINUS-ID og at ingen af jer har blokeret den anden.", "error");
        return;
      }
      say(initiatorRole==="slave"?"Du har foreslået at være slave for profilen. Modtageren kan acceptere eller foreslå en anden rolle.":initiatorRole==="dominant"?"Du har foreslået at være styrende part for profilen. Modtageren kan acceptere eller foreslå en anden rolle.":"Du har sendt en almindelig Connect-anmodning. I kan aftale roller senere.", "success");
      await refresh();
    } catch {
      if (user?.id === requestedUserId) say("Connect-anmodningen kunne ikke sendes på grund af en forbindelsesfejl.","error");
    } finally {
      busy = false;
    }
  }

  async function blockUser(id) {
    if (!user || busy || !window.confirm("Blokér profilen? I skjules for hinanden, og eventuelle matches forsvinder.")) return;
    const requestedUserId = user.id;
    busy = true;
    try {
      const {error} = await client.from("blocks").insert({blocker_id:requestedUserId,blocked_id:id});
      if (user?.id !== requestedUserId) return;
      if (error && error.code !== "23505") {
        say("Profilen kunne ikke blokeres.","error");
        return;
      }
      say("Profilen er blokeret.","success");
      await refresh();
    } catch {
      if (user?.id === requestedUserId) say("Profilen kunne ikke blokeres på grund af en forbindelsesfejl.","error");
    } finally {
      busy = false;
    }
  }

  function reportUser(id) {
    if (!user || busy || !reportDialog?.showModal) {
      say("Rapportering er ikke tilgængelig i denne browser.","error");
      return;
    }
    reportTarget = id;
    reportForm.reset();
    reportDialog.showModal();
  }

  reportCancel?.addEventListener("click", () => reportDialog.close());
  reportForm?.addEventListener("submit", async event => {
    event.preventDefault();
    if (!user || !reportTarget || busy || !reportForm.reportValidity()) return;
    const requestedUserId = user.id;
    const requestedTargetId = reportTarget;
    const details = reportDetails.value.trim();
    busy = true;
    try {
      const {error} = await client.from("reports").insert({
        reporter_id:requestedUserId,
        reported_user_id:requestedTargetId,
        category:reportCategory.value,
        details:details || null
      });
      if (user?.id !== requestedUserId) return;
      if (error) {
        say("Rapporten kunne ikke sendes.","error");
        return;
      }
      reportDialog.close();
      reportTarget = null;
      say("Tak. Din rapport er sendt til gennemgang.","success");
    } catch {
      if (user?.id === requestedUserId) say("Rapporten kunne ikke sendes på grund af en forbindelsesfejl.","error");
    } finally {
      busy = false;
    }
  });

  search?.addEventListener("input",scheduleProfileSearch);
  client?.auth.onAuthStateChange((_event,session) => {
    const nextUser = session?.user || null;
    if (user?.id !== nextUser?.id) {
      // A relationship room belongs to the account that opened it. Close it
      // immediately on logout/account switch so another session cannot inherit
      // the previous participant's private relationship details.
      roomOpenSequence++;
      openedRoomId = null;
      if (roomDialog?.open) roomDialog.close();
      editorSequence++;
      ++refreshSequence;
      ++discoverySequence;
      profiles = [];
      discoveryProfiles = [];
      matches = [];
      discoveryOpen = true;
      discoveryPanel?.classList.remove("hidden");
      searchSequence++;
      if (searchTimer) window.clearTimeout(searchTimer);
      liked = new Set();
      passed = new Set();
      reportTarget = null;
      profilesHost.replaceChildren();
      matchesHost.replaceChildren();
    }
    user = nextUser;
    window.setTimeout(() => { refresh(); setupProfileEditor(); },0);
  });
  refresh();

  const editorForm = document.getElementById("profileEditorForm");
  const editorStatus = document.getElementById("profileEditorStatus");
  const withdrawConsentBtn = document.getElementById("withdrawProfileConsentBtn");
  const editorSay = (message, kind = "") => {
    if (!editorStatus) return;
    editorStatus.textContent = message;
    editorStatus.className = "notice" + (kind ? " " + kind : "");
  };
  const profilePhotoInput = document.getElementById("profilePhotoInput");
  const profilePhotoPreview = document.getElementById("profilePhotoPreview");
  const removeProfilePhotoBtn = document.getElementById("removeProfilePhoto");
  let localProfilePhotoUrl = null;

  function renderLocalProfilePreview() {
    if (!profilePhotoPreview) return;
    profilePhotoPreview.replaceChildren();
    const card = node("article","own-profile-preview-card");
    const visual = node("div","own-profile-preview-visual");
    if (localProfilePhotoUrl) {
      const image = node("img","own-profile-preview-image");
      image.src = localProfilePhotoUrl;
      image.alt = "Dit valgte profilbillede – kun lokal forhåndsvisning";
      visual.append(image);
    } else {
      visual.append(node("div","own-profile-preview-placeholder","DIT BILLEDE"));
    }
    const identity = node("div","own-profile-preview-identity");
    const displayName = document.getElementById("profileDisplayName")?.value.trim();
    const handle = document.getElementById("profileHandle")?.value.trim();
    
    const city = document.getElementById("profileCity")?.value.trim();
    identity.append(node("h3","",displayName || "Dit visningsnavn"));
    identity.append(node("div","small",[
      handle ? "@" + handle : "@ditalias",
      city || ""
    ].filter(Boolean).join(" · ")));
    const bio = document.getElementById("profileBio")?.value.trim();
    if (bio) identity.append(node("p","",bio));
    card.append(visual,identity);
    profilePhotoPreview.append(card);
  }

  removeProfilePhotoBtn?.addEventListener("click",() => {
    if (!profilePhotoInput) return;
    profilePhotoInput.value = "";
    profilePhotoInput.dataset.currentPath = "";
    if (localProfilePhotoUrl) URL.revokeObjectURL(localProfilePhotoUrl);
    localProfilePhotoUrl = null;
    renderLocalProfilePreview();
    removeProfilePhotoBtn.disabled = true;
    editorSay("Profilbilledet fjernes, når du gemmer profilen.");
  });

  profilePhotoInput?.addEventListener("change",() => {
    const file = profilePhotoInput.files?.[0];
    if (!file) return;
    if (!["image/jpeg","image/png","image/webp"].includes(file.type)) {
      profilePhotoInput.value = "";
      editorSay("Vælg et billede i JPEG-, PNG- eller WebP-format.","error");
      return;
    }
    if (file.size > 5 * 1024 * 1024) {
      profilePhotoInput.value = "";
      editorSay("Billedet må højst være 5 MB.","error");
      return;
    }
    if (localProfilePhotoUrl) URL.revokeObjectURL(localProfilePhotoUrl);
    localProfilePhotoUrl = URL.createObjectURL(file);
    renderLocalProfilePreview();
    editorSay("Billedet er valgt og bliver gemt privat, når du gemmer profilen.");
  });
  ["profileDisplayName","profileHandle","profileCity","profileBio"].forEach(id => {
    document.getElementById(id)?.addEventListener("input",renderLocalProfilePreview);
    document.getElementById(id)?.addEventListener("change",renderLocalProfilePreview);
  });
  window.addEventListener("beforeunload",() => {
    if (localProfilePhotoUrl) URL.revokeObjectURL(localProfilePhotoUrl);
  });
  renderLocalProfilePreview();

  function currentPublicId() {
    const value = document.getElementById("profilePublicId")?.textContent?.trim();
    return value && /^DOM-[0-9A-F]{32}$/.test(value) ? value : null;
  }

  document.getElementById("copyProfilePublicId")?.addEventListener("click", async () => {
    const value = currentPublicId();
    if (!value) return;
    try {
      await navigator.clipboard.writeText(value);
      editorSay("Dit DOMINUS-ID er kopieret. Del det kun med personer, du ønsker skal kunne finde dig.", "success");
    } catch {
      editorSay("Kopiering er ikke tilgængelig her. Markér og kopiér dit DOMINUS-ID manuelt.", "error");
    }
  });

  document.getElementById("shareProfilePublicId")?.addEventListener("click", async () => {
    const value = currentPublicId();
    if (!value) return;
    const shareData = { title: "Mit DOMINUS-ID", text: "Du kan finde mig på DOMINUS via dette ID: " + value };
    try {
      if (navigator.share) await navigator.share(shareData);
      else {
        await navigator.clipboard.writeText(shareData.text);
        editorSay("Deling er ikke tilgængelig her. Dit DOMINUS-ID er kopieret, så du kan sende det privat.", "success");
      }
    } catch (error) {
      if (error?.name !== "AbortError") editorSay("ID'et kunne ikke deles fra denne enhed.", "error");
    }
  });

  async function setupProfileEditor() {
    if (!editorForm || !client) return;
    const request = ++editorSequence;
    try {
    const { data: sessionData,error: sessionError } = await client.auth.getSession();
    if (sessionError) throw sessionError;
    if (request !== editorSequence) return;
    const activeUser = sessionData.session?.user;
    if (!activeUser) {
      editorSay("Log ind for at oprette eller redigere din profil.");
      editorForm.querySelectorAll("input,select,textarea,button").forEach(control => control.disabled = true);
      return;
    }

    // Always check the user's own consent first. Withdrawal must remain available
    // even if age assurance later expires or the verification provider is offline.
    const { data: consentRows, error: consentError } = await client.from("profile_consents")
      .select("id,withdrawn_at,consent_text_version")
      .eq("user_id", activeUser.id)
      .eq("purpose", "sensitive_profile")
      .is("withdrawn_at", null)
      .order("granted_at", { ascending: false })
      .limit(1);
    if (request !== editorSequence || user?.id !== activeUser.id) return;
    if (consentError) {
      editorSay("Samtykkestatus kunne ikke kontrolleres. Profilændringer er derfor lukket.", "error");
      editorForm.querySelectorAll("input,select,textarea,button").forEach(control => control.disabled = true);
      return;
    }
    const activeConsent = consentRows?.[0] || null;

    if (activeConsent && !document.getElementById("withdrawProfileConsentBtn")) {
      const withdraw = document.createElement("button");
      withdraw.id = "withdrawProfileConsentBtn";
      withdraw.type = "button";
      withdraw.className = "secondary full";
      withdraw.textContent = "Træk samtykke tilbage og skjul profil";
      editorForm.after(withdraw);
      withdraw.addEventListener("click", withdrawProfileConsent);
    }

    const { data: ageAllowed, error: ageError } = await client.rpc("can_submit_profile_consent");
    if (request !== editorSequence || user?.id !== activeUser.id) return;
    if (ageError || ageAllowed !== true) {
      editorSay(activeConsent
        ? "Din 18+-erklæring er ikke længere aktiv. Profilændringer er låst, men du kan stadig trække dit samtykke tilbage nedenfor."
        : "Profiloprettelse er låst, indtil en 18+-bekræftelse er gennemført. Bekræft din fødselsdato og 18+-erklæring for at fortsætte.");
      editorForm.querySelectorAll("input,select,textarea,button").forEach(control => control.disabled = true);
      return;
    }

    editorForm.querySelectorAll("input,select,textarea,button").forEach(control => control.disabled = false);
    const { data: ownProfile, error: profileError } = await client.from("profiles")
      .select("handle,display_name,city,bio,is_visible,avatar_path")
      .eq("id", activeUser.id)
      .maybeSingle();
    if (request !== editorSequence || user?.id !== activeUser.id) return;
    if (profileError) {
      editorSay("Din profil kunne ikke indlæses. Profilændringer er lukket.", "error");
      editorForm.querySelectorAll("input,select,textarea,button").forEach(control => control.disabled = true);
      return;
    }
    const publicIdPanel = document.getElementById("profilePublicIdPanel");
    const publicIdValue = document.getElementById("profilePublicId");
    const { data: ownPublicId, error: ownPublicIdError } = await client.rpc("get_my_public_id");
    if (request !== editorSequence || user?.id !== activeUser.id) return;
    if (ownPublicId && !ownPublicIdError && publicIdPanel && publicIdValue) {
      publicIdValue.textContent = ownPublicId;
      publicIdPanel.classList.remove("hidden");
    } else if (publicIdPanel) {
      publicIdPanel.classList.add("hidden");
    }
    if (ownProfile && (ownPublicIdError || !ownPublicId)) {
      editorSay("Dit DOMINUS-ID kunne ikke hentes. Kontakt support, før du deler profilen.", "error");
    }
    if (ownProfile) {
      document.getElementById("profileHandle").value = ownProfile.handle || "";
      document.getElementById("profileDisplayName").value = ownProfile.display_name || "";
      document.getElementById("profileCity").value = ownProfile.city || "";
      document.getElementById("profileBio").value = ownProfile.bio || "";
      document.getElementById("profilePublish").checked = !!ownProfile.is_visible;
      profilePhotoInput.dataset.currentPath = ownProfile.avatar_path || "";
      if (removeProfilePhotoBtn) removeProfilePhotoBtn.disabled = !ownProfile.avatar_path;
      if (ownProfile.avatar_path) {
        const { data: signed } = await client.storage.from("profile-photos").createSignedUrl(ownProfile.avatar_path, 900);
        if (signed?.signedUrl && request === editorSequence) {
          profilePhotoPreview.replaceChildren();
          const image = node("img","own-profile-preview-image");
          image.src = signed.signedUrl;
          image.alt = "Dit gemte profilbillede";
          profilePhotoPreview.append(image);
        } else renderLocalProfilePreview();
      } else renderLocalProfilePreview();
    }
    document.getElementById("profileConsent").checked = !!activeConsent;
    document.getElementById("profileConsent").disabled = !!activeConsent;
    editorSay(activeConsent
      ? "18+-bekræftelsen er godkendt, og dit samtykke er aktivt. Du kan oprette eller redigere din profil."
      : "18+-bekræftelsen er godkendt. Læs og acceptér samtykket for at oprette din profil.");
    } catch {
      if (request !== editorSequence) return;
      editorSay("Profiloplysningerne kunne ikke indlæses på grund af en forbindelsesfejl. Profilændringer er lukket, indtil status kan kontrolleres.", "error");
      editorForm.querySelectorAll("input,select,textarea,button").forEach(control => control.disabled = true);
    }
  }

  async function withdrawProfileConsent() {
    const { data: sessionData, error: sessionError } = await client.auth.getSession();
    const activeUser = sessionData.session?.user;
    if (sessionError || !activeUser || user?.id !== activeUser.id) {
      editorSay("Log ind igen for at ændre samtykket.", "error");
      return;
    }
    if (!window.confirm("Træk dit samtykke tilbage? Din profil skjules, og offentlig adgang til den ophører.")) return;

    // Invalidate any profile save or discovery request already in flight.
    // The database also checks active consent before a profile can be viewed.
    const request = ++editorSequence;
    ++refreshSequence;
    ++discoverySequence;
    discoveryProfiles = [];
    profiles = [];
    matches = [];
    profilesHost.replaceChildren();
    matchesHost.replaceChildren();
    if (discoveryHost) discoveryHost.replaceChildren(node("div","card muted","Profilen skjules, mens samtykket trækkes tilbage."));
    if (saveProfileBtn) saveProfileBtn.disabled = true;
    const withdrawButton = document.getElementById("withdrawProfileConsentBtn");
    if (withdrawButton) withdrawButton.disabled = true;
    editorForm?.querySelectorAll("input,select,textarea,button").forEach(control => control.disabled = true);

    try {
      const { error: hideError } = await client.from("profiles")
        .update({ is_visible: false, avatar_path: null })
        .eq("id", activeUser.id);
      if (request !== editorSequence || user?.id !== activeUser.id) return;
      if (hideError) {
        editorSay("Profilen kunne ikke skjules. Samtykket er ikke ændret.", "error");
        return;
      }

      const { data: withdrawn, error } = await client.from("profile_consents")
        .update({ withdrawn_at: new Date().toISOString() })
        .eq("user_id", activeUser.id)
        .eq("purpose", "sensitive_profile")
        .is("withdrawn_at", null)
        .select("id")
        .maybeSingle();
      if (request !== editorSequence || user?.id !== activeUser.id) return;
      if (error || !withdrawn) {
        editorSay("Samtykket kunne ikke bekræftes trukket tilbage. Profilen er skjult, men kontrollér samtykkestatus.", "error");
        return;
      }

      const oldPhotoPath = profilePhotoInput?.dataset.currentPath;
      if (oldPhotoPath) {
        const { error: photoDeleteError } = await client.storage.from("profile-photos").remove([oldPhotoPath]);
        if (request !== editorSequence || user?.id !== activeUser.id) return;
        if (photoDeleteError) {
          editorSay("Samtykket er trukket tilbage, og profilen er skjult. Profilbilledet kunne ikke slettes automatisk; det er ikke offentligt tilgængeligt.", "error");
        }
      }
      if (profilePhotoInput) {
        profilePhotoInput.dataset.currentPath = "";
        profilePhotoInput.value = "";
      }
      if (localProfilePhotoUrl) URL.revokeObjectURL(localProfilePhotoUrl);
      localProfilePhotoUrl = null;
      if (removeProfilePhotoBtn) removeProfilePhotoBtn.disabled = true;
      if (request === editorSequence && user?.id === activeUser.id) {
        document.getElementById("withdrawProfileConsentBtn")?.remove();
        await setupProfileEditor();
        if (user?.id === activeUser.id) {
          await refresh();
          if (user?.id === activeUser.id) editorSay("Samtykket er trukket tilbage, profilen er skjult, og profilbilledet er fjernet fra profilen.", "success");
        }
      }
    } catch {
      if (request === editorSequence && user?.id === activeUser.id) {
        editorSay("Samtykket kunne ikke opdateres på grund af en forbindelsesfejl. Kontrollér profilens synlighed.", "error");
      }
    } finally {
      if (request === editorSequence && user?.id === activeUser.id) {
        if (saveProfileBtn) saveProfileBtn.disabled = false;
        const currentWithdrawButton = document.getElementById("withdrawProfileConsentBtn");
        if (currentWithdrawButton) currentWithdrawButton.disabled = false;
      }
    }
  }

  editorForm?.addEventListener("submit", async event => {
    event.preventDefault();
    if (!editorForm.reportValidity() || !saveProfileBtn || saveProfileBtn.disabled) return;
    const request = ++editorSequence;
    saveProfileBtn.disabled = true;
    try {
      const { data: sessionData,error: sessionError } = await client.auth.getSession();
      const activeUser = sessionData.session?.user;
      if (sessionError || !activeUser || user?.id !== activeUser.id) {
        editorSay("Log ind igen for at fortsætte.", "error");
        return;
      }
      const { data: ageAllowed, error: ageError } = await client.rpc("can_submit_profile_consent");
      if (request !== editorSequence || user?.id !== activeUser.id) return;
      if (ageError || ageAllowed !== true) {
        editorSay("18+-bekræftelse mangler. Profilen blev ikke gemt.", "error");
        return;
      }

      const consentBox = document.getElementById("profileConsent");
      const { data: currentConsents, error: currentConsentError } = await client.from("profile_consents")
        .select("id")
        .eq("user_id", activeUser.id)
        .eq("purpose", "sensitive_profile")
        .is("withdrawn_at", null)
        .limit(1);
      if (request !== editorSequence || user?.id !== activeUser.id) return;
      if (currentConsentError) {
        editorSay("Samtykkestatus kunne ikke kontrolleres.", "error");
        return;
      }
      if (!currentConsents?.length) {
        if (!consentBox.checked) {
          editorSay("Du skal give samtykke, før profilen kan oprettes.", "error");
          return;
        }
        const { error: consentInsertError } = await client.from("profile_consents").insert({
          user_id: activeUser.id,
          purpose: "sensitive_profile",
          consent_text_version: "dominus-profile-consent-2026-12-v1"
        });
        if (request !== editorSequence || user?.id !== activeUser.id) return;
        if (consentInsertError) {
          editorSay("Samtykket kunne ikke registreres. Profilen blev ikke gemt.", "error");
          return;
        }
      }

      const { data: publishAllowed, error: publishError } = await client.rpc("can_publish_own_profile");
      if (request !== editorSequence || user?.id !== activeUser.id) return;
      const wantsPublic = document.getElementById("profilePublish").checked;
      if (wantsPublic && (publishError || publishAllowed !== true)) {
        editorSay("Offentlig synlighed kræver en aktiv 18+-bekræftelse og dit særskilte samtykke.", "error");
        return;
      }

      const payload = {
        handle: document.getElementById("profileHandle").value.trim(),
        display_name: document.getElementById("profileDisplayName").value.trim(),
        city: document.getElementById("profileCity").value.trim() || null,
        bio: document.getElementById("profileBio").value.trim() || null,
        is_visible: wantsPublic,
        avatar_path: profilePhotoInput.dataset.currentPath || null
      };
      let uploadedPhotoPath = null;
      const cleanupUploadedPhoto = async () => {
        if (!uploadedPhotoPath || user?.id !== activeUser.id) return;
        try {
          await client.storage.from("profile-photos").remove([uploadedPhotoPath]);
        } catch {
          // A failed cleanup must not replace the original profile-save result.
        }
      };
      const photoFile = profilePhotoInput.files?.[0];
      if (photoFile) {
        const extension = photoFile.type === "image/png" ? "png" : photoFile.type === "image/webp" ? "webp" : "jpg";
        uploadedPhotoPath = activeUser.id + "/" + crypto.randomUUID() + "." + extension;
        const { error: uploadError } = await client.storage.from("profile-photos").upload(uploadedPhotoPath, photoFile, {
          contentType: photoFile.type,
          cacheControl: "3600",
          upsert: false
        });
        if (request !== editorSequence || user?.id !== activeUser.id) {
          await cleanupUploadedPhoto();
          return;
        }
        if (uploadError) {
          editorSay("Profilbilledet kunne ikke uploades. Profilen blev ikke ændret.", "error");
          return;
        }
        payload.avatar_path = uploadedPhotoPath;
      }
      const { data: existing, error: lookupError } = await client.from("profiles")
        .select("id,avatar_path")
        .eq("id", activeUser.id)
        .maybeSingle();
      if (request !== editorSequence || user?.id !== activeUser.id) {
        await cleanupUploadedPhoto();
        return;
      }
      if (lookupError) {
        await cleanupUploadedPhoto();
        editorSay("Din profil kunne ikke kontrolleres. Ingen ændringer blev gemt.", "error");
        return;
      }
      const result = existing
        ? await client.from("profiles").update(payload).eq("id", activeUser.id)
        : await client.from("profiles").insert({ ...payload, id: activeUser.id });
      if (request !== editorSequence || user?.id !== activeUser.id) {
        await cleanupUploadedPhoto();
        return;
      }
      if (result.error) {
        await cleanupUploadedPhoto();
        const message = result.error.code === "23505"
          ? "Aliaset er allerede i brug. Vælg et andet."
          : "Profilen kunne ikke gemmes. Kontrollér felterne og prøv igen.";
        editorSay(message, "error");
        return;
      }
      const oldPhotoPath = existing?.avatar_path || profilePhotoInput.dataset.currentPath || null;
      if (uploadedPhotoPath && oldPhotoPath && oldPhotoPath !== uploadedPhotoPath) {
        await client.storage.from("profile-photos").remove([oldPhotoPath]);
      }
      profilePhotoInput.dataset.currentPath = payload.avatar_path || "";
      if (removeProfilePhotoBtn) removeProfilePhotoBtn.disabled = !payload.avatar_path;
      profilePhotoInput.value = "";
      if (localProfilePhotoUrl) URL.revokeObjectURL(localProfilePhotoUrl);
      localProfilePhotoUrl = null;
      const { data: savedIdentity, error: identityError } = await client.rpc("get_my_public_id");
      if (request !== editorSequence || user?.id !== activeUser.id) return;
      if (identityError || !savedIdentity) {
        editorSay("Profilen er gemt, men dit DOMINUS-ID kunne ikke hentes. Genindlæs profilen.", "error");
        return;
      }
      const publicIdPanel = document.getElementById("profilePublicIdPanel");
      const publicIdValue = document.getElementById("profilePublicId");
      if (publicIdValue) publicIdValue.textContent = savedIdentity;
      publicIdPanel?.classList.remove("hidden");
      window.dispatchEvent(new CustomEvent("dominus:online-preference-changed"));
      editorSay(wantsPublic
        ? "Profilen er gemt og synlig. Dit DOMINUS-ID kan nu deles privat."
        : "Profilen er gemt privat og vises ikke i offentlig Connect-opdagelse. Personer, du deler dit DOMINUS-ID med, kan stadig finde dig, så længe dit samtykke er aktivt.", "success");
      await refresh();
    } catch {
      if (request === editorSequence && user) editorSay("Profilen kunne ikke gemmes på grund af en forbindelsesfejl. Prøv igen.", "error");
    } finally {
      if (request === editorSequence) saveProfileBtn.disabled = false;
    }
  });

  // Signup records the age declaration after the initial SIGNED_IN event.
  // Re-run the editor and CONNECT eligibility checks when that declaration lands.
  window.addEventListener("dominus:age-declaration-updated",()=>{
    setupProfileEditor();
    refresh();
  });
  setupProfileEditor();
})();

// CI syntax validation: this module uses DOM text nodes only for untrusted profile data.
