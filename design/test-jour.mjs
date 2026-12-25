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
for(let [width,height] of [[393,852],[320,640],[375,667],[430,932]]){
await send('Emulation.setDeviceMetricsOverride',{width,height,mobile:true,deviceScaleFactor:1})
await send('Emulation.setEmulatedMedia',{features:[{name:'prefers-reduced-motion',value:width===320?'reduce':'no-preference'}]})
await send('Page.navigate',{url:new URL('jour.html',import.meta.url).href+'?width='+width+(width===375?'#en':'')})
await wait(380)
async function snap(key){
await wait(400)
let errors=await run(`[...document.querySelectorAll('html,body,article,main,button,div,section,span,aside')].filter(e=>e.clientWidth && (e.scrollWidth>e.clientWidth+1 || e.matches('button')&&(e.offsetWidth<44||e.offsetHeight<44))).map(x=>x.outerHTML.slice(0,55))`)
console.log(width,key,errors)
if(errors.length)throw Error('Overflow or tap size')
fs.writeFileSync(dir+width+key+'.png',Buffer.from((await send('Page.captureScreenshot')).data,'base64'))
}
await snap('day')
const checks=await run(`$('extend').click(); const extended=state.extra===10;$('undo').click();rows[1].querySelector('button').click();$('theme').click();[extended,state.extra===0,state.done[1],$('object').firstElementChild.animationsPaused()]`); if(checks.join()!=[true,true,true,width===320].join())throw Error(checks)
await snap('free')
await run("$('size').click()")
await snap('large')
await run("document.querySelector('article').scrollTop=2000")
await snap('list')
if(!await run(`(()=>{$('reset').click(); const ok=state.done[1]; $('undo').click(); $('delay').click();$('undo').click();return ok&&!state.done[1]&&document.activeElement===$('delay')&&document.documentElement.lang==='${width===375?'en':'fr'}'})()`))throw Error('Demo, undo or language')
}
socket.close()
}finally{browser.kill()}

