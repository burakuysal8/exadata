/* Akış sayfalarındaki terminal paneline Kopyala düğmesi koyar. Komutları yorumlarıyla kopyalar: prompt, satır numarası ve çıktı alınmaz.
   Kullanım: const kopya=termKopyala(stage,()=>ST[cur].term); her adım çizildiğinde kopya() */
function termKopyala(stage,satirlar){
const css=document.createElement('style');
css.textContent=`
.term-kopya{position:absolute;right:2.7%;top:8.75%;width:5.2%;height:2.4%;padding:0;border:1px solid #51607A;border-radius:6px;background:#1C2A45;color:#F7F6F2;font:600 calc(min(100vw,(100vh - 56px)*1860/1260)*.0078)/1 Inter,Arial,sans-serif;cursor:pointer}
.term-kopya:hover{background:#2B3C5E}
.term-kopya:focus-visible{outline:3px solid #E09A00;outline-offset:1px}
.term-kopya[hidden]{display:none}`;
document.head.appendChild(css);
const b=document.createElement('button');b.type='button';b.className='term-kopya';b.title='Bu adımdaki komutları kopyala';
stage.appendChild(b);
function komutlar(){
  const l=satirlar(),out=[];let cell=false;
  if(!l.some(x=>x[0]==='p'))return '';
  l.forEach(([k,s],i)=>{
    if(k==='p'){cell=s.startsWith('CellCLI> ');out.push(s.replace(/^(CellCLI> |SQL> |\$ )/,''))}
    /* CellCLI komutu tek satırda çalışır, devam satırları birleştirilir */
    else if(k==='c')out[out.length-1]+=cell?' '+s.trim():'\n'+s.replace(/^ {1,2}\d+ {2}/,'')
    /* yorum, ait olduğu komutun diline göre: shell'de # */
    else if(k==='k'){const p=l.slice(i).find(x=>x[0]==='p')||l.slice(0,i).reverse().find(x=>x[0]==='p');out.push(p[1].startsWith('$ ')?s.replace(/^--/,'#'):s)}
    else if(k==='b'&&out.length&&out[out.length-1])out.push('')});
  return out.join('\n').trim()}
let z;
b.onclick=async e=>{e.stopPropagation();let y='Kopyalandı';
  try{await navigator.clipboard.writeText(komutlar())}catch(x){y='Kopyalanamadı'}
  b.textContent=y;clearTimeout(z);z=setTimeout(()=>b.textContent='Kopyala',1600)};
/* düğmedeyken Space akışı ilerletmesin */
b.addEventListener('keydown',e=>{if(e.key===' ')e.stopPropagation()});
return()=>{clearTimeout(z);b.textContent='Kopyala';b.hidden=!komutlar()}}
