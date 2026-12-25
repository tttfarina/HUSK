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
async function shot(name){
 await wait(480)
 fs.writeFileSync(dir+name+'.png',Buffer.from((await send('Page.captureScreenshot')).data,'base64'))
}
async function open(width,height,url){
 await send('Emulation.setDeviceMetricsOverride',{width,height,mobile:true,deviceScaleFactor:1})
 await send('Page.navigate',{url:new URL((process.env.HUSK_PREVIEW||'studio.html')+url,import.meta.url).href})
 await wait(500)
}
async function assert(exp){if(!await run(exp))throw Error(exp)}
for(const [w,h] of [[393,852],[320,568],[430,932],[375,667]]){
 await open(w,h,'?w='+w+(w===375?'#en':''))
 await shot(w+'day')
 await run("$('#theme').click(); $('#graph input').value=675;$('#graph input').oninput()")
 await assert("current().start===675")
 await shot(w+'night')
 await run("$('#play').click();$('#new').click();$('#name').value='Test';$('#duration').click();$('#choices button').click()")
 await assert("$('dialog').open && items.length===7")
 await shot(w+'form')
 await run("$('form').requestSubmit();$('#filter').click();$('.row.active button:last-child').click();$('#undo').click()")
 await assert("current().start===615 && items.at(-1).name==='Test' && items.at(-1).len===5")
 await run("go(1); $('.row:last-child button:nth-child(2)').click();$('#when').click();$('#choices input').value='13:45';$('#choices button:last-child').click();$('form').requestSubmit()")
 await assert("items.at(-1).start===825 && page===0")
 await run("$('#undo').click();go(0)")
 await assert("items.at(-1).start===null")
 await run("$('#zoom').click();$('#scroll').scrollTop=0")
 await shot(w+'big')
 for(const v of [540,900]){
  await run("$('#graph input').value="+v+";$('#graph input').oninput()")
  await assert("$('#scroll').scrollWidth===$('#scroll').clientWidth && $('#marker b').getBoundingClientRect().left>=0 && $('#marker b').getBoundingClientRect().right<=innerWidth")
 }
}
console.log('OK')
socket.close()
}finally{browser.kill()}
