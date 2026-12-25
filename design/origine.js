(()=>{
const $=q=>document.querySelector(q),en=location.hash==='#en',t=(a,b)=>en?b:a
document.documentElement.lang=en?'en':'fr'
const labels=[t('Quand tu veux','Anytime'),t('Matin','Morning'),t('Après-midi','Afternoon'),t('Soir','Evening')]
const days=t('Lundi Mardi Mercredi Jeudi Vendredi Samedi Dimanche','Monday Tuesday Wednesday Thursday Friday Saturday Sunday').split(' ')
const modes=[t('Jour','Day'),t('Semaine','Week'),t('Mois','Month')]
const now=Date.now(),motion=matchMedia('(prefers-reduced-motion: reduce)')
let day=24,mode=0,backup,reaction=0,delay=false,timeout,pausedAt=null
let items=[
 [0,'plant',t('Arroser les plantes','Water the plants'),0],
 [1,'cup',t('Petit déjeuner','Breakfast'),15,true],
 [1,'gift',t('Emballer les cadeaux','Wrap the gifts'),20],
 [1,'tel',t('Appeler Mamie','Call Grandma'),10],
 [2,'bag',t('Passer au marché','Go to the market'),30],
 [2,'shoe',t('Faire une promenade','Go for a walk'),25],
 [3,'pot',t('Préparer le dîner','Make dinner'),45]
].map(([period,icon,title,min,done=false],id)=>({period,icon,title,min,done,id,day:24}))
let end=now+742000,next=now+1500000
const folded=new Set(),form=$('form'),dialog=$('dialog')
const button=(text,fn,html)=>{
 const b=document.createElement('button');b.type='button';b.ariaLabel=text;b.title=text
 if(html)b.innerHTML=html;else b.textContent=text
 b.onclick=fn;return b
}
const node=(tag,text)=>{const a=document.createElement(tag);a.textContent=text;return a}
const weekday=d=>(new Date(2026,11,d,12).getDay()+6)%7
const title=d=>days[weekday(d)]+' '+d
const open=(heading,...controls)=>{
 form.replaceChildren(node('h2',heading),...controls,button(t('Fermer','Close'),()=>dialog.close()))
 if(!dialog.open)dialog.showModal()
}
const active=()=>items.find(x=>x.id===2&&!x.done&&x.day===24&&x.period===1)
const after=()=>items.find(x=>x.id===3&&!x.done&&x.day===24&&x.period===1)
const other=()=>items.find(x=>!x.done&&x.day===24&&x.period>=2)
const left=()=>Math.max(0,Math.ceil((end-(pausedAt??Date.now()))/1000))
function mutate(fn){
 backup=structuredClone({items,end,next,pausedAt})
 fn();render()
 $('#toast').hidden=false;clearTimeout(timeout);timeout=setTimeout(()=>$('#toast').hidden=true,5500)
}
$('#undo').textContent=t('Annuler','Undo')
$('#undo').onclick=()=>{
 ;({items,end,next,pausedAt}=backup)
 reaction=0;$('#toast').hidden=true;render()
}
$('#lang').textContent=t('EN','FR')
$('#lang').onclick=()=>{location.hash=en?'fr':'en';location.reload()}
$('#theme').textContent=t('Sombre','Dark')
$('#theme').onclick=()=>{$('#theme').textContent=document.body.classList.toggle('dark')?t('Clair','Light'):t('Sombre','Dark');paint(true)}
$('#large').onclick=()=>{$('#large').textContent=document.body.classList.toggle('large')?'100 %':'200 %'}
$('#demo').textContent=t('Démo','Demo')
$('#demo').onclick=()=>{
 day=24;mode=0;folded.delete(1)
 const task=items.find(x=>x.id===2)
 mutate(()=>{task.day=24;task.period=1;task.done=!task.done;reaction=performance.now();pausedAt=null})
 $('article').scrollTop=0
}
function edit(period,item){
 const field=node('input','');field.value=item?.title||'';field.placeholder=t('Nom de la tâche','Task name');field.ariaLabel=field.placeholder;field.maxLength=200;field.required=true
 const select=node('select','');select.ariaLabel=t('Moment','Period')
 labels.forEach((s,i)=>select.append(new Option(s,i,false,i===period)))
 const duration=node('input','');duration.type='number';duration.min=1;duration.max=600;duration.value=item?.min||15;duration.required=true;duration.ariaLabel=t('Minutes','Minutes')
 const label=node('label',t('Durée en minutes','Minutes'));label.append(duration)
 const save=button(item?t('Enregistrer','Save'):t('Ajouter','Add'));save.type='submit';save.className='save'
 open(item?t('Modifier','Edit'):t('Nouvelle tâche','New task'),field,select,label,save)
 form.onsubmit=e=>{
  e.preventDefault();const text=field.value.trim();if(!text)return field.focus()
  dialog.close()
  mutate(()=>{
   const values={period:+select.value,title:text,min:+select.value?+duration.value:0}
   if(item){if(item===active())end+=(values.min-item.min)*60000;Object.assign(item,values)}
   else items.push({...values,id:items.length,day,icon:'note',done:false})
   folded.delete(values.period)
  })
 }
 field.focus()
}
function ring(p,group){
 const size=group.length
 let marks=''
 group.forEach((_,i)=>{
  marks+='<circle cx="12.5" cy="12.5" r="11.25" fill="none" stroke="'+(i<group.filter(x=>x.done).length?'var(--a)':'var(--line)')+'" stroke-width="2" pathLength="100" stroke-dasharray="'+Math.max(.5,100/size-3)+' 100" stroke-dashoffset="'+(-i*100/size)+'"/>'
 })
 return '<span class="ring"><svg width="25" height="25" aria-hidden="true">'+marks+'</svg>'+pic(['any','am','pm','so'][p],14)+'</span>'
}
function row(item){
 const el=node('div','');el.className='row'+(item.done?' done':'')+(item===active()?' current':'')
 el.innerHTML=pic(item.icon,19)
 const text=node('span',item.title)
 text.tabIndex=0;text.role='button';text.ariaLabel=t('Modifier ','Edit ')+item.title
 let hold
 const cancel=()=>clearTimeout(hold)
 text.oncontextmenu=e=>{e.preventDefault();cancel();edit(item.period,item)}
 text.onpointerdown=e=>{if(e.button===0)hold=setTimeout(()=>edit(item.period,item),500)}
 text.onpointerup=text.onpointercancel=text.onpointerleave=cancel
 text.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();edit(item.period,item)}}
 const done=button(item.title,()=>mutate(()=>{
  item.done=!item.done
  if(item.done)reaction=performance.now()
  if(item.id===2)pausedAt=null
 }),item.done?ic('ok',14):' ')
 done.ariaPressed=String(item.done)
 el.append(text,node('small',item.min?item.min+' min':''),done)
 return el
}
function selectDay(d){day=d;mode=0;render();$('article').scrollTop=0}
function render(){
 $('h1').textContent=mode?t('Décembre 2026','December 2026'):title(day)
 $('nav').replaceChildren(...modes.map((m,i)=>{
  const b=button(m,()=>{mode=i;render();$('article').scrollTop=0});b.ariaPressed=String(i===mode);return b
 }))
 const week=day-weekday(day)
 const strip=$('#days');strip.hidden=mode!==0;strip.replaceChildren()
 const list=$('#moments');list.replaceChildren()
 for(let d=Math.max(1,week);d<=Math.min(31,week+6);d++){
  const b=button(title(d),()=>selectDay(d),'<small>'+(d===24?t('Auj.','Today'):title(d)[0])+'</small>'+d)
  if(d===24)b.ariaCurrent='date'
  if(items.some(x=>x.day===d))b.style.setProperty('--dot','var(--a)')
  b.ariaPressed=String(d===day);strip.append(b)
 }
 const show=day===24&&mode===0
 $('#gauge').hidden=!show;$('#delay').hidden=!show
 $('#delay').replaceChildren(...(delay?[10,30,60].map(n=>button('+'+n+' min',()=>{delay=false;mutate(()=>{next+=n*60000})})):
 [button(t('Décaler la suite','Shift later tasks'),()=>{delay=true;render()})]))
 if(mode){
  for(let d=mode===2?1:Math.max(1,week);d<=Math.min(31,mode===2?31:week+6);d++){
   const section=node('section','');section.append(button(title(d),()=>selectDay(d)))
   items.filter(x=>x.day===d).forEach(x=>section.append(row(x)))
   list.append(section)
  }
 }else labels.forEach((name,p)=>{
  const tasks=items.filter(x=>x.day===day&&x.period===p)
  const section=node('section',''),h=node('div','');h.className='heading'
  const toggle=button(name,()=>{folded.has(p)?folded.delete(p):folded.add(p);render()},ring(p,tasks)+name+ic(folded.has(p)?'r':'cv',13))
  toggle.ariaExpanded=String(!folded.has(p))
  h.append(toggle,button(t('Ajouter · ','Add · ')+name,()=>edit(p),ic('plus',18)))
  section.append(h)
  if(!folded.has(p)){
   tasks.forEach(item=>section.append(row(item)))
   if(!tasks.length){const empty=node('p',t('Rien de prévu','Nothing planned'));empty.className='empty';section.append(empty)}
  }
  list.append(section)
 })
 words();paint(true)
}
function words(){
 const task=active(),sec=left(),rest=Math.max(0,Math.ceil((next-Date.now())/60000)),up=after()||other()
 const text=task?Math.floor(sec/60)+':'+String(sec%60).padStart(2,'0'):
  after()&&rest?rest+t(' min à toi',' min for you'):t('Un moment à toi','A moment for you')
 const shifted=after()&&next>now+1500000?Math.round((next-now-1500000)/60000):0
 const subtitle=up?t('Puis, ','Next, ')+up.title+(shifted?' (+'+shifted+' min)':''):t('Rien d’autre de prévu','Nothing else planned')
 $('#gauge').classList.toggle('free',!task)
 $('#gauge strong').textContent=text
 const label=$('#gauge small')
 if(task)label.replaceChildren(node('b',task.title),node('span',subtitle))
 else label.textContent=subtitle
 $('#gauge').style.setProperty('--reach',Math.min(100,task?sec/(task.min*60)*100:rest/45*100)+'%')
 const full=$('form output');if(full)full.textContent=text
}
function timeView(){
 const task=active(),canvas=node('canvas','')
 const controls=node('div','');controls.className='options'
 if(task)controls.append(button(pausedAt?t('Reprendre','Resume'):'Pause',()=>{
  if(pausedAt){end+=Date.now()-pausedAt;pausedAt=null}else pausedAt=Date.now()
  timeView()
 }),button('+10 min',()=>{mutate(()=>{task.min+=10;end+=600000;next=Math.max(next,end)});timeView()}),
 button(t('Terminer','Finish'),()=>{dialog.close();mutate(()=>{task.done=true;pausedAt=null;reaction=performance.now()})}))
 open(task?.title||t('Temps libre','Free time'),canvas,node('output',''),controls)
 words();paint(true)
}
$('#gauge').onclick=timeView
$('#today').innerHTML='<span>24</span>';$('#today').ariaLabel=t('Aujourd’hui','Today');$('#today').onclick=()=>selectDay(24)
$('#lists').innerHTML=ic('list',21);$('#lists').ariaLabel=t('Listes','Lists')
$('#lists').onclick=()=>open(t('Quand tu veux','Anytime'),...items.filter(x=>x.period===0).map(x=>node('div',x.title)),button(t('Ajouter','Add'),()=>edit(0)))
$('#spirit').ariaLabel=t('Mon esprit','My spirit')
$('#spirit').onclick=()=>{
 const c=node('canvas','');c.className='friend';c.width=272;c.height=340
 open(t('Mon esprit','My spirit'),c,button(t('Changer de couleur','Change colour'),()=>{SP.c=(SP.c+1)%6;spA();paint(true)}))
 paint(true)
}
$('#more').innerHTML=ic('more',22);$('#more').ariaLabel=t('Apparence','Appearance');$('#more').onclick=()=>$('#spirit').click()
let last=-Infinity
function paint(force=false){
 const stamp=performance.now(),still=motion.matches
 if(!force&&(stamp-last<80||still||document.hidden))return
 last=stamp
 const time=still?0:stamp/1000,task=active(),dark=document.body.classList.contains('dark')
 const happy=reaction&&stamp-reaction<1100&&!still
 const mini=$('#spirit canvas')
 const ctx=mini.getContext('2d');ctx.setTransform(2,0,0,2,0,0)
 drawSp(ctx,56,52,happy?time:0,SP,{mini:1,X:happy?{...EX0,...EX.joie}:EX0})
 const big=$('form .friend')
 if(big&&dialog.open){const g=big.getContext('2d');g.setTransform(2,0,0,2,0,0);drawSp(g,136,170,time,SP,{X:EX0,calm:true})}
 for(const cv of document.querySelectorAll('#gauge canvas,form canvas:not(.friend)')){
  if(!cv.offsetWidth||cv.closest('dialog')&&!dialog.open)continue
  const options={c:AC(),dark,q:2,t:time}
  if(task&&HG)HG(cv,{...options,a:0,x:0,f:Math.min(1,left()/(task.min*60)),run:!still&&!pausedAt})
  else if(!task&&CD)CD(cv,{...options,f:.72,b:.05*Math.sin(time*1.7),i:.98+.02*Math.sin(time*8),sm:0})
  else {
   const g=cv.getContext('2d');cv.width=128;cv.height=160;g.font='86px serif';g.fillText(task?'⏳':'🕯️',10,122)
  }
 }
}
render()
setInterval(()=>{words();if(motion.matches)paint(true)},1000)
setInterval(()=>paint(),100)
dialog.onclose=()=>{if(!dialog.open){form.replaceChildren();paint(true)}}
})()
