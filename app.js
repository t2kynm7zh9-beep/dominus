const profiles=[]; // Real profiles stay hidden until age assurance and consent are live.
let liked=new Set();
function toast(s){const t=document.getElementById('toast');t.textContent=s;t.style.display='block';setTimeout(()=>t.style.display='none',2200)}
function showTab(id){document.querySelectorAll('.view').forEach(x=>x.classList.toggle('hidden',x.id!==id));document.querySelectorAll('#tabs button').forEach(x=>x.classList.toggle('active',x.dataset.tab===id))}
document.querySelectorAll('#tabs button').forEach(b=>b.onclick=()=>showTab(b.dataset.tab));
function renderProfiles(){
 const host=document.getElementById('profiles');
 if(!host) return;
 host.innerHTML='<div class="card muted">Der er endnu ingen offentlige profiler. Profilvisning åbner først, når aldersverifikation og samtykke er implementeret.</div>';
}
function like(){toast('Likes åbner, når sikker profilvisning er klar.')}
renderProfiles();
document.getElementById('premiumBtn')?.addEventListener('click',()=>toast('Premium-køb er ikke aktiveret i denne prototype'));document.getElementById('giftBtn')?.addEventListener('click',()=>document.getElementById('giftArea').innerHTML='<div class="notice">Gave: 12 måneders Premium til 299 kr. Modtageren aktiverer selv gaven. Betaling er ikke tilsluttet i denne demo.</div><button class="secondary full" onclick="toast(\'Gaveflow demonstreret\')">Fortsæt (demo)</button>');
