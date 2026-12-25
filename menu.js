/* Ortak üst menü: her sayfada <header class="top"> hemen ardından yüklenir. Yeni sayfa eklemek için aşağıdaki listelere satır ekleyin. */
(function(){
const PAGES=[
  ['index.html','Rehber','Rehber: nereden başlamalı?'],
  ['software-architecture-flow.html','Software','Software Architecture'],
  ['network-architecture-flow.html','Network','Network Architecture'],
  ['storage-entities-flow.html','Disk → ASM','Physical disk → ASM disk'],
  ['storage-tiers-flow.html','PMEM / Flash','PMEM, Flash, Disk ve RDMA'],
  ['smart-scan-flow.html','Smart Scan','Smart Scan ve Storage Index'],
  ['iorm.html','IORM','IORM: kısa notlar'],
  ['bulk-data-loading.html','Veri Yükleme','Toplu veri yükleme'],
  ['backup-recovery.html','Backup','Backup ve recovery'],
  ['egitim-scriptleri.html','Scriptler','Eğitimde çalıştırılan scriptler'],
  ['Oracle%20Exadata%20donan%C4%B1m%20ve%20yaz%C4%B1l%C4%B1m%20s%C3%BCr%C3%BCmleri.pdf','Sürümler (PDF)','Donanım ve yazılım sürümleri (PDF)']];
const FILES=[
  ['Komutlar (text)',[
    ['storage-entities-commands.txt','Disk katmanları'],
    ['storage-tiers-commands.txt','PMEM, Flash, Disk'],
    ['smart-scan-commands.txt','Smart Scan'],
    ['iorm-commands.txt','IORM'],
    ['bulk-data-loading-commands.txt','Veri yükleme'],
    ['backup-recovery-commands.txt','Backup ve recovery'],
    ['egitim-scriptleri.txt','Eğitimde çalıştırılan scriptler']]],
  ['Rapor script\'leri (SQL)',[
    ['smart-scan-report.sql','Smart Scan raporu',1],
    ['smart-scan-report-awr.sql','Smart Scan raporu (AWR)',1]]]];
/* Sayfanın sağ üstündeki linkler: o konunun scriptleri. Scriptler sayfasındaki bölüm id'lerine gider. */
const S='egitim-scriptleri.html#',T='Bu konunun scriptleri →',K=['#k1','Komutlar ↓'];
const TOPIC={
  'software-architecture-flow.html':[[S+'smart-scan',T]],
  'storage-entities-flow.html':[[S+'asm',T]],
  'storage-tiers-flow.html':[[S+'flash',T]],
  'smart-scan-flow.html':[[S+'smart-scan',T]],
  'iorm.html':[K,[S+'exacc-iorm',T]],
  'bulk-data-loading.html':[K,[S+'external-table',T]],
  'backup-recovery.html':[K]};
const header=document.querySelector('header.top');if(!header)return;
const here=location.pathname.split('/').pop()||'index.html';
const css=document.createElement('style');
css.textContent=`
header.top>span{display:none}
.menu{display:flex;align-items:center;gap:2px;flex:none;font:600 14px/1 Inter,Arial,sans-serif}
.menu a,.menu button{color:#C9D3E3;text-decoration:none;white-space:nowrap}
.menu>a,.menu>button{display:flex;align-items:center;height:36px;padding:0 8px;border-radius:8px}
.menu>button{border:0;background:transparent;font:inherit;cursor:pointer}
.menu a:hover,.menu button:hover,.menu button[aria-expanded=true]{background:rgba(255,255,255,.12);color:#FFF}
.menu a[aria-current]{color:#FFC94D;background:rgba(255,255,255,.08)}
.menu a:focus-visible,.menu button:focus-visible{outline:3px solid #E09A00;outline-offset:1px}
.menu .panel{position:absolute;right:max(2vw,10px);top:52px;width:290px;max-width:calc(100vw - 20px);max-height:calc(100vh - 64px);overflow:auto;padding:8px;border-radius:12px;background:#14213D;border:1px solid rgba(255,255,255,.22);box-shadow:0 14px 34px rgba(0,0,0,.35)}
.menu .panel[hidden]{display:none}
.menu .panel h2{margin:10px 10px 4px;font:700 12px/1.3 Inter,Arial,sans-serif;color:#E09A00}
.menu .panel a{display:block;padding:11px 10px;border-radius:8px;white-space:normal}
.menu .pages,.menu .mini{display:none}
.topic{position:absolute;right:max(2vw,10px);top:63px;z-index:4;display:flex;flex-direction:column;align-items:flex-end;gap:6px;font:600 13px/1 Inter,Arial,sans-serif}
.topic a{display:flex;align-items:center;height:32px;padding:0 12px;border-radius:16px;background:#FFFDF7;border:1px solid #B9770E;color:#7A4A00;text-decoration:none;white-space:nowrap}
.topic a:hover{background:#E09A00;color:#14213D}
.topic a:focus-visible{outline:3px solid #14213D;outline-offset:1px}
@media(max-width:1230px){.topic.notes{position:static;flex-direction:row;justify-content:flex-end;padding:10px max(2vw,10px) 0}}
@media(max-height:480px){.topic:not(.notes){display:none}}
@media(max-width:1260px){.menu>a,.menu .full{display:none}.menu .pages{display:block}.menu .mini{display:inline}}`;
document.head.appendChild(css);
const cur=h=>h===here?' aria-current="page"':'';
const nav=document.createElement('nav');nav.className='menu';nav.setAttribute('aria-label','Sayfalar');
nav.innerHTML=PAGES.map(p=>`<a href="${p[0]}" title="${p[2]}"${cur(p[0])}>${p[1]}</a>`).join('')
  +'<button type="button" aria-expanded="false" aria-controls="menu-panel"><span class="full">Dosyalar ▾</span><span class="mini">Menü ▾</span></button>'
  +'<div class="panel" id="menu-panel" hidden><div class="pages"><h2>Sayfalar</h2>'+PAGES.map(p=>`<a href="${p[0]}"${cur(p[0])}>${p[2]}</a>`).join('')+'</div>'
  +FILES.map(g=>`<h2>${g[0]}</h2>`+g[1].map(f=>`<a href="${f[0]}"${f[2]?' download':''}>${f[1]}</a>`).join('')).join('')+'</div>';
header.appendChild(nav);
if(TOPIC[here]){
  const t=document.createElement('nav');t.className='topic'+(here.includes('-flow')?'':' notes');t.setAttribute('aria-label','Bu konunun scriptleri');
  t.innerHTML=TOPIC[here].map(l=>`<a href="${l[0]}">${l[1]}</a>`).join('');
  t.addEventListener('keydown',e=>e.stopPropagation());
  header.after(t)}
const btn=nav.querySelector('button'),panel=nav.querySelector('.panel');
const open=v=>{panel.hidden=!v;btn.setAttribute('aria-expanded',v)};
btn.onclick=()=>open(panel.hidden);
document.addEventListener('click',e=>{if(!panel.hidden&&!nav.contains(e.target)){open(false);e.stopPropagation()}},true);
/* menüdeyken Space / ok tuşları akışı ilerletmesin */
nav.addEventListener('keydown',e=>{e.stopPropagation();if(e.key==='Escape'&&!panel.hidden){open(false);btn.focus()}});
})();
