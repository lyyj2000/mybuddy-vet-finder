/* MyBuddy owner-only operating costs. No private amounts, credentials or data are embedded. */
(function () {
  'use strict';
  const labels = {budget:'Monthly fixed-cost target',fixed_cost:'Fixed operating costs',variable_cost:'Variable operating costs',payment_fee:'Shopify/payment fees',gross_sales:'Gross sales (recorded)',refund:'Refunds (recorded)',contribution_due:'Gives Back contribution due',contribution_paid:'Gives Back amount transferred'};
  const byId = id => document.getElementById(id);
  const money = cents => new Intl.NumberFormat('en-SG',{style:'currency',currency:'SGD'}).format(cents/100);
  const append = (parent,tag,value) => { const e=document.createElement(tag); e.textContent=value; parent.append(e); return e; };
  let generation=0, client=null, getUser=null, busy=false;
  function allowed(){const a=getUser?.();return !!a?.id && a.role==='super_admin';}
  function summarize(rows){
    const totals={};
    for(const row of rows){
      if(!Object.hasOwn(labels,row.category)||!['estimate','actual'].includes(row.basis))continue;
      const cents=Math.round(Number(row.amount_sgd)*100);
      if(!Number.isSafeInteger(cents))throw Error('Invalid ledger amount');
      const key=row.category+':'+row.basis;
      const t=totals[key]||{cents:0,count:0};
      t.cents+=cents;t.count++;
      if(!Number.isSafeInteger(t.cents))throw Error('Ledger amount exceeds display limits');
      totals[key]=t;
    }
    return Object.freeze(totals);
  }
  function monthNow(){
    const parts=new Intl.DateTimeFormat('en-SG',{timeZone:'Asia/Singapore',year:'numeric',month:'2-digit'}).formatToParts(new Date());
    return parts.find(p=>p.type==='year').value+'-'+parts.find(p=>p.type==='month').value;
  }
  function selectedMonth(){
    const v=byId('cost-month').value;
    if(!/^\d{4}-(0[1-9]|1[0-2])$/.test(v))throw Error('Select a month.');
    return v+'-01';
  }
  function clear(){
    generation++;busy=false;
    for(const id of ['cost-summary','cost-rows'])byId(id)?.replaceChildren();
    byId('cost-entry-form')?.reset();
    if(byId('cost-save'))byId('cost-save').disabled=false;
    if(byId('cost-status'))byId('cost-status').textContent='Owner access required to load the private ledger.';
  }
  function render(rows){
    const totals=summarize(rows), summary=byId('cost-summary'), list=byId('cost-rows');
    summary.replaceChildren();list.replaceChildren();
    const show=(title,keys)=>{
      const values=keys.map(k=>totals[k]).filter(Boolean);
      const box=append(summary,'div','');box.style.cssText='background:#f1f7f3;border-radius:9px;padding:14px;min-width:0';
      append(box,'div',title).style.fontSize='12px';
      append(box,'strong',values.length?money(values.reduce((sum,v)=>sum+v.cents,0)):'Not recorded').style.fontSize='20px';
    };
    show('Fixed-cost target',['budget:estimate']);show('Fixed-cost estimate',['fixed_cost:estimate']);show('Fixed actuals recorded',['fixed_cost:actual']);
    show('Other operating costs recorded',['variable_cost:actual']);show('Payment fees recorded',['payment_fee:actual']);
    show('Total operating costs recorded',['fixed_cost:actual','variable_cost:actual','payment_fee:actual']);
    show('Gross sales recorded',['gross_sales:actual']);show('Refunds recorded',['refund:actual']);
    show('Gives Back due recorded',['contribution_due:actual']);show('Gives Back transfers recorded',['contribution_paid:actual']);
    const estimate=totals['fixed_cost:estimate'],target=totals['budget:estimate'];
    if(estimate&&target){
      const note=append(summary,'p','Fixed-cost estimate vs target: '+money(target.cents-estimate.cents)+(target.cents>=estimate.cents?' remaining.':' over target.'));
      note.style.cssText='grid-column:1/-1;margin:0;font-size:13px';
    }
    for(const row of rows){
      const tr=append(list,'tr','');
      for(const v of [row.item,labels[row.category]||row.category,row.basis,row.adjustment?'Adjustment':'Entry',money(Math.round(Number(row.amount_sgd)*100)),row.reference||'—',row.reason||'—',new Date(row.created_at).toLocaleString('en-SG',{timeZone:'Asia/Singapore'})]){
        const td=append(tr,'td',String(v));td.style.cssText='border-bottom:1px solid #e6ece8;padding:9px 6px;vertical-align:top;overflow-wrap:anywhere';
      }
    }
  }
  async function load(){
    if(!allowed()){clear();return;}
    if(!byId('cost-month').value)byId('cost-month').value=monthNow();
    const rev=++generation,uid=getUser().id,status=byId('cost-status');
    byId('cost-summary').replaceChildren();byId('cost-rows').replaceChildren();
    status.textContent='Loading private monthly records…';
    try{
      const month=selectedMonth(),rows=[];
      for(let start=0;start<2000;start+=200){
        const {data,error}=await client.from('mybuddy_operating_cost_entries')
          .select('id,month,category,basis,amount_sgd,item,adjustment,reference,reason,created_at')
          .eq('month',month).order('created_at',{ascending:false}).order('id',{ascending:false}).range(start,start+199);
        if(rev!==generation||!allowed()||getUser().id!==uid)return;
        if(error)throw error;
        rows.push(...(data||[]));
        if((data||[]).length<200)break;
        if(start===1800)throw Error('Too many entries to display a complete monthly total');
      }
      render(rows);
      status.textContent=rows.length?rows.length+' ledger entries • amounts shown are recorded only. Missing invoices are not zero.':'No entries recorded for this month. Add estimates and actuals separately.';
    }catch(e){
      if(rev===generation&&allowed()&&getUser().id===uid)status.textContent='Unable to load complete records. Refresh or check owner access and database setup.';
    }
  }
  async function save(event){
    event.preventDefault();
    if(!allowed()||busy)return;
    const user=getUser(),form=byId('cost-entry-form'),status=byId('cost-status'),saveButton=byId('cost-save');
    const data=new FormData(form);
    const category=String(data.get('category')),basis=String(data.get('basis'));
    const amountText=String(data.get('amount')).trim(),amount=Number(amountText);
    const item=String(data.get('item')).trim(),adjustment=data.get('adjustment')==='on';
    const note=String(data.get('reason')||'').trim(),reference=String(data.get('reference')||'').trim();
    if(!Object.hasOwn(labels,category)||!['estimate','actual'].includes(basis)||category==='budget'&&basis!=='estimate'){
      status.textContent='A budget target must use the estimate basis.';return;
    }
    if(!/^-?\d{1,10}(\.\d{1,2})?$/.test(amountText)||!Number.isFinite(amount)||amount===0||(!adjustment&&amount<0)){
      status.textContent='Enter a non-zero SGD amount with at most two decimals. Negative amounts require an adjustment.';return;
    }
    if(item.length<1||item.length>100||reference.length>100||adjustment&&(note.length<5||note.length>300)){
      status.textContent='Enter an item label and, for adjustments, a reason of 5–300 characters.';return;
    }
    if(!confirm('Append this private '+basis+' ledger entry? Corrections must be separate adjustment entries.'))return;
    let month;try{month=selectedMonth();}catch(e){status.textContent=e.message;return;}
    const id=crypto.randomUUID();
    const payload={id,month,category,basis,amount_sgd:amount,item,adjustment,reason:adjustment?note:null,reference:reference||null};
    busy=true;saveButton.disabled=true;
    const valid=()=>allowed()&&getUser().id===user.id;
    try{
      const {error}=await client.from('mybuddy_operating_cost_entries').insert(payload);
      if(error){
        // Check a potentially committed request before considering a retry.
        const check=await client.from('mybuddy_operating_cost_entries').select('id').eq('id',id).maybeSingle();
        if(!check.data?.id)throw error;
      }
      if(valid()){form.reset();await load();}
    }catch(e){if(valid())status.textContent='Could not confirm the ledger entry. Refresh and check the entries before trying again.';}
    finally{if(valid()){busy=false;saveButton.disabled=false;}}
  }
  function configure(db, getter){
    client=db;getUser=getter;
    if(!byId('cost-month').value)byId('cost-month').value=monthNow();
    byId('cost-entry-form').onsubmit=save;
    byId('cost-refresh').onclick=load;
    byId('cost-month').onchange=load;
  }
  window.MyBuddyCosts=Object.freeze({configure,load,clear,summarize});
})();
