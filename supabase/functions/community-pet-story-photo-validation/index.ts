import {inspectWebP} from "./webp.ts";
Deno.serve(async(req)=>{
 
 const origin=req.headers.get("origin")||"";
 const cors={"Access-Control-Allow-Origin":origin==="https://mybuddy.sg"||origin==="https://www.mybuddy.sg"||origin==="https://lyyj2000.github.io"?origin:"https://mybuddy.sg","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS","Vary":"Origin"};
 const reply=(s:number,d:unknown)=>Response.json(d,{status:s,headers:cors});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
 if(req.method!=="POST")return reply(405,{error:"Method not allowed"});
 const base=Deno.env.get("SUPABASE_URL"),auth=req.headers.get("Authorization"); let modernSecret="", modernPublishable=""; try{modernSecret=JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS")||"{}").default||"";modernPublishable=JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS")||"{}").default||"";}catch{} const service=modernSecret||Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),anon=modernPublishable||Deno.env.get("SUPABASE_ANON_KEY");
 if(!base||!service||!anon)return reply(503,{error:"Validation unavailable"});
 if(!auth?.startsWith("Bearer ")||auth==="Bearer "+service)return reply(401,{error:"Member authentication required"});
 try{
 const body=await req.json(); const id=body.story_id;
 if(typeof id!=="string"||!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id))return reply(400,{error:"Invalid story"});
 const userResponse=await fetch(base+"/auth/v1/user",{headers:{apikey:anon,Authorization:auth},signal:AbortSignal.timeout(10000)});
 if(!userResponse.ok)return reply(401,{error:"Member authentication required"});
 const target=await fetch(base+"/rest/v1/rpc/community_pet_photo_validation_targets",{method:"POST",headers:{apikey:anon,Authorization:auth,"Content-Type":"application/json"},body:JSON.stringify({p_story_id:id}),signal:AbortSignal.timeout(10000)});
 if(!target.ok)return reply(403,{error:"Editable story unavailable"});
 const photos=await target.json();if(!Array.isArray(photos)||photos.length<1||photos.length>3||photos[0].position!==1)return reply(400,{error:"Upload 1–3 selected photos"});
 const sh:Record<string,string>={apikey:service,"Content-Type":"application/json"}; if(!modernSecret)sh.Authorization="Bearer "+service;
 const outcomes=[];
 for(const f of photos){
 if(![1,2,3].includes(f.position)||!Number.isSafeInteger(f.revision)||f.revision<1||f.path!==id+"/"+f.revision+"/"+f.position+".webp")return reply(400,{error:"Invalid photo path"});
 const r=await fetch(base+"/storage/v1/object/authenticated/community-pet-story-photos/"+f.path,{headers:sh,signal:AbortSignal.timeout(15000)});
 if(!r.ok)return reply(409,{error:"Photo unavailable",position:f.position});
 const bytes=new Uint8Array(await r.arrayBuffer());
 let x;try{x=inspectWebP(bytes)}catch{return reply(422,{error:"Re-upload a static WebP photo up to 1200px and 500 KiB without metadata",position:f.position});}
 const saved=await fetch(base+"/rest/v1/rpc/community_pet_record_photo_validation",{method:"POST",headers:sh,body:JSON.stringify({p_photo_id:f.id,p_fingerprint:f.fingerprint,p_bytes:x.bytes,p_width:x.width,p_height:x.height}),signal:AbortSignal.timeout(10000)});
 if(!saved.ok||await saved.json()!==true)return reply(409,{error:"Photo changed; validate again",position:f.position});
 outcomes.push({position:f.position,...x});
 }
 return reply(200,{status:"validated",photos:outcomes});
 }catch{return reply(503,{error:"Validation unavailable; try again"});}
});