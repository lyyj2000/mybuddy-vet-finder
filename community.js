'use strict';
const SUPABASE_URL = "https://iriquwemmnvdorubcksi.supabase.co";
  const SUPABASE_KEY = "sb_publishable_RgPoktjsKsFBoD-0_l0-ig_Gh4SaZSh";
const $ = id => document.getElementById(id);
const cats={give:'Give Away',looking:'Looking For',need:'Need Help',offer:'Offer Help'};
const regions={all:'All Singapore',central:'Central',east:'East',north:'North','north-east':'North-East',west:'West'};
const states={pending:'Pending review',approved:'Approved',rejected:'Rejected',withdrawn:'Withdrawn'};
const dateFormat=new Intl.DateTimeFormat('en-SG',{dateStyle:'medium',timeZone:'Asia/Singapore'});
let db, currentUser=null, canParticipate=false, canModerate=false, feedVersion=0;
function msg(id,value,error=false){const target=$(id);target.textContent=value;target.classList.toggle('error',error);}
function node(tag,cls,content){const el=document.createElement(tag);if(cls)el.className=cls;if(content!==undefined)el.textContent=content;return el;}
function action(label,cls,fn){const el=node('button',cls,label);el.type='button';el.addEventListener('click',async()=>{el.disabled=true;try{await fn();}finally{el.disabled=false;}});return el;}
function showError(id,err,fallback){msg(id,fallback,true);console.error('Community request failed:',err?.code||err?.name||'unknown');}
function postCard(post,privateMode=false){
  const el=node('article','post');
  el.append(node('p','meta',[(cats[post.category]||'Contribution'),(regions[post.region]||'Location not specified'),...(privateMode?[states[post.status]||post.status]:[])].join(' · ')),
    node('h3','',post.title),node('p','body',post.body),node('p','date',dateFormat.format(new Date(post.published_at||post.created_at))));
  if(privateMode&&post.review_note)el.append(node('p','muted','Review note: '+post.review_note));
  return el;
}
async function loadFeed(){
  const request=++feedVersion;
  $('feed').replaceChildren();
  msg('feed-status','Loading approved contributions…');
  try{
    let query=db.from('community_feed').select('id,category,region,title,body,published_at').order('published_at',{ascending:false}).limit(60);
    const cat=$('category-filter').value,reg=$('region-filter').value;
    if(cat!=='all')query=query.eq('category',cat);
    if(reg!=='all')query=query.in('region',[reg,'all']);
    const {data,error}=await query;
    if(request!==feedVersion)return;
    if(error)throw error;
    msg('feed-status',data.length?data.length+' recent contribution'+(data.length===1?'':'s'):'No approved contributions here yet. Every act of kindness starts somewhere.');
    $('feed').replaceChildren(...data.map(p=>postCard(p)));
  }catch(err){if(request===feedVersion)showError('feed-status',err,'Community contributions are not available at the moment. Please try again later.');}
}
async function getPreference(){
  try{
    const {data,error}=await db.from('community_preferences').select('region,local_participation').eq('user_id',currentUser.id).maybeSingle();
    if(error)throw error;
    if(data){$('my-region').value=data.region;$('local-participation').checked=data.local_participation;if(data.local_participation){$('region-filter').value=data.region;await loadFeed();}}
  }catch(err){showError('preference-feedback',err,'Your region preference could not be loaded.');}
}
async function changeStatus(post,status,reason,target){
  msg(target,'Saving…');
  try{
    const {error}=await db.from('community_posts').update({status,review_note:reason||null}).eq('id',post.id).eq('status',post.status).select('id').single();
    if(error)throw error;
    msg(target,'Saved.');
    await Promise.all([loadFeed(),currentUser?loadMyPosts():Promise.resolve(),canModerate?loadModeration():Promise.resolve()]);
  }catch(err){showError(target,err,'This action could not be saved. Refresh and try again; no success has been recorded here.');}
}
async function loadMyPosts(){
  if(!currentUser)return;
  $('my-posts').replaceChildren();
  try{
    const {data,error}=await db.from('community_posts').select('id,category,region,title,body,status,review_note,created_at').eq('author_id',currentUser.id).order('created_at',{ascending:false}).limit(60);
    if(error)throw error;
    msg('my-posts-status',data.length?'Your latest submissions.':'You have not submitted a contribution yet.');
    data.forEach(p=>{
      const el=postCard(p,true);
      if(canParticipate&&['pending','approved'].includes(p.status))el.append(action('Withdraw','danger',async()=>{if(window.confirm('Withdraw this post? It will no longer appear publicly.'))await changeStatus(p,'withdrawn',null,'my-posts-status');}));
      $('my-posts').append(el);
    });
  }catch(err){showError('my-posts-status',err,'Your contributions could not be loaded.');}
}
async function loadModeration(){
  if(!canModerate)return;
  $('admin-posts').replaceChildren();
  msg('admin-status','Loading review queue…');
  try{
    const columns='id,author_id,category,region,title,body,status,review_note,created_at';
    const [pending,approved]=await Promise.all([
      db.from('community_posts').select(columns).eq('status','pending').order('created_at',{ascending:true}).limit(100),
      db.from('community_posts').select(columns).eq('status','approved').order('created_at',{ascending:false}).limit(60)
    ]);
    if(pending.error||approved.error)throw pending.error||approved.error;
    const data=[...pending.data,...approved.data];
    msg('admin-status',data.length?'Showing '+data.length+' pending or approved posts.':'No posts to review.');
    data.forEach(p=>{
      const el=postCard(p,true), controls=node('div','actions');
      if(p.author_id===currentUser.id){el.append(node('p','muted','Another authorized Admin must review your own submission.'));$('admin-posts').append(el);return;}
      const reason=node('input');reason.placeholder='Reason (required for rejection or removal)';reason.maxLength=500;reason.setAttribute('aria-label','Moderation reason');
      if(p.status==='pending'){
        controls.append(action('Approve','',async()=>{if(window.confirm('Confirm the text is safe, free of personal contact details, and suitable for public publication?'))await changeStatus(p,'approved',null,'admin-status');}));
        controls.append(action('Reject','danger',async()=>{if(reason.value.trim().length<3){msg('admin-status','Enter a reason before rejecting.',true);reason.focus();return;}await changeStatus(p,'rejected',reason.value.trim(),'admin-status');}));
      }else{
        controls.append(action('Remove','danger',async()=>{if(reason.value.trim().length<3){msg('admin-status','Enter a reason before removing.',true);reason.focus();return;}await changeStatus(p,'withdrawn',reason.value.trim(),'admin-status');}));
      }
      el.append(reason,controls);$('admin-posts').append(el);
    });
  }catch(err){showError('admin-status',err,'The moderation queue is not available.');}
}
async function initialize(){
  if(!window.supabase){msg('member-status','Community login service is temporarily unavailable.',true);msg('feed-status','Community contributions are not available. Please refresh later.',true);return;}
  db=window.supabase.createClient(SUPABASE_URL,SUPABASE_KEY);
  $('refresh-feed').addEventListener('click',loadFeed);
  $('category-filter').addEventListener('change',loadFeed);
  $('region-filter').addEventListener('change',loadFeed);
  const feedTask=loadFeed();
  try{
    const {data:sessionData,error:sessionError}=await db.auth.getSession();
    if(sessionError)throw sessionError;
    if(!sessionData.session){msg('member-status','All Pet Passport holders are automatically part of our Community. Sign in or create a Passport to participate.');return;}
    const {data:userData,error:userError}=await db.auth.getUser();
    if(userError||!userData.user)throw userError||new Error('No verified user');
    currentUser=userData.user;
    const [membership,participation,admin,active]=await Promise.all([db.rpc('community_is_passport_member'),db.rpc('community_can_participate'),db.rpc('has_admin_role',{allowed_roles:['super_admin']}),db.rpc('is_current_member_active')]);
    if(membership.error||participation.error||admin.error||active.error)throw membership.error||participation.error||admin.error||active.error;
    canParticipate=participation.data===true;
    canModerate=admin.data===true&&active.data===true;
    if(canParticipate){$('member-title').textContent='Welcome to your Community';msg('member-status','Your Pet Passport includes Community membership. No extra registration needed.');$('new-post').hidden=false;$('preference-panel').hidden=false;await getPreference();}
    else if(membership.data===true){msg('member-status','Your account is currently read-only. You may browse public posts.');}
    else{msg('member-status','Create a Pet Passport to participate in Help & Sharing. You are welcome to browse.');}
    if(membership.data===true){$('my-posts-panel').hidden=false;await loadMyPosts();}
    if(canModerate){$('moderation-panel').hidden=false;await loadModeration();if(location.hash==='#moderation-panel')$('moderation-panel').scrollIntoView();}
  }catch(err){canParticipate=false;canModerate=false;for(const id of ['new-post','preference-panel','compose-panel','my-posts-panel','moderation-panel'])$(id).hidden=true;showError('member-status',err,'We could not verify Community access. Please try again later or open your Pet Passport.');}
  finally{await feedTask;}
}
$('new-post').addEventListener('click',()=>{if(!canParticipate)return;$('compose-panel').hidden=false;$('compose-form').elements.region.value=$('local-participation').checked?$('my-region').value:'all';$('compose-panel').scrollIntoView({behavior:'smooth'});$('compose-form').elements.title.focus({preventScroll:true});});
$('cancel-compose').addEventListener('click',()=>{$('compose-panel').hidden=true;$('new-post').focus();});
$('refresh-admin').addEventListener('click',loadModeration);
$('my-region').addEventListener('change',()=>{if($('my-region').value==='all')$('local-participation').checked=false;});
$('preference-form').addEventListener('submit',async e=>{
  e.preventDefault();if(!canParticipate)return;
  const button=e.target.querySelector('button[type=submit]');button.disabled=true;
  try{
    const row={region:$('my-region').value,local_participation:$('local-participation').checked};
    if(row.region==='all'&&row.local_participation){msg('preference-feedback','Choose a specific region to enable the local default.',true);return;}
    // Avoid upsert on private owner_id: INSERT uses DB default, UPDATE never permits owner reassignment.
    const saved=await db.from('community_preferences').select('user_id').eq('user_id',currentUser.id).maybeSingle();
    if(saved.error)throw saved.error;
    const result=saved.data?await db.from('community_preferences').update(row).eq('user_id',currentUser.id).select('user_id').single():await db.from('community_preferences').insert(row).select('user_id').single();
    if(result.error)throw result.error;
    msg('preference-feedback','Saved. Your selection is private.');$('region-filter').value=row.local_participation?row.region:'all';await loadFeed();
  }catch(err){showError('preference-feedback',err,'Your preference could not be saved.');}finally{button.disabled=false;}
});
$('compose-form').addEventListener('submit',async e=>{
  e.preventDefault();if(!canParticipate)return;
  const f=e.target.elements,button=e.target.querySelector('button[type=submit]');
  const row={category:f.category.value,region:f.region.value,title:f.title.value.trim(),body:f.body.value.trim(),consent_to_publish:f.consent.checked};
  if(row.title.length<5||row.body.length<15||!row.consent_to_publish){msg('compose-feedback','Please complete the title, details and consent.',true);return;}
  button.disabled=true;
  try{
    const {error}=await db.from('community_posts').insert(row);
    if(error)throw error;
    e.target.reset();msg('compose-feedback','Submitted for review. It is not public until approved.');await loadMyPosts();if(canModerate)await loadModeration();
  }catch(err){showError('compose-feedback',err,'Your contribution could not be confirmed. Check My contributions before retrying to avoid duplicates.');}finally{button.disabled=false;}
});
initialize();
