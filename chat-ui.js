(() => {
  const client = window.dominusSupabase;
  const statusHost = document.getElementById("chatStatus");
  const conversationsHost = document.getElementById("chatConversations");
  const threadHost = document.getElementById("chatThread");
  const invitesHost = document.getElementById("chatMatchInvites");
  if (!statusHost || !invitesHost || !conversationsHost || !threadHost || !client) return;

  let user = null;
  let matches = [];
  let conversations = [];
  let selectedId = null;
  let busy = false;
  let channel = null;
  let loading = false;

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
  const personName = id => {
    const m = matches.find(x => x.match_user_id === id);
    return m ? (m.display_name || m.handle || "DOMINUS-medlem") : "DOMINUS-medlem";
  };
  const dateLabel = value => {
    try { return new Date(value).toLocaleString("da-DK",{dateStyle:"short",timeStyle:"short"}); }
    catch (_) { return ""; }
  };

  function stopRealtime() {
    if (channel) client.removeChannel(channel);
    channel = null;
  }

  function startRealtime() {
    if (!user || channel) return;
    channel = client.channel("dominus-chat-" + user.id)
      .on("postgres_changes",{event:"*",schema:"public",table:"chat_conversations"},() => refresh())
      .on("postgres_changes",{event:"INSERT",schema:"public",table:"chat_messages"},payload => {
        if (payload.new && payload.new.conversation_id === selectedId) loadThread(selectedId);
      })
      .subscribe();
  }

  async function refresh() {
    if (loading) return;
    loading = true;
    const {data: sessionData,error: sessionError} = await client.auth.getSession();
    if (sessionError) {
      say("Chat-login kunne ikke kontrolleres.",true);
      loading = false;
      return;
    }
    user = sessionData.session?.user || null;
    if (!user) {
      stopRealtime();
      matches = [];
      conversations = [];
      selectedId = null;
      invitesHost.replaceChildren();
      conversationsHost.replaceChildren();
      threadHost.replaceChildren();
      say("Log ind for at bruge chat. Chat kræver gensidigt match og særskilt accept.");
      loading = false;
      return;
    }

    const [matchResult,conversationResult] = await Promise.all([
      client.from("matches").select("match_user_id,handle,display_name,role,city,bio").order("matched_at",{ascending:false}).limit(100),
      client.from("chat_conversations").select("id,requester_id,recipient_id,status,created_at,responded_at,closed_at").order("created_at",{ascending:false}).limit(100)
    ]);
    if (matchResult.error || conversationResult.error) {
      say("Chat kunne ikke indlæses. Kontrollér aldersverifikation, samtykke og databaseopsætning.",true);
      conversationsHost.replaceChildren();
      threadHost.replaceChildren();
      loading = false;
      return;
    }
    matches = matchResult.data || [];
    conversations = conversationResult.data || [];
    if (selectedId && !conversations.some(c => c.id === selectedId && c.status === "active")) selectedId = null;
    startRealtime();
    renderMatches();
    renderConversations();
    if (selectedId) await loadThread(selectedId);
    else renderEmptyThread();
    say("Chat er klar. En invitation åbner først samtalen, når modtageren accepterer.");
    loading = false;
  }

  function renderMatches() {
    invitesHost.replaceChildren();
    if (!matches.length) {
      invitesHost.append(el("div","card muted","Dine gensidige matches vises her, når I begge har vist interesse."));
      return;
    }
    for (const match of matches) {
      const card = el("article","card chat-invite-card");
      card.append(el("h3","",match.display_name || match.handle || "DOMINUS-medlem"));
      card.append(el("div","small muted","@" + (match.handle || "medlem") + (match.role ? " · " + match.role : "") + (match.city ? " · " + match.city : "")));
      const existing = conversations.find(c =>
        pair(c) === [user.id,match.match_user_id].sort().join(":") &&
        ["pending","active"].includes(c.status)
      );
      if (!existing) {
        card.append(button("Invitér til chat","",() => invite(match.match_user_id)));
      } else {
        card.append(el("p","small muted",existing.status === "active" ? "I har allerede en åben samtale." :
          existing.requester_id === user.id ? "Din invitation afventer svar." : "Du har en invitation, der afventer dit svar."));
      }
      invitesHost.append(card);
    }
  }

  function renderConversations() {
    conversationsHost.replaceChildren();
    if (!conversations.length) {
      conversationsHost.append(el("div","card muted","Ingen chatinvitationer eller samtaler endnu. Start en chat fra et gensidigt match."));
      return;
    }
    for (const c of conversations) {
      const card = el("article","card chat-conversation");
      const name = personName(otherId(c));
      const state = c.status === "active" ? "Aktiv samtale" :
        c.status === "pending" ? (c.recipient_id === user.id ? "Afventer dit svar" : "Invitation sendt") :
        c.status === "declined" ? "Invitation afslået" : "Samtale lukket";
      card.append(el("h3","",name));
      card.append(el("div","small muted",state + " · " + dateLabel(c.created_at)));
      const actions = el("div","chat-actions");
      if (c.status === "pending" && c.recipient_id === user.id) {
        actions.append(button("Acceptér invitation", "", () => updateConversation(c.id,"active")));
        actions.append(button("Afslå","secondary",() => updateConversation(c.id,"declined")));
      } else if (c.status === "pending" && c.requester_id === user.id) {
        actions.append(button("Træk invitation tilbage","secondary",() => updateConversation(c.id,"closed")));
      } else if (c.status === "active") {
        actions.append(button(selectedId === c.id ? "Samtale åben" : "Åbn chat","",() => { selectedId = c.id; loadThread(c.id); renderConversations(); }));
        actions.append(button("Luk samtale","secondary",() => updateConversation(c.id,"closed")));
      }
      if (actions.childNodes.length) card.append(actions);
      conversationsHost.append(card);
    }
  }

  function renderEmptyThread() {
    threadHost.replaceChildren();
    threadHost.append(el("div","card muted","Vælg en aktiv samtale for at læse og sende beskeder."));
  }

  async function invite(targetId) {
    if (!user || busy) return;
    busy = true;
    const {error} = await client.from("chat_conversations").insert({requester_id:user.id,recipient_id:targetId});
    busy = false;
    if (error) {
      say(error.code === "23505" ? "Der findes allerede en åben invitation eller samtale." : "Invitationen kunne ikke sendes. Kontrollér match, alder og samtykke.",true);
      return;
    }
    say("Chatinvitation sendt. Samtalen åbnes først, når den anden accepterer.");
    await refresh();
  }

  async function updateConversation(id, status) {
    if (!user || busy) return;
    busy = true;
    const {error} = await client.from("chat_conversations").update({status}).eq("id",id);
    busy = false;
    if (error) {
      say("Handlingen kunne ikke gennemføres. Kontrollér, om samtalen stadig er tilgængelig.",true);
      return;
    }
    if (status !== "active" && selectedId === id) selectedId = null;
    await refresh();
  }

  async function loadThread(id) {
    const c = conversations.find(x => x.id === id && x.status === "active");
    if (!c || !user) {
      renderEmptyThread();
      return;
    }
    const {data,error} = await client.from("chat_messages").select("id,sender_id,body,created_at").eq("conversation_id",id).order("created_at",{ascending:true}).limit(200);
    threadHost.replaceChildren();
    const card = el("section","card chat-thread");
    card.append(el("h3","", "Chat med " + personName(otherId(c))));
    if (error) {
      card.append(el("p","muted","Beskederne kunne ikke indlæses. Adgangen kan være ændret."));
      threadHost.append(card);
      return;
    }
    const list = el("div","chat-message-list");
    for (const message of data || []) {
      const item = el("article","chat-message" + (message.sender_id === user.id ? " own" : ""));
      item.append(el("div","",message.body));
      item.append(el("div","small muted",(message.sender_id === user.id ? "Dig" : personName(message.sender_id)) + " · " + dateLabel(message.created_at)));
      list.append(item);
    }
    if (!data?.length) list.append(el("p","muted","Samtalen er åbnet. Send den første besked."));
    card.append(list);
    const form = el("form","chat-thread-form");
    const input = el("textarea");
    input.maxLength = 3000;
    input.required = true;
    input.rows = 3;
    input.placeholder = "Skriv en besked…";
    input.setAttribute("aria-label","Skriv en besked");
    const submit = el("button","","Send besked");
    submit.type = "submit";
    form.append(input,submit);
    form.addEventListener("submit",async event => {
      event.preventDefault();
      const body = input.value.trim();
      if (!body || busy) return;
      busy = true;
      submit.disabled = true;
      const {error:sendError} = await client.from("chat_messages").insert({conversation_id:id,sender_id:user.id,body});
      busy = false;
      submit.disabled = false;
      if (sendError) {
        say("Beskeden kunne ikke sendes. Samtalen kan være lukket eller adgangsbetingelserne ændret.",true);
        return;
      }
      input.value = "";
      await loadThread(id);
    });
    card.append(form);
    threadHost.append(card);
    list.scrollTop = list.scrollHeight;
  }

  client.auth.onAuthStateChange((_event,session) => {
    user = session?.user || null;
    if (!user) {
      stopRealtime();
      selectedId = null;
      conversations = [];
      matches = [];
      invitesHost.replaceChildren();
      conversationsHost.replaceChildren();
      threadHost.replaceChildren();
    }
    window.setTimeout(() => refresh(),0);
  });
  refresh();
})();