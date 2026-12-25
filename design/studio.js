const $=s=>document.querySelector(s)
const en=location.hash==='#en', t=(fr,english)=>en?english:fr
document.documentElement.lang=en?'en':'fr'
const paths={
 down:'M6 9l6 6 6-6',plus:'M4 12h16M12 4v16',close:'M6 6l12 12M6 18 18 6',
 calendar:'M5 5h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V7q0-2 2-2ZM8 3v4m8-4v4M3 10h18m-13 5h3',
 lists:'M3 5h2m4 0h12M3 12h2m4 0h12M3 19h2m4 0h9',
 play:'M7 5l12 7-12 7Z',pause:'M8 5v14M16 5v14',
 adjust:'M3 7h3m5 0h10M3 17h10m5 0h3M6 7a2.5 2.5 0 1 1 5 0 2.5 2.5 0 0 1-5 0M13 17a2.5 2.5 0 1 1 5 0 2.5 2.5 0 0 1-5 0',
 clock:'M12 3a9 9 0 1 1 0 18 9 9 0 1 1 0-18M12 7v5l3 2',
 check:'M5 12l5 5L20 6',back:'M9 5l-6 6 6 6M4 11h10q7 0 7 8',
 spirit:'M13 2C14 7 21 9 21 14A9 8 0 0 1 3 14Q3 8 13 2ZM9 13v2m6-2v2',
 arrow:'M4 12h16m-6-6 6 6-6 6'
}
const icon=k=>'<svg aria-hidden="true" viewBox="0 0 24 24"><path d="'+paths[k]+'"/></svg>'
function action(el,label,html,fn){
 el.ariaLabel=label;el.title=label;el.innerHTML=html;el.onclick=fn
 return el
}
const btn=(label,html,fn)=>{
 const b=document.createElement('button')
 b.type='button'
 return action(b,label,html,fn)
}
const time=m=>String(Math.floor(m/60)).padStart(2,'0')+':'+String(m%60).padStart(2,'0')
const task=(start,len,fr,english,done=false)=>({start,len,name:t(fr,english),done})
let items=[
 task(540,30,'Passer à la poste','Go to the post office',true),
 task(615,45,'Finaliser la maquette','Finish the mockup'),
 task(675,30,'Point avec Léa','Meet with Léa'),
 task(750,60,'Déjeuner en ville','Lunch in town'),
 task(840,45,'Préparer le voyage','Plan the trip'),
 task(null,15,'Récupérer le colis','Pick up the parcel'),
 task(null,10,'Arroser les plantes','Water the plants')]
