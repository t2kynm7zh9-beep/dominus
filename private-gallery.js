(() => {
  const client = window.dominusSupabase;
  const status = document.getElementById("privateGalleryStatus");
  const selector = document.getElementById("privateGalleryRelationship");
  const fileInput = document.getElementById("privateGalleryFile");
  const captionInput = document.getElementById("privateGalleryCaption");
  const uploadButton = document.getElementById("privateGalleryUploadBtn");
  const itemsHost = document.getElementById("privateGalleryItems");
  const sharingHost = document.getElementById("privateGallerySharing");
  if (!status || !selector || !itemsHost) return;
  let user = null, relationships = [], profiles = new Map(), sequence = 0, refreshSequence = 0, busy = false, imageUrls = [];
  const say = (message, kind="") => { status.textContent=message; status.className="notice"+(kind?" "+kind:""); };
  const el = (tag, cls, value) => { const node=document.createElement(tag); if(cls) node.className=cls; if(value!==undefined) node.textContent=value; return node; };
  const clearItems = () => { imageUrls.forEach(url=>URL.revokeObjectURL(url)); imageUrls=[]; itemsHost.replaceChildren(); };
  const clearSharing = () => sharingHost?.replaceChildren();
  async function renderSharingControls(expectedRefresh=refreshSequence) {
    if(!sharingHost||!user)return;
    const sharingUserId=user.id;
    const sharingRelationships=[...relationships];
    sharingHost.replaceChildren();
    const heading=el("strong","","Deling i dine relationer"); sharingHost.append(heading);
    for(const [index,rel] of sharingRelationships.entries()) {
      const mine=(rel.initiator_id===user.id?rel.initiator_relation_role:rel.invitee_relation_role)||"undefined";
      const other=(rel.initiator_id===user.id?rel.invitee_relation_role:rel.initiator_relation_role)||"undefined";
      if(!["dominant","undefined"].includes(mine))continue;
      const {data,error}=await client.from("relationship_gallery_permissions").select("enabled")
        .eq("relationship_id",rel.id).eq("owner_id",sharingUserId).maybeSingle();
      if(expectedRefresh!==refreshSequence||user?.id!==sharingUserId||!sharingHost.isConnected)return;
      if(error){say("Delingsindstillingerne kunne ikke indlæses.","error");continue;}
      const enabled=data?data.enabled===true:(["sub","slave"].includes(mine)&&["dominant","undefined"].includes(other));
      const partnerId=rel.initiator_id===sharingUserId?rel.invitee_id:rel.initiator_id;
      const partner=profiles.get(partnerId);
      const partnerName=partner?.display_name||partner?.handle||("relation "+(index+1));
      const label=el("label","relationship-online-setting");
      const toggle=document.createElement("input");toggle.type="checkbox";toggle.checked=enabled;toggle.setAttribute("aria-label","Del mit galleri med "+partnerName);
      label.append(toggle,el("span","","Del mit galleri med "+partnerName));
      sharingHost.append(label);
      toggle.addEventListener("change",async()=>{
        const value=toggle.checked,requestedUserId=user?.id;toggle.disabled=true;
        const {data:result,error}=await client.rpc("set_relationship_gallery_access",{p_relationship_id:rel.id,p_enabled:value});
        if(user?.id!==requestedUserId||requestedUserId!==sharingUserId)return;
        if(error||result!==true){toggle.checked=!value;say("Delingsindstillingen kunne ikke ændres.","error");}
        else say(value?"Galleriet deles i denne relation.":"Deling er trukket tilbage i denne relation.","success");
        toggle.disabled=false;
      });
    }
  }
  const extFor = type => type==="image/png"?"png":type==="image/webp"?"webp":"jpg";
  async function currentUser() {
    const {data,error}=await client.auth.getSession();
    if(error) throw error;
    return data.session?.user || null;
  }
  async function loadRelationships(expectedRefresh=refreshSequence) {
    const requestedUserId=user?.id;
    const {data,error}=await client.from("relationships")
      .select("id,initiator_id,invitee_id,initiator_relation_role,invitee_relation_role,status")
      .eq("status","active").or("initiator_id.eq."+user.id+",invitee_id.eq."+user.id);
    if(error) throw error;
    if(expectedRefresh!==refreshSequence||user?.id!==requestedUserId)return;
    relationships=data||[];
    const otherIds=[...new Set(relationships.map(rel=>rel.initiator_id===user.id?rel.invitee_id:rel.initiator_id))];
    if(otherIds.length){
      const people=await client.from("profiles").select("id,handle,display_name").in("id",otherIds);
      if(expectedRefresh!==refreshSequence||user?.id!==requestedUserId)return;
      profiles=new Map((people.error?[]:(people.data||[])).map(person=>[person.id,person]));
    }else profiles=new Map();
    selector.replaceChildren(new Option("Mit eget galleri",""));
    relationships.forEach((rel,index)=>{
      const other=rel.initiator_id===user.id?rel.invitee_id:rel.initiator_id;
      const person=profiles.get(other);
      const name=person?.display_name||person?.handle||("Relation "+(index+1));
      selector.add(new Option(name+" · privat galleri",rel.id));
      selector.options[selector.options.length-1].dataset.owner=other;
    });
    await renderSharingControls(expectedRefresh);
  }
  async function render() {
    const seq=++sequence; clearItems();
    if(!user) { say("Log ind for at bruge dit private galleri."); uploadButton.disabled=true; return; }
    const selected=selector.value;
    const relation=relationships.find(item=>item.id===selected);
    const owner=relation?(relation.initiator_id===user.id?relation.invitee_id:relation.initiator_id):user.id;
    const own=!relation;
    document.getElementById("privateGalleryUpload").classList.toggle("hidden",!own);
    if(own) uploadButton.disabled=busy;
    say(own?"Dit galleri er privat. Du kan tilføje og slette dine egne billeder.":"Indlæser billeder, som er delt med dig i denne relation…");
    const {data,error}=await client.from("private_gallery_items")
      .select("id,owner_id,object_path,caption,content_type,created_at")
      .eq("owner_id",owner).order("created_at",{ascending:false}).limit(100);
    if(seq!==sequence)return;
    if(error) { say("Galleriet kunne ikke indlæses. Kontrollér relationens adgang, og prøv igen.","error"); return; }
    const rows=data||[];
    if(!rows.length) { say(own?"Dit galleri er endnu tomt.":"Der er ingen billeder tilgængelige i dette galleri."); return; }
    say(rows.length+" billede(r) i "+(own?"dit private galleri.":"relationens delte galleri."));
    for(const item of rows) {
      if(seq!==sequence)return;
      const {data:blob,error:downloadError}=await client.storage.from("private-galleries").download(item.object_path);
      if(seq!==sequence)return;
      if(downloadError||!blob) continue;
      const card=el("article","private-gallery-item");
      const image=document.createElement("img"); image.alt=item.caption||"Privat galleribillede"; image.loading="lazy"; image.src=URL.createObjectURL(blob); imageUrls.push(image.src);
      card.append(image);
      if(item.caption) card.append(el("p","small",item.caption));
      if(own) {
        const remove=el("button","secondary","Slet billede"); remove.type="button";
        remove.addEventListener("click",()=>removeItem(item,remove));
        card.append(remove);
      }
      itemsHost.append(card);
    }
  }
  async function removeItem(item,button) {
    if(!confirm("Vil du slette billedet permanent fra dit galleri?"))return;
    button.disabled=true;
    const {error:storageError}=await client.storage.from("private-galleries").remove([item.object_path]);
    if(storageError) { say("Billedfilen kunne ikke slettes. Metadata er bevaret, så du kan prøve igen.","error"); button.disabled=false; return; }
    const {error:rowError}=await client.from("private_gallery_items").delete().eq("id",item.id).eq("owner_id",user.id);
    if(rowError) { say("Billedfilen er slettet, men registreringen kunne ikke fjernes. Genindlæs og prøv igen.","error"); button.disabled=false; return; }
    render();
  }
  async function upload() {
    if(busy||!user)return;
    const file=fileInput.files?.[0];
    if(!file)return say("Vælg først et billede.","error");
    if(!["image/jpeg","image/png","image/webp"].includes(file.type))return say("Brug JPG, PNG eller WebP.","error");
    if(file.size>10*1024*1024)return say("Billedet må højst fylde 10 MB.","error");
    busy=true; uploadButton.disabled=true; say("Uploader sikkert til dit private galleri…");
    const id=crypto.randomUUID(), path=user.id+"/"+id+"."+extFor(file.type);
    const {error:rowError}=await client.from("private_gallery_items").insert({
      id,owner_id:user.id,object_path:path,caption:captionInput.value.trim(),
      content_type:file.type,byte_size:file.size
    });
    if(rowError) { say("Billedet kunne ikke klargøres. Kontrollér 18+-bekræftelsen.","error"); busy=false;uploadButton.disabled=false;return; }
    const {error:uploadError}=await client.storage.from("private-galleries").upload(path,file,{contentType:file.type,upsert:false});
    if(uploadError) {
      await client.from("private_gallery_items").delete().eq("id",id).eq("owner_id",user.id);
      say("Upload mislykkedes. Ingen offentlig billedadresse blev oprettet.","error");
    } else {
      fileInput.value="";captionInput.value="";say("Billedet er gemt i dit private galleri.","success");
    }
    busy=false;uploadButton.disabled=false;render();
  }
  async function refresh() {
    const refreshId=++refreshSequence;
    try {
      const sessionUser=await currentUser();
      if(refreshId!==refreshSequence)return;
      user=sessionUser;
      if(!user){relationships=[];profiles=new Map();selector.replaceChildren(new Option("Mit eget galleri",""));clearSharing();await render();return;}
      const requestedUserId=user.id;
      const {data:age,error:ageError}=await client.rpc("can_submit_profile_consent");
      if(refreshId!==refreshSequence||user?.id!==requestedUserId)return;
      if(ageError||age!==true){relationships=[];profiles=new Map();selector.replaceChildren(new Option("Mit eget galleri",""));clearSharing();say("Bekræft 18+ for at bruge dit private galleri.");uploadButton.disabled=true;clearItems();return;}
      await loadRelationships(refreshId);
      if(refreshId!==refreshSequence||user?.id!==requestedUserId)return;
      await render();
    } catch {
      if(refreshId===refreshSequence)say("Galleriet kunne ikke forbindes. Prøv at genindlæse siden.","error");
    }
  }
  selector.addEventListener("change",render);
  uploadButton.addEventListener("click",upload);
  window.addEventListener("dominus:auth-state-changed",refresh);
  window.addEventListener("dominus:age-declaration-updated",refresh);
  if(client) refresh(); else say("Supabase-forbindelsen mangler.","error");
})();