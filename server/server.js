// Minimal same-origin proxy for the Web dashboard.
// Keep this service on a trusted LAN/VPN. Never expose it publicly without TLS and authentication.
const express = require('express');
const rateLimit = require('express-rate-limit');
const app = express();
app.use(express.json({limit:'32kb'}));
app.use(rateLimit({windowMs:60000,max:60}));
const PORT=process.env.PORT||8787;
const ROUTER=(process.env.MIKROTIK_URL||'').replace(/\/+$/,'');
const USER=process.env.MIKROTIK_USER||'';
const PASS=process.env.MIKROTIK_PASSWORD||'';
const TOKEN=process.env.WS_PROXY_TOKEN||'';
function auth(req,res,next){
  if(!TOKEN || req.get('x-ws-token')!==TOKEN) return res.status(401).json({error:'Unauthorized proxy token'});
  if(!ROUTER || !USER || !PASS) return res.status(503).json({error:'Router environment is not configured'});
  next();
}
function routerHeaders(){return {Authorization:'Basic '+Buffer.from(`${USER}:${PASS}`).toString('base64'),'Content-Type':'application/json'};}
async function forward(path,method,body){
  const r=await fetch(`${ROUTER}${path}`,{method,headers:routerHeaders(),body:body?JSON.stringify(body):undefined,signal:AbortSignal.timeout(12000)});
  const text=await r.text(); return {status:r.status,text};
}
app.get('/health',(req,res)=>res.json({ok:true,service:'WiFi Shadow Proxy'}));
app.get('/api/vouchers',auth,async(req,res)=>{
 try{const r=await forward('/rest/ip/hotspot/user','GET');res.status(r.status).type('application/json').send(r.text);}
 catch(e){res.status(502).json({error:'Router unavailable'});}
});
app.put('/api/vouchers',auth,async(req,res)=>{
 const {name,password,profile,comment}=req.body||{};
 if(!/^WS-[A-Z0-9]{8}$/.test(name||'') || !/^[A-Z0-9]{8}$/.test(password||'') || !/^[a-zA-Z0-9_.-]{1,32}$/.test(profile||'')) return res.status(400).json({error:'Invalid voucher fields'});
 try{const r=await forward('/rest/ip/hotspot/user','PUT',{name,password,profile,comment:String(comment||'WiFi Shadow').slice(0,100)});res.status(r.status).type('application/json').send(r.text);}
 catch(e){res.status(502).json({error:'Router unavailable'});}
});
app.listen(PORT,()=>console.log(`WiFi Shadow proxy listening on ${PORT}`));
