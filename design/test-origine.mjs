// Run with Node 24 and a local Chrome or Edge executable.
import fs from 'node:fs'
import {spawn} from 'node:child_process'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
const dir=fs.mkdtempSync(join(tmpdir(),'husk-jour-'))+'/'
console.log('Screenshots:',dir)
const browser=spawn(process.argv[2]||'C:/Program Files/Google/Chrome/Application/chrome.exe',
 ['--headless=new','--enable-unsafe-swiftshader','--no-first-run','--disable-background-networking','--remote-debugging-port=0','--user-data-dir='+dir,'about:blank'],{windowsHide:true,stdio:'ignore'})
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
 await send('Page.navigate',{url:new URL((process.env.HUSK_PREVIEW||'origine.html')+url,import.meta.url).href})
 await wait(500)
}
async function assert(exp){if(!await run(exp))throw Error(exp)}
await open(393,852,'')
await shot('day')
await assert("!!HG && !!CD")
await assert("document.querySelector('h1').textContent==='Jeudi 24'")
await run("document.querySelector('.current button').click()")
await shot('free')
await run("document.querySelector('#theme').click()")
await shot('night')
await run("document.querySelector('#undo').click()")
await assert("!!document.querySelector('.current')")
await run("document.querySelector('#delay button').click();document.querySelector('#delay button').click()")
await assert("document.querySelector('#gauge').textContent.includes('+10 min')")
await run("document.querySelector('#undo').click()")
await run("document.querySelector('#gauge').click()")
await shot('full')
await run("document.querySelector('dialog').close()")
await run("document.querySelector('#spirit').click()")
await shot('friend')
await assert("document.querySelector('dialog[open] .friend')!==null")
await run("document.querySelector('dialog').close()")
await run("document.querySelector('.heading button:last-child').click();document.querySelector('input').value='Test'; document.querySelector('form').requestSubmit()")
await assert("document.querySelector('article').textContent.includes('Test')")
await run("document.querySelector('#undo').click()")
await assert("!document.querySelector('article').textContent.includes('Test')")
for(const w of [320,375,430]){
 await open(w,w===320?568:812,'?w='+w+(w===375?'#en':''))
 await shot(w+'day')
 await run("document.querySelector('#large').click()")
 await shot(w+'big')
 await assert("document.querySelector('main').scrollWidth<=innerWidth")
}
console.log('Done')
socket.close()
}finally{browser.kill()}
