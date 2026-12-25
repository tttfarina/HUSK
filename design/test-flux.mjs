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
 await send('Page.navigate',{url:new URL('flux.html'+url,import.meta.url).href})
 await wait(500)
}
await open(1260,920,'')
await shot('board')
for(const [w,h] of [[320,568],[393,852],[375,667]]){
 await open(w,h,'?vue=focus&w='+w+(w===375?'&en':''))
 await shot(w+'day')
 async function assert(exp){if(!await run(exp))throw Error(w+' '+exp)}
 await assert("$('#extra').click();parseInt($('#clock').textContent)===28")
 await assert("$('#undo').click();parseInt($('#clock').textContent)===18")
 const y=await run("$('#handle').getBoundingClientRect().top+20")
 const visible="['#clock','#toggle'].every(s=>{const r=$(s).getBoundingClientRect();return r.left>=0 && r.right<=innerWidth && r.bottom<=$('#sheet').getBoundingClientRect().top})"
 await assert(visible)
 for(const [type,cy] of [['mousePressed',y],['mouseMoved',y-130],['mouseReleased',y-130]]){
  await send('Input.dispatchMouseEvent',{type,x:150,y:cy,button:'left',clickCount:1,buttons:type==='mouseReleased'?0:1})
  if(type==='mouseMoved')await assert(visible)
 }
 await assert(visible)
 await shot(w+'up')
 await assert("document.body.classList.contains('open')")
 await assert("$('#add').click();$('input').value='Sample';$('form').requestSubmit();$('.line strong').textContent==='Sample'")
 await assert("$('.line button').click();$('h1').textContent==='Sample'")
 await run("document.body.classList.add('night','zoom')")
 await shot(w+'large')
 await assert("document.documentElement.scrollWidth===innerWidth")
}
console.log('OK')
socket.close()
}finally{browser.kill()}
