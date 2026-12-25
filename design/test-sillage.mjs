// Run with Node 24 and a local Chrome or Edge executable.
import fs from 'node:fs'
import {spawn} from 'node:child_process'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
const dir=fs.mkdtempSync(join(tmpdir(),'husk-jour-'))+'/'
console.log('Screenshots:',dir)
const browser=spawn(process.argv[2]||'C:/Program Files/Google/Chrome/Application/chrome.exe',
 ['--headless=new','--disable-gpu','--no-first-run','--disable-background-networking','--remote-debugging-port=0','--user-data-dir='+dir,'about:blank'],{windowsHide:true,stdio:'ignore'})
try{
for(let i=0;i<100&&!fs.existsSync(dir+'DevToolsActivePort');i++)await new Promise(r=>setTimeout(r,100))
const port=fs.readFileSync(dir+'DevToolsActivePort','utf8').split('\n')[0]
const target=(await (await fetch('http://127.0.0.1:'+port+'/json/list')).json()).find(x=>x.type==='page')
const socket=new WebSocket(target.webSocketDebuggerUrl)
await new Promise(r=>socket.onopen=r)
let id=0, queue={}
socket.onmessage=e=>{let m=JSON.parse(e.data);if(m.id) queue[m.id](m.result);if(m.method==='Runtime.exceptionThrown'){console.error(m.params);process.exitCode=1}}
const send=(method,params={})=>new Promise(r=>{queue[++id]=r;socket.send(JSON.stringify({id,method,params}))})
async function run(expression){let res=await send('Runtime.evaluate',{expression,returnByValue:true});if(res.exceptionDetails)throw Error(res.exceptionDetails.exception.description);return res.result.value}
const wait=t=>new Promise(r=>setTimeout(r,t))
await send('Runtime.enable')
let failures=0
for(const [width,height] of [[1280,920],[320,640],[393,852],[375,667]]){
 await send('Emulation.setDeviceMetricsOverride',{width,height,mobile:true,deviceScaleFactor:1})
 await send('Emulation.setEmulatedMedia',{features:[{name:'prefers-reduced-motion',value:width===320?'reduce':'no-preference'}]})
 await send('Page.navigate',{url:new URL('sillage.html',import.meta.url).href+'?width='+width+(width===375?'#en':'')})
 await wait(550)
 async function check(key){
  await wait(365)
  const errors=await run(`[...document.querySelectorAll('article,header,button,section,nav,.task span,main,body')].filter(e=>e.clientWidth&&(e.scrollWidth>e.clientWidth+1||e.matches('button')&&(e.offsetWidth<44||e.offsetHeight<44))).map(x=>x.outerHTML.slice(0,55))`)
  if(errors.length){console.log(width,key,errors);failures++}
  fs.writeFileSync(dir+width+key+'.png',Buffer.from((await send('Page.captureScreenshot')).data,'base64'))
 }
 await check('day')
 if(width>1000){await run("$('#theme').click()");await check('dark');continue}
 if(!await run(`(()=>{const a=end;$('.extend').click();$('.pause').click();return end===a+600000 && paused!==null})()`))throw Error('timer')
 for(const i of [0,1,2]){
  await run("document.querySelectorAll('nav button')["+i+"].click()")
  await check('tab'+i)
  await run("$('#zoom').click()")
  await check('big'+i)
  await run("$('#zoom').click()")
 }
 if(!await run(`(()=>{$('.add').click();$('input').value='Sample';$('form').requestSubmit();const b=[...document.querySelectorAll('.task')].at(-1);b.click();return b.textContent==='Sample'&&b.ariaPressed==='true'})()`))throw Error('capture')
}
console.log('Layout failures',failures)
if(failures)process.exitCode=1
socket.close()
}finally{browser.kill()}
