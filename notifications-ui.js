(() => {
  const client=window.dominusSupabase;
  const host=document.getElementById("notificationList");
  const status=document.getElementById("notificationStatus");
  const badge=document.getElementById("notificationBadge");
  const markAllButton=document.getElementById("markAllNotificationsRead");
  if(!client||!host||!status||!badge||!markAllButton)return;

  let user=null, rows=[], channel=null, loading=false, queued=false, filter="all", sequence=0, navigationSequence=0;
  const el=(tag,cls,value)=>{
    const node=document.createElement(tag);
    if(cls)node.className=cls;
    if(value!==undefined)node.textContent=value;
    return node;
  };
  const button=(label,cls,fn)=>{
    const node=el("button",cls,label);
    node.type="button";
    node.addEventListener("click",fn);
    return node;
  };
  const dateLabel=value=>{
    try{return new Date(value).toLocaleString("da-DK",{dateStyle:"medium",timeStyle:"short"});}
    catch{return "";}
  };
  const say=(message,isError=false)=>{
    status.textContent=message;
    status.className="notice"+(isError?" error":"");
  };
  function updateBadge(){
    const unread=rows.filter(row=>!row.read_at).length;
    badge.textContent=unread>99?"99+":String(unread);
    badge.classList.toggle("hidden",unread===0);
    badge.setAttribute("aria-label",unread+" ulæste notifikationer");
    markAllButton.disabled=unread===0;
  }
  function render(){
    host.replaceChildren();
    updateBadge();
    const visible=rows.filter(row=>filter==="all"||!row.read_at);
    if(!visible.length){
      host.append(el("div","card muted",filter==="unread"
        ?"Du har ingen ulæste notifikationer."
        :"Her vises nye Connect-anmodninger, rolleforslag, regelsæt og Roulette-opgaver."));
      return;
    }
    for(const row of visible){
      const card=el("article","card notification-item "+(row.read_at?"read":"unread"));
      card.append(el("span","notification-marker"));
      const content=el("div","notification-content");
      content.append(el("h3","",row.title));
      content.append(el("p","small muted",row.body));
      content.append(el("div","notification-meta small muted",dateLabel(row.created_at)+(row.read_at?" · Læst":" · Ulæst")));
      const actions=el("div","notification-actions");
      actions.append(button("Åbn","",()=>openNotification(row)));
      if(!row.read_at)actions.append(button("Markér som læst","secondary",()=>markRead(row.id)));
      content.append(actions);
      card.append(content);
      host.append(card);
    }
  }
  async function load(){
    if(loading){queued=true;return;}
    loading=true;
    const current=++sequence;
    try{
      const {data:sessionData,error:sessionError}=await client.auth.getSession();
      if(current!==sequence)return;
      if(sessionError)throw sessionError;
      const nextUser=sessionData.session?.user||null;
      if(user?.id!==nextUser?.id){
        if(channel)client.removeChannel(channel);
        channel=null;
        rows=[];
      }
      user=nextUser;
      if(!user){
        rows=[];
        render();
        say("Log ind for at se dine notifikationer.");
        return;
      }
      const {data,error}=await client.from("notifications")
        .select("id,recipient_id,relationship_id,conversation_id,event_type,title,body,target_tab,created_at,read_at")
        .eq("recipient_id",user.id)
        .order("created_at",{ascending:false})
        .limit(100);
      if(current!==sequence||user?.id!==nextUser.id)return;
      if(error)throw error;
      rows=data||[];
      render();
      say(rows.length?rows.filter(x=>!x.read_at).length+" ulæste · Seneste 100 hændelser vises.":"Du har ingen notifikationer endnu.");
      startRealtime();
    }catch{
      if(current!==sequence)return;
      rows=[];
      render();
      say("Notifikationer kunne ikke indlæses. Prøv igen, når forbindelsen er genoprettet.",true);
    }finally{
      loading=false;
      if(queued){queued=false;window.setTimeout(load,0);}
    }
  }
  function startRealtime(){
    if(!user||channel)return;
    channel=client.channel("dominus-notifications-"+user.id)
      .on("postgres_changes",{
        event:"*",schema:"public",table:"notifications",filter:"recipient_id=eq."+user.id
      },()=>load())
      .subscribe();
  }
  async function markRead(id){
    if(!user)return;
    const requestedUserId=user.id;
    const row=rows.find(item=>item.id===id);
    if(!row||row.read_at)return;
    try{
      const {error}=await client.from("notifications")
        .update({read_at:new Date().toISOString()})
        .eq("id",id).eq("recipient_id",requestedUserId);
      if(user?.id!==requestedUserId)return;
      if(error){say("Notifikationen kunne ikke markeres som læst.",true);return;}
      await load();
    }catch{
      if(user?.id===requestedUserId)say("Notifikationen kunne ikke markeres som læst på grund af en forbindelsesfejl.",true);
    }
  }
  async function openNotification(row){
    if(!user)return;
    const requestedUserId=user.id;
    const requestId=++navigationSequence;
    await markRead(row.id);
    if(user?.id!==requestedUserId || requestId!==navigationSequence)return;
    if(row.target_tab==="dynamic"&&row.relationship_id){
      window.dominusShowTab?.("dynamic");
      window.dispatchEvent(new CustomEvent("dominus:open-relationship",{detail:{relationshipId:row.relationship_id}}));
      return;
    }
    window.dominusShowTab?.("connect");
    if(row.conversation_id&&row.relationship_id){
      // chat-ui.js is loaded before notifications-ui.js. Open the conversation
      // directly; an arbitrary delay can race with tab rendering on slow devices.
      if(typeof window.dominusOpenChatConversation==="function"){
        await window.dominusOpenChatConversation(row.conversation_id,row.relationship_id);
      }else{
        say("Chatten er endnu ikke klar. Åbn samtalen fra CONNECT.",true);
      }
    }
  }
  markAllButton.addEventListener("click",async()=>{
    if(!user||!rows.some(row=>!row.read_at))return;
    const requestedUserId=user.id;
    markAllButton.disabled=true;
    try{
      const {error}=await client.from("notifications")
        .update({read_at:new Date().toISOString()})
        .eq("recipient_id",requestedUserId).is("read_at",null);
      if(user?.id!==requestedUserId)return;
      if(error){say("Notifikationerne kunne ikke markeres som læst.",true);return;}
      await load();
    }catch{
      if(user?.id===requestedUserId)say("Notifikationerne kunne ikke markeres som læst på grund af en forbindelsesfejl.",true);
    }finally{
      if(user?.id===requestedUserId)markAllButton.disabled=false;
    }
  });
  document.querySelectorAll("[data-notification-filter]").forEach(control=>{
    control.addEventListener("click",()=>{
      filter=control.dataset.notificationFilter==="unread"?"unread":"all";
      document.querySelectorAll("[data-notification-filter]").forEach(item=>item.classList.toggle("active",item===control));
      render();
    });
  });
  document.getElementById("tab-notifications")?.addEventListener("click",load);
  client.auth.onAuthStateChange((_event,session)=>{
    const nextUser=session?.user||null;
    if(user?.id!==nextUser?.id){
      sequence++;
      navigationSequence++;
      if(channel)client.removeChannel(channel);
      channel=null;
      rows=[];
      user=nextUser;
      render();
    }
    window.setTimeout(load,0);
  });
  load();
})();