const now=640
let elapsed=0,previousTime=Date.now()
let cursor=now,day=0,page=0,compact=false,all=false,backup,timer,paused=false
const range=$('#graph input'),sheet=$('dialog')
const names=[t('Jour','Day'),t('Listes','Lists'),t('Esprit','Spirit')]
const days=t('Lundi Mardi Mercredi Jeudi Vendredi Samedi Dimanche','Monday Tuesday Wednesday Thursday Friday Saturday Sunday').split(' ')
const stamp=()=>days[day+3]+' '+(24+day)
const today=()=>items.filter(x=>(x.day||0)===day)
const sorted=()=>today().filter(x=>x.start!==null&&!x.done).sort((a,b)=>a.start-b.start)
const current=()=>sorted().find(x=>x.start<=cursor&&x.start+x.len>cursor)
const next=()=>sorted().find(x=>x.start>cursor)
function mutate(fn){
 backup={items:structuredClone(items),day,page,cursor,paused}
 fn();render()
 $('#undo').hidden=false
 clearTimeout(timer);timer=setTimeout(()=>$('#undo').hidden=true,5500)
}
action($('#undo'),t('Annuler','Undo'),icon('back')+t('Annuler','Undo'),()=>{
 ;({items,day,page,cursor,paused}=backup)
 $('#undo').hidden=true;render()
})
$('#theme').textContent=t('Sombre','Dark')
$('#theme').onclick=()=>{$('#theme').textContent=document.body.classList.toggle('dark')?t('Clair','Light'):t('Sombre','Dark')}
$('#lang').textContent=t('EN','FR')
$('#lang').onclick=()=>{location.hash=en?'fr':'en';location.reload()}
$('#zoom').onclick=()=>{$('#zoom').textContent=document.body.classList.toggle('large')?'100 %':'200 %'}
action($('#view'),t('Densité','Density'),icon('adjust'),()=>{
 compact=!compact;document.body.classList.toggle('compact',compact);$('#view').ariaPressed=String(compact)
})
$('#date').onclick=()=>{$('#week').hidden=!$('#week').hidden}
function draw(){
 const schedule=sorted()
 let lines=''
 // Each scheduled block contributes a crest; width reflects duration.
 for(let layer=0;layer<43;layer++){
  const z=layer/42
  let d=''
  for(let px=-2;px<=392;px+=2){
   const minute=540+px/390*360
   let y=111-13*z
   for(const event of schedule){
    const center=event.start+event.len*(.35+.3*z)
    const spread=event.len*(.29+.17*z)
    const height=event===current()?83:Math.min(72,28+event.len*.58)
    y-=height*(.45+.55*Math.cos(z*2.15-.95))*Math.exp(-(((minute-center)/spread)**2))
   }
   y+=6*Math.sin(px/38+z*4)
   d+=(px===-2?'M':'L')+px+' '+y.toFixed(1)
  }
  lines+='<path d="'+d+'" stroke-opacity="'+(.26+.6*(1-z))+'"/>'
 }
 $('#waves').innerHTML=lines
}
$('#ruler').innerHTML=Array.from({length:73},(_,i)=>'<path d="M'+i*390/72+' 135v-'+(i%12?4:9)+'"/>').join('')
$('#axis').innerHTML=Array.from({length:7},(_,i)=>'<span>'+String(9+i).padStart(2,'0')+'</span>').join('')
range.ariaLabel=t('Explorer de 9 h à 15 h','Explore 9 am to 3 pm')
function focus(){
 const active=current(),upcoming=next(),live=cursor===now&&day===0
 range.value=cursor;range.ariaValueText=time(cursor)+' '+(active?.name||t('Libre','Free'))
 const position=(cursor-540)/360
 $('#marker').style.left='calc('+position*100+'% - '+position*1.5+'px)'
 $('#marker b').style.transform='translateX(-'+Math.min(100,Math.max(0,50+(position-.5)*100))+'%)'
 $('#marker b').textContent=time(cursor)
 $('#kicker').textContent=live?(paused?t('En pause','Paused'):t('Maintenant','Now')):t('Aperçu','Preview')
 $('h1').textContent=active?.name||t('Temps libre','Free time')
 const detail=$('#detail');detail.replaceChildren()
 if(active){
  const left=Math.max(0,(active.start+active.len-cursor)*60-(live?Math.floor(elapsed/1000):0))
  detail.append(live?Math.ceil(left/60)+t(' min restantes',' min left'):(active.start+active.len-cursor)+' min')
 }
 if(upcoming)detail.append((active?'  ·  ':'')+t('Puis ','Next ')+time(upcoming.start)+'  '+upcoming.name)
 if(!active&&!upcoming)detail.textContent=t('Rien d’autre de prévu','Nothing else planned')
 if(!live)action($('#play'),t('Maintenant','Now'),icon('back'),()=>{day=0;cursor=now;render()})
 else if(active)action($('#play'),paused?t('Reprendre','Resume'):'Pause',icon(paused?'play':'pause'),()=>{paused=!paused;focus()})
 else action($('#play'),t('Ajouter','Add'),icon('plus'),()=>compose())
 $('#play').classList.toggle('paused',paused&&live)
}
range.oninput=()=>{
 const old=current();cursor=Number(range.value);focus()
 if(old!==current()){
  draw()
  document.querySelectorAll('.row').forEach(row=>row.classList.toggle('active',row.item===current()))
 }
}
function go(i){
 page=i;cursor=now;$('#scroll').scrollTop=0;$('#week').hidden=true;render()
}
for(const i of [1,2,0])$('nav').append(btn(names[i],icon(['calendar','lists','spirit'][i]),()=>go(i)))
function render(){
 document.body.dataset.page=page
 Array.from($('nav').children).forEach((el,i)=>el.ariaCurrent=[1,2,0][i]===page?'page':'false')
 $('#date').innerHTML=stamp()+icon('down')
 $('#week').replaceChildren(...days.map((d,i)=>{
  const b=btn(d+' '+(21+i),'<small>'+d[0]+'</small>'+(21+i),()=>{day=i-3;go(0)})
  b.ariaPressed=String(i===day+3);return b
 }))
 const rows=$('#rows');rows.replaceChildren()
 $('#hero').hidden=page!==0
 $('#filter').hidden=page!==0
 if(page===2){
  $('#sub h2').textContent=t('On commence par quoi ?','Where do we start?')
  const note=document.createElement('p');note.textContent=t('Aperçu local · assistant IA déconnecté','Local preview · AI assistant offline')
  rows.append(note,btn(t('Garder une idée','Save an idea'),t('Garder une idée','Save an idea')+icon('arrow'),()=>compose()))
  return
 }
 if(page===0){draw();focus()}
 $('#sub h2').textContent=page===1?t('Sans horaire','Anytime'):t('Mon planning','Schedule')
 $('#filter').textContent=all?t('À venir','Upcoming'):t('Tout voir','Show all')
 $('#filter').onclick=()=>{all=!all;render()}
 const entries=today().filter(x=>page===1?x.start===null:all||!x.done).sort((a,b)=>(a.start??1500)-(b.start??1500))
 let group=''
 for(const x of entries){
  const g=x.start===null?t('Sans horaire','Anytime'):x.start<720?t('Matin','Morning'):x.start<1080?t('Après-midi','Afternoon'):t('Soir','Evening')
  if(page===0&&group!==g){
   const h=document.createElement('h3');h.textContent=g;rows.append(h);group=g
  }
  const row=document.createElement('div')
  row.item=x
  row.className='row'+(x.done?' done':'')+(x===current()?' active':'')
  const change=()=>compose(x)
  const hour=btn(t('Planifier ','Schedule ')+x.name,x.start===null?icon('clock'):time(x.start),change)
  const title=btn(x.name,'',change);title.textContent=x.name
  const length=document.createElement('small');length.textContent=x.len+' min'
  const check=btn((x.done?t('Rouvrir ','Reopen '):t('Terminer ','Finish '))+x.name,x.done?icon('check'):'',()=>mutate(()=>{x.done=!x.done;paused=false}))
  check.ariaPressed=String(x.done)
  row.append(hour,title,length,check);rows.append(row)
 }
 if(!entries.length){
  const p=document.createElement('p');p.textContent=t('Rien de prévu ici.','Nothing planned here.');rows.append(p)
 }
}
function compose(item){
 let at=item?.start??null,len=item?.len??15
 const field=$('#name'),choices=$('#choices')
 field.value=item?.name||''
 field.placeholder=t('Nom de la tâche','Task name');field.ariaLabel=field.placeholder
 $('form h2').textContent=item?t('Modifier','Edit'):t('Nouvelle tâche','New task')
 $('#submit').textContent=item?t('Enregistrer','Save'):t('Ajouter','Add')
 $('#error').textContent='';choices.hidden=true
 function chips(){
  $('#when').innerHTML=icon('clock')+(at===null?t('Sans horaire','Anytime'):time(at))
  $('#duration').textContent=len+' min'
 }
 $('#when').onclick=()=>{
  choices.hidden=false
  const input=document.createElement('input');input.type='time';input.value=time(at??now);input.ariaLabel=t('Heure','Time')
  input.oninput=()=>{if(input.value){const [h,m]=input.value.split(':').map(Number);at=h*60+m;chips()}}
  choices.replaceChildren(input,btn(t('Sans horaire','Anytime'),t('Sans horaire','Anytime'),()=>{at=null;chips();choices.hidden=true}),btn('OK','OK',()=>{input.oninput();choices.hidden=true}))
 }
 $('#duration').onclick=()=>{
  choices.hidden=false
  choices.replaceChildren(...[5,10,15,30,45,60].map(n=>btn(n+' min',n+' min',()=>{len=n;chips();choices.hidden=true})))
 }
 $('form').onsubmit=e=>{
  e.preventDefault()
  const name=field.value.trim()
  if(!name){field.focus();return}
  if(at!==null&&at+len>1440){$('#error').textContent=t('Choisis une heure plus tôt.','Choose an earlier time.');return}
  sheet.close()
  mutate(()=>{
   const values={name,len,start:at,day}
   if(item)Object.assign(item,values);else items.push({...values,done:false})
   if(page===2||page===1&&at!==null)page=at===null?1:0
   paused=false
  })
  const titles=Array.from(document.querySelectorAll('.row button:nth-child(2)'))
  titles.findLast(el=>el.textContent===name)?.scrollIntoView({block:'nearest'})
 }
 chips();sheet.showModal();field.focus()
}
action($('#close'),t('Fermer','Close'),icon('close'),()=>sheet.close())
action($('#new'),t('Ajouter','Add'),icon('plus'),()=>compose())
render()
setInterval(()=>{
 const stamp=Date.now()
 if(!paused)elapsed+=stamp-previousTime
 previousTime=stamp
 if(page===0&&cursor===now&&day===0&&current()&&!paused)focus()
},1000)
