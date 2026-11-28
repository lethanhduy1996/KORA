// KORA installation service. Signing and certificate storage are not server functions.
const PART = 32 * 1024 * 1024;
const MAX = 5 * 1024 * 1024 * 1024;
const TTL = 6 * 60 * 60 * 1000;
const ID = /^[a-f0-9]{64}$/;
const noStore = { "Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff" };
const json = (value, status = 200) => Response.json(value, { status, headers: noStore });
const err = (status, message) => json({ error: message }, status);
const token = () => Array.from(crypto.getRandomValues(new Uint8Array(32)), x => x.toString(16).padStart(2, "0")).join("");
const esc = s => String(s).replace(/[&<>"']/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&apos;"}[c]));
function metadata(x) {
  if (!x || typeof x.name !== "string" || x.name.length < 1 || x.name.length > 160 ||
      typeof x.bundleid !== "string" || !/^[A-Za-z0-9][A-Za-z0-9.-]{0,249}$/.test(x.bundleid) ||
      typeof x.version !== "string" || !/^[A-Za-z0-9][A-Za-z0-9._+-]{0,63}$/.test(x.version) ||
      /[\u0000-\u001f\u007f]/.test(x.name)) return null;
  return { name: x.name, bundleid: x.bundleid, version: x.version };
}
function plist(m, url) {
  return '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>items</key><array><dict><key>assets</key><array><dict><key>kind</key><string>software-package</string><key>url</key><string>'+esc(url)+'</string></dict></array><key>metadata</key><dict><key>bundle-identifier</key><string>'+esc(m.bundleid)+'</string><key>bundle-version</key><string>'+esc(m.version)+'</string><key>kind</key><string>software</string><key>title</key><string>'+esc(m.name)+'</string></dict></dict></array></dict></plist>';
}
function manifest(m, url) {
  return new Response(plist(m, url), {headers:{...noStore,"Content-Type":"application/xml; charset=utf-8"}});
}
function localIPA(raw) {
  try {
    const u = new URL(raw);
    const p = u.hostname.split(".").map(Number);
    const priv = p.length === 4 && p.every(n=>Number.isInteger(n)&&n>=0&&n<=255) &&
      (p[0]===127 || p[0]===10 || (p[0]===172&&p[1]>=16&&p[1]<=31) || (p[0]===192&&p[1]===168));
    return (u.protocol === "http:" || u.protocol === "https:") && priv && !u.username && !u.password &&
      !u.search && !u.hash && Number(u.port)>=4000 && Number(u.port)<=8000 &&
      /^\/[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}\.ipa$/i.test(u.pathname) ? u.href : null;
  } catch { return null; }
}
async function auth(req, env) {
  if (typeof env.KORA_UPLOAD_TOKEN !== "string" || env.KORA_UPLOAD_TOKEN.length < 32) return false;
  const h=req.headers.get("Authorization")||"";
  const input=new TextEncoder().encode(h), expected=new TextEncoder().encode("Bearer "+env.KORA_UPLOAD_TOKEN);
  const a=new Uint8Array(await crypto.subtle.digest("SHA-256",input));
  const b=new Uint8Array(await crypto.subtle.digest("SHA-256",expected));
  let diff=0;for(let i=0;i<a.length;i++)diff|=a[i]^b[i];return diff===0;
}
async function bodyJSON(req, limit=65536) {
  if (!req.body) throw new Error("missing body");
  const reader=req.body.getReader(); const parts=[]; let total=0;
  try {
    while(true){const {done,value}=await reader.read();if(done)break;total+=value.byteLength;if(total>limit)throw new Error("body too large");parts.push(value);}
    const data=new Uint8Array(total);let offset=0;for(const v of parts){data.set(v,offset);offset+=v.byteLength;}
    return JSON.parse(new TextDecoder().decode(data));
  }finally{await reader.cancel().catch(()=>{});}
}
const stateKey=id=>"sessions/"+id+".json";
const dataKey=id=>"ipa/"+id+".ipa";
async function load(env,id) {const o=await env.IPA.get(stateKey(id));return o?await o.json():null;}
async function save(env,id,s) {await env.IPA.put(stateKey(id),JSON.stringify(s),{httpMetadata:{contentType:"application/json"}});}
function rangeSpec(raw,size) {
  if(!raw)return null;
  const m=/^bytes=(\d*)-(\d*)$/.exec(raw);if(!m||(!m[1]&&!m[2])||size===0)return false;
  let start,end;
  if(!m[1]){const n=Number(m[2]);if(!Number.isSafeInteger(n)||n<=0)return false;start=Math.max(0,size-n);end=size-1;}
  else{start=Number(m[1]);end=m[2]?Number(m[2]):size-1;if(!Number.isSafeInteger(start)||!Number.isSafeInteger(end)||start>=size||end<start)return false;end=Math.min(end,size-1);}
  return {offset:start,length:end-start+1};
}
async function serve(req,env,u,id,kind){
  const s=await load(env,id);
  if(!s||!s.complete||s.expires<=Date.now())return err(404,"expired or missing");
  if(kind==="manifest.plist")return req.method==="HEAD"?new Response(null,{headers:{...noStore,"Content-Type":"application/xml"}}):manifest(s.meta,u.origin+"/v1/install/"+id+"/app.ipa");
  const head=await env.IPA.head(dataKey(id));if(!head)return err(404,"missing");
  const r=rangeSpec(req.headers.get("Range"),head.size);
  if(r===false)return new Response(null,{status:416,headers:{...noStore,"Content-Range":"bytes */"+head.size}});
  const headers={...noStore,"Content-Type":"application/octet-stream","Accept-Ranges":"bytes","ETag":head.httpEtag,
    "Content-Length":String(r?r.length:head.size)};
  if(r)headers["Content-Range"]="bytes "+r.offset+"-"+(r.offset+r.length-1)+"/"+head.size;
  if(req.method==="HEAD")return new Response(null,{status:r?206:200,headers});
  const obj=await env.IPA.get(dataKey(id),r?{range:r}:undefined);if(!obj)return err(404,"missing");
  return new Response(obj.body,{status:r?206:200,headers});
}
export default {
 async fetch(req,env) {
  try {
   const u=new URL(req.url), path=u.pathname, method=req.method;
   if(path==="/health"&&method==="GET")return json({ok:true,service:"kora-install",partBytes:PART,maxBytes:MAX});
   if(path==="/v1/edge/manifest.plist"&&method==="GET"){
    const m=metadata(Object.fromEntries(u.searchParams)), url=localIPA(u.searchParams.get("fetchurl"));
    return m&&url?manifest(m,url):err(400,"invalid local IPA metadata");
   }
   const dl=/^\/v1\/install\/([a-f0-9]{64})\/(manifest\.plist|app\.ipa)$/.exec(path);
   if(dl&&(method==="GET"||method==="HEAD"))return serve(req,env,u,dl[1],dl[2]);
   if(!path.startsWith("/v1/uploads"))return err(404,"not found");
   if(!await auth(req,env))return err(401,"unauthorized");
   if(path==="/v1/uploads"&&method==="POST"){
    const x=await bodyJSON(req),m=metadata(x);
    if(!m||!Number.isSafeInteger(x.size)||x.size<1||x.size>MAX)return err(400,"invalid metadata or size");
    const id=token(),mp=await env.IPA.createMultipartUpload(dataKey(id),{httpMetadata:{contentType:"application/octet-stream"}});
    try{await save(env,id,{meta:m,size:x.size,uploadId:mp.uploadId,expires:Date.now()+TTL,complete:false});}
    catch(e){await mp.abort().catch(()=>{});throw e;}
    return json({id,partBytes:PART,expiresIn:TTL/1000},201);
   }
   const route=/^\/v1\/uploads\/([a-f0-9]{64})(?:\/(parts\/(\d+)|complete))?$/.exec(path);
   if(!route)return err(404,"not found");
   const [,id,action,num]=route,s=await load(env,id);if(!s)return err(404,"missing upload");
   if(method==="DELETE"&&!action){
    if(!s.complete)await env.IPA.resumeMultipartUpload(dataKey(id),s.uploadId).abort().catch(()=>{});
    await env.IPA.delete([stateKey(id),dataKey(id)]);return new Response(null,{status:204,headers:noStore});
   }
   if(s.expires<=Date.now())return err(410,"expired");
   if(method==="GET"&&!action)return json({size:s.size,complete:s.complete,expires:s.expires,partBytes:PART});
   const count=Math.ceil(s.size/PART);
   if(method==="POST"&&action==="complete"&&s.complete)return json({manifest:u.origin+"/v1/install/"+id+"/manifest.plist"});
   if(s.complete)return err(409,"already completed");
   const mp=env.IPA.resumeMultipartUpload(dataKey(id),s.uploadId);
   if(method==="PUT"&&num){
    const part=Number(num);if(!Number.isInteger(part)||part<1||part>count||!req.body)return err(400,"invalid part");
    const expected=part===count?s.size-PART*(count-1):PART;
    if(Number(req.headers.get("Content-Length"))!==expected)return err(400,"invalid part length");
    return json(await mp.uploadPart(part,req.body));
   }
   if(method==="POST"&&action==="complete"){
    const x=await bodyJSON(req), parts=x.parts;
    if(!Array.isArray(parts)||parts.length!==count||parts.some((p,i)=>!p||p.partNumber!==i+1||typeof p.etag!=="string"||p.etag.length>200))return err(400,"invalid parts");
    const old=await env.IPA.head(dataKey(id));
    const obj=old||await mp.complete(parts);
    if(obj.size!==s.size){await env.IPA.delete(dataKey(id));return err(409,"size mismatch");}
    s.complete=true;s.expires=Date.now()+TTL;await save(env,id,s);
    return json({manifest:u.origin+"/v1/install/"+id+"/manifest.plist",expiresIn:TTL/1000});
   }
   return err(405,"method not allowed");
  }catch{return err(500,"request failed");}
 }
};
export { metadata, localIPA, plist, rangeSpec, PART, MAX };
