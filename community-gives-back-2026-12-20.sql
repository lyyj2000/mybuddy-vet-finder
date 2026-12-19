-- Archive of two applied Supabase migrations, 20 Dec 2026 SGT. Do not rerun as installer.
-- MyBuddy Gives Back. All amounts in SGD, product sales excluding GST and shipping.
create table public.community_gives_back_policy(
 singleton boolean primary key default true check(singleton),
 contribution_rate_bps int not null default 500 check(contribution_rate_bps=500),
 default_fee_rate_bps int not null default 400 check(default_fee_rate_bps between 0 and 10000),
 enabled boolean not null default false, effective_from date, readiness_reference text,
 check(not enabled or (effective_from is not null and nullif(btrim(readiness_reference),'') is not null))
);
insert into public.community_gives_back_policy(singleton) values(true);
create table public.community_gives_back_sales(
 id uuid primary key default gen_random_uuid(), transaction_reference text not null check(char_length(btrim(transaction_reference)) between 1 and 160),
 order_reference text not null check(char_length(btrim(order_reference)) between 1 and 120),
 transaction_date date not null, entry_kind text not null check(entry_kind in('sale','refund','platform_fee')),
 original_sale_id uuid references public.community_gives_back_sales(id) on delete restrict,
 product_amount numeric(14,2) not null check(product_amount>=0), shipping_amount numeric(14,2) not null check(shipping_amount>=0),
 gst_amount numeric(14,2) not null check(gst_amount>=0), other_amount numeric(14,2) not null check(other_amount>=0),
 fee_status text not null check(fee_status in('actual','estimated')),
 fee_rate_bps int check(fee_rate_bps between 0 and 10000),
 shopify_fee numeric(14,2) not null,
 source_reference text not null check(char_length(btrim(source_reference)) between 1 and 500),
 recorded_by uuid not null references public.profiles(id), created_at timestamptz not null default clock_timestamp(),
 voided_at timestamptz, voided_by uuid references public.profiles(id),void_reason text,
 check((entry_kind='refund')=(original_sale_id is not null)),
 check((fee_status='estimated')=(fee_rate_bps is not null)),
 check(fee_status<>'estimated' or (entry_kind='sale' and shopify_fee=round((product_amount+shipping_amount+gst_amount+other_amount)*fee_rate_bps/10000,2))),
 check(entry_kind<>'sale' or (product_amount+shipping_amount+gst_amount+other_amount>0 and shopify_fee>=0)),
 check(entry_kind<>'refund' or (product_amount+shipping_amount+gst_amount+other_amount>0 and fee_status='actual')),
 check(entry_kind<>'platform_fee' or (product_amount=0 and shipping_amount=0 and gst_amount=0 and other_amount=0 and fee_status='actual' and shopify_fee<>0)),
 check((voided_at is null)=(voided_by is null))
);
create unique index community_gives_back_sales_ref_unique on public.community_gives_back_sales(lower(btrim(transaction_reference))) where voided_at is null;
create index community_gives_back_sales_date_idx on public.community_gives_back_sales(transaction_date,id) where voided_at is null;
create index community_gives_back_sales_refund_idx on public.community_gives_back_sales(original_sale_id) where voided_at is null;

-- Empty original scaffold becomes the monthly reconciliation ledger; receipts use a separate table.
alter table public.community_gives_back drop constraint community_gives_back_contribution_amount_check;
alter table public.community_gives_back
 add column sales_snapshot jsonb not null default '{}'::jsonb,
 add column source_reference text,
 add column recorded_by uuid references public.profiles(id),
 add column revision int not null default 1 check(revision>0),
 add column status text not null default 'pending' check(status in('pending','verified','rejected')),
 add column reviewed_by uuid references public.profiles(id),
 add column reviewed_at timestamptz,
 add column review_reason text,
 add constraint community_gives_back_month_check check(period_start=date_trunc('month',period_start::timestamp)::date and period_end=(period_start+interval '1 month - 1 day')::date),
 add constraint community_gives_back_month_record_check check(beneficiary is null and paid_at is null and recorded_by is not null and nullif(btrim(source_reference),'') is not null and (reviewed_by is null or reviewed_by<>recorded_by) and (status='pending' or (reviewed_by is not null and reviewed_at is not null))),
 add constraint community_gives_back_month_unique unique(period_start);
create table public.community_gives_back_beneficiaries(
 id uuid primary key default gen_random_uuid(), organisation_id uuid not null unique references public.community_rescue_organisations(id) on delete restrict,
 display_name text not null check(char_length(btrim(display_name)) between 1 and 160),
 purpose text not null check(char_length(btrim(purpose)) between 1 and 500),
 diligence_reference text not null check(char_length(btrim(diligence_reference)) between 1 and 1000),
 agreement_reference text not null check(char_length(btrim(agreement_reference)) between 1 and 1000),
 public_name_permission boolean not null check(public_name_permission),
 revision int not null default 1 check(revision>0), status text not null default 'pending' check(status in('pending','approved','rejected','suspended')),
 proposed_by uuid not null references public.profiles(id),proposed_at timestamptz not null default clock_timestamp(),
 reviewed_by uuid references public.profiles(id),reviewed_at timestamptz,review_reason text,
 check(reviewed_by is null or reviewed_by<>proposed_by),
 check(status not in('approved','suspended','rejected') or (reviewed_by is not null and reviewed_at is not null))
);
create table public.community_gives_back_transfers(
 id uuid primary key default gen_random_uuid(), beneficiary_id uuid not null references public.community_gives_back_beneficiaries(id) on delete restrict,
 beneficiary_name text not null,purpose text not null,actual_amount numeric(14,2) not null check(actual_amount>0),
 pledge_applied numeric(14,2) not null check(pledge_applied>=0 and pledge_applied<=actual_amount),
 paid_on date not null,receipt_reference text not null check(char_length(btrim(receipt_reference)) between 1 and 160),
 confirmation_reference text not null check(char_length(btrim(confirmation_reference)) between 1 and 1000),
 recorded_by uuid not null references public.profiles(id),recorded_at timestamptz not null default clock_timestamp(),
 revision int not null default 1 check(revision>0),status text not null default 'pending' check(status in('pending','verified','rejected','voided')),
 reviewed_by uuid references public.profiles(id),reviewed_at timestamptz,review_reason text,
 void_requested_by uuid references public.profiles(id),void_requested_at timestamptz,void_reason text,
 void_reviewed_by uuid references public.profiles(id),void_reviewed_at timestamptz,void_review_reason text,
 check(reviewed_by is null or reviewed_by<>recorded_by),check(void_reviewed_by is null or (void_reviewed_by<>void_requested_by and void_reviewed_by<>recorded_by)),
 check(status='pending' or (reviewed_by is not null and reviewed_at is not null)),check(status<>'voided' or void_reviewed_at is not null)
);
create unique index community_gives_back_receipt_unique on public.community_gives_back_transfers(lower(btrim(receipt_reference))) where status<>'voided';
create index community_gives_back_transfers_status_idx on public.community_gives_back_transfers(status,paid_on desc);

alter table public.community_gives_back_policy enable row level security;
alter table public.community_gives_back_sales enable row level security;
alter table public.community_gives_back_beneficiaries enable row level security;
alter table public.community_gives_back_transfers enable row level security;
revoke all on public.community_gives_back_policy,public.community_gives_back_sales,public.community_gives_back,public.community_gives_back_beneficiaries,public.community_gives_back_transfers from public,anon,authenticated;
grant select on public.community_gives_back_policy,public.community_gives_back_sales,public.community_gives_back,public.community_gives_back_beneficiaries,public.community_gives_back_transfers to service_role;

create function public.gives_back_assert_admin() returns void language plpgsql stable security definer set search_path=pg_catalog,public as $$
begin perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised';end if;end; $$;
create function public.gives_back_assert_open_month(p_date date) returns void language plpgsql stable security definer set search_path=pg_catalog,public as $$
begin if exists(select 1 from public.community_gives_back where period_start=date_trunc('month',p_date::timestamp)::date and status in('pending','verified')) then raise exception 'Month is locked for review or already verified';end if;end; $$;

create function public.admin_gives_back_add_sale(p_transaction_reference text,p_order_reference text,p_transaction_date date,p_entry_kind text,p_product numeric,p_shipping numeric,p_gst numeric,p_other numeric,p_fee_status text,p_fee_rate_bps int,p_actual_fee numeric,p_source_reference text,p_original_sale_id uuid default null) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); s public.community_gives_back_sales%rowtype; v_other record; v_fee numeric; v_id uuid; v_order text;
begin perform public.gives_back_assert_admin();
 if p_transaction_date is null or p_transaction_date>(now() at time zone 'Asia/Singapore')::date or p_entry_kind is null or p_entry_kind not in('sale','refund','platform_fee') or p_transaction_reference is null or char_length(btrim(p_transaction_reference)) not between 1 and 160 or p_order_reference is null or char_length(btrim(p_order_reference)) not between 1 and 120 or p_source_reference is null or char_length(btrim(p_source_reference)) not between 1 and 500 then raise exception 'Valid date, references and transaction type required';end if;
 if exists(select 1 from unnest(array[p_product,p_shipping,p_gst,p_other]) x where x is null or x<0 or x>999999999 or x<>round(x,2)) then raise exception 'Use non-negative SGD amounts to two decimal places';end if;
 if p_fee_status='estimated' then
  if p_entry_kind<>'sale' or p_fee_rate_bps is null or p_fee_rate_bps not between 0 and 10000 or p_actual_fee is not null then raise exception 'Estimated percentage is for a paid sale only';end if;
  v_fee:=round((p_product+p_shipping+p_gst+p_other)*p_fee_rate_bps/10000,2);
 elsif p_fee_status='actual' then
  if p_actual_fee is null or abs(p_actual_fee)>999999999 or p_actual_fee<>round(p_actual_fee,2) or p_fee_rate_bps is not null then raise exception 'Actual charge or credit required';end if;v_fee:=p_actual_fee;
 else raise exception 'Choose actual or estimated Shopify fee';end if;
 perform pg_advisory_xact_lock(hashtextextended('gives-back-ledger',0));
 perform public.gives_back_assert_open_month(p_transaction_date);
 v_order:=btrim(p_order_reference);
 if p_entry_kind='refund' then
  select * into s from public.community_gives_back_sales where id=p_original_sale_id and entry_kind='sale' and voided_at is null for update;
  if not found or p_transaction_date<s.transaction_date or lower(v_order)<>lower(s.order_reference) then raise exception 'Link refund to the original recorded paid transaction';end if;
  select coalesce(sum(product_amount),0) as product,coalesce(sum(shipping_amount),0) as shipping,coalesce(sum(gst_amount),0) as gst,coalesce(sum(other_amount),0) as other into v_other from public.community_gives_back_sales where original_sale_id=s.id and voided_at is null;
  if v_other.product+p_product>s.product_amount or v_other.shipping+p_shipping>s.shipping_amount or v_other.gst+p_gst>s.gst_amount or v_other.other+p_other>s.other_amount then raise exception 'Refund exceeds the recorded original sale';end if;
  v_order:=s.order_reference;
 elsif p_original_sale_id is not null then raise exception 'Only refunds link to an original sale';end if;
 insert into public.community_gives_back_sales(transaction_reference,order_reference,transaction_date,entry_kind,original_sale_id,product_amount,shipping_amount,gst_amount,other_amount,fee_status,fee_rate_bps,shopify_fee,source_reference,recorded_by)
 values(btrim(p_transaction_reference),v_order,p_transaction_date,p_entry_kind,p_original_sale_id,p_product,p_shipping,p_gst,p_other,p_fee_status,p_fee_rate_bps,v_fee,btrim(p_source_reference),a) returning id into v_id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'gives_back_sale',v_id,'recorded','SGD transaction recorded; '||p_fee_status||' fee');
 return v_id;
end; $$;
create function public.admin_gives_back_void_sale(p_id uuid,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); s public.community_gives_back_sales%rowtype;
begin perform public.gives_back_assert_admin();
 if p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Correction reason required';end if;
 perform pg_advisory_xact_lock(hashtextextended('gives-back-ledger',0));
 select * into s from public.community_gives_back_sales where id=p_id for update;
 if not found or s.voided_at is not null or s.recorded_by<>a then raise exception 'Only the recorder can void their open entry';end if;
 perform public.gives_back_assert_open_month(s.transaction_date);
 if exists(select 1 from public.community_gives_back_sales where original_sale_id=s.id and voided_at is null) then raise exception 'Void any linked open refunds before correcting the sale';end if;
 update public.community_gives_back_sales set voided_at=clock_timestamp(),voided_by=a,void_reason=btrim(p_reason) where id=s.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'gives_back_sale',s.id,'voided',btrim(p_reason));
end; $$;

create function public.gives_back_month_totals(p_month date) returns jsonb language sql stable security definer set search_path=pg_catalog,public as $$
with policy as(select * from public.community_gives_back_policy where singleton), tx as (
 select s.*,case when s.entry_kind='sale' then 1 when s.entry_kind='refund' then -1 else 0 end as sign,
 case when pol.effective_from is not null and ((s.entry_kind='sale' and s.transaction_date>=pol.effective_from) or (s.entry_kind='refund' and orig.transaction_date>=pol.effective_from)) then true else false end as eligible,
 pol.contribution_rate_bps
 from public.community_gives_back_sales s left join public.community_gives_back_sales orig on orig.id=s.original_sale_id cross join policy pol
 where s.voided_at is null and s.transaction_date>=p_month and s.transaction_date<(p_month+interval '1 month')::date
), agg as (
 select count(*) as entries, count(*) filter(where entry_kind='sale') as sale_count,count(*) filter(where entry_kind='refund') as refund_count,
 coalesce(sum(product_amount) filter(where entry_kind='sale'),0) as product_sales,coalesce(sum(product_amount) filter(where entry_kind='refund'),0) as product_refunds,
 coalesce(sum(sign*product_amount),0) as net_product_sales,coalesce(sum(sign*shipping_amount),0) as net_shipping,
 coalesce(sum(sign*gst_amount),0) as net_gst,coalesce(sum(sign*other_amount),0) as net_other,
 coalesce(sum(sign*(product_amount+shipping_amount+gst_amount+other_amount)),0) as net_customer_payments,
 coalesce(sum(shopify_fee) filter(where fee_status='actual'),0) as actual_shopify_fees,coalesce(sum(shopify_fee) filter(where fee_status='estimated'),0) as estimated_shopify_fees,
 count(*) filter(where fee_status='estimated') as estimated_fee_entries,coalesce(sum(shopify_fee),0) as total_shopify_fees,
 coalesce(sum(sign*product_amount) filter(where eligible),0) as eligible_net_sales
 from tx
)
select to_jsonb(agg)||jsonb_build_object('preview_5pct',round(net_product_sales*0.05,2),'contribution_delta',round(eligible_net_sales*0.05,2),'net_product_sales_less_fees',net_product_sales-total_shopify_fees) from agg;
$$;
create function public.admin_gives_back_sales_month(p_month date,p_limit int default 100,p_offset int default 0) returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); result jsonb;
begin perform public.gives_back_assert_admin();
 if p_month is null or p_month<>date_trunc('month',p_month::timestamp)::date then raise exception 'Select a calendar month';end if;
 select jsonb_build_object('totals',public.gives_back_month_totals(p_month),'period',(select to_jsonb(g) from public.community_gives_back g where period_start=p_month),
 'transactions',coalesce((select jsonb_agg(to_jsonb(x) order by x.transaction_date desc,x.created_at desc) from (
 select s.*,s.recorded_by=a as own_entry from public.community_gives_back_sales s where s.transaction_date>=p_month and s.transaction_date<(p_month+interval '1 month')::date order by s.transaction_date desc,s.created_at desc,s.id limit greatest(1,least(coalesce(p_limit,100),100)) offset greatest(0,coalesce(p_offset,0))
 )x),'[]'::jsonb),'total_records',(select count(*) from public.community_gives_back_sales where transaction_date>=p_month and transaction_date<(p_month+interval '1 month')::date),
 'default_fee_rate_bps',(select default_fee_rate_bps from public.community_gives_back_policy where singleton)) into result;return result;
end; $$;

create function public.admin_gives_back_find_sales(p_order_reference text) returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare v jsonb;
begin perform public.gives_back_assert_admin();
 if p_order_reference is null or char_length(btrim(p_order_reference)) not between 1 and 120 then raise exception 'Order reference required';end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.transaction_date desc),'[]'::jsonb) into v from (select id,transaction_reference,order_reference,transaction_date,product_amount,shipping_amount,gst_amount,other_amount from public.community_gives_back_sales where entry_kind='sale' and voided_at is null and lower(order_reference)=lower(btrim(p_order_reference)) order by transaction_date desc,id limit 100)x;return v;
end; $$;

create function public.admin_gives_back_submit_month(p_month date,p_source_reference text) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); pol public.community_gives_back_policy%rowtype; v public.community_gives_back%rowtype; t jsonb;
begin perform public.gives_back_assert_admin();perform pg_advisory_xact_lock(hashtextextended('gives-back-ledger',0));
 select * into pol from public.community_gives_back_policy where singleton for share;
 if not pol.enabled then raise exception 'Gives Back programme is not activated; sales recording is available';end if;
 if p_month is null or p_month<>date_trunc('month',p_month::timestamp)::date or p_month<date_trunc('month',pol.effective_from::timestamp)::date or (p_month+interval '1 month')::date>(now() at time zone 'Asia/Singapore')::date or p_source_reference is null or char_length(btrim(p_source_reference)) not between 1 and 500 then raise exception 'Choose a completed eligible month and reconciliation report reference';end if;
 select * into v from public.community_gives_back where period_start=p_month for update;
 if found and (v.status<>'rejected' or v.recorded_by<>a) then raise exception 'Month already submitted or verified';end if;
 t:=public.gives_back_month_totals(p_month);
 if v.id is null then
  insert into public.community_gives_back(period_start,period_end,contribution_amount,sales_snapshot,source_reference,recorded_by) values(p_month,(p_month+interval '1 month - 1 day')::date,(t->>'contribution_delta')::numeric,t,btrim(p_source_reference),a) returning * into v;
 else
  update public.community_gives_back set revision=revision+1,status='pending',contribution_amount=(t->>'contribution_delta')::numeric,sales_snapshot=t,source_reference=btrim(p_source_reference),reviewed_by=null,reviewed_at=null,review_reason=null where id=v.id returning * into v;
 end if;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'gives_back_month',v.id,'submitted','Reconciled monthly sales and fees; revision '||v.revision);
 return v.id;
end; $$;
create function public.admin_gives_back_review_month(p_id uuid,p_revision int,p_approve boolean,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); v public.community_gives_back%rowtype; pol public.community_gives_back_policy%rowtype;
begin perform public.gives_back_assert_admin();perform pg_advisory_xact_lock(hashtextextended('gives-back-ledger',0));
 select * into pol from public.community_gives_back_policy where singleton for share;
 if not pol.enabled then raise exception 'Gives Back programme is not activated';end if;
 if p_approve is null or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required';end if;
 select * into v from public.community_gives_back where id=p_id for update;
 if not found or v.status<>'pending' or v.revision is distinct from p_revision then raise exception 'Pending reconciliation changed or unavailable';end if;
 if v.recorded_by=a or exists(select 1 from public.community_gives_back_sales s where s.transaction_date between v.period_start and v.period_end and (s.recorded_by=a or s.voided_by=a)) then raise exception 'Independent Admin review required';end if;
 if p_approve and exists(select 1 from generate_series(date_trunc('month',pol.effective_from::timestamp),v.period_start::timestamp-interval '1 month',interval '1 month') m where not exists(select 1 from public.community_gives_back g where g.period_start=m::date and g.status='verified')) then raise exception 'Verify earlier eligible months first, including zero-sales months';end if;
 if p_approve and v.sales_snapshot is distinct from public.gives_back_month_totals(v.period_start) then raise exception 'Sales changed; reject and reconcile again';end if;
 update public.community_gives_back set status=case when p_approve then 'verified' else 'rejected' end,reviewed_by=a,reviewed_at=clock_timestamp(),review_reason=btrim(p_reason) where id=v.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'gives_back_month',v.id,case when p_approve then 'verified' else 'rejected' end,btrim(p_reason));
end; $$;

create function public.admin_gives_back_propose_beneficiary(p_org_id uuid,p_purpose text,p_diligence_ref text,p_agreement_ref text,p_public_permission boolean) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); o public.community_rescue_organisations%rowtype; b public.community_gives_back_beneficiaries%rowtype;
begin perform public.gives_back_assert_admin();
 if p_public_permission is distinct from true or p_purpose is null or char_length(btrim(p_purpose)) not between 1 and 500 or p_diligence_ref is null or char_length(btrim(p_diligence_ref)) not between 1 and 1000 or p_agreement_ref is null or char_length(btrim(p_agreement_ref)) not between 1 and 1000 then raise exception 'Document official beneficiary identity, permitted use, written arrangement and public name permission';end if;
 select * into o from public.community_rescue_organisations where id=p_org_id and active for share;
 if not found or exists(select 1 from public.community_rescue_representatives r where r.organisation_id=p_org_id and r.member_id=a and r.status='approved') then raise exception 'Eligible organisation and independent preparation required';end if;
 select * into b from public.community_gives_back_beneficiaries where organisation_id=o.id for update;
 if found then
  if b.proposed_by<>a or b.status not in('rejected','suspended') then raise exception 'Beneficiary already submitted or approved';end if;
  update public.community_gives_back_beneficiaries set revision=revision+1,status='pending',display_name=o.name,purpose=btrim(p_purpose),diligence_reference=btrim(p_diligence_ref),agreement_reference=btrim(p_agreement_ref),public_name_permission=true,proposed_at=clock_timestamp(),reviewed_by=null,reviewed_at=null,review_reason=null where id=b.id returning * into b;
 else
  insert into public.community_gives_back_beneficiaries(organisation_id,display_name,purpose,diligence_reference,agreement_reference,public_name_permission,proposed_by) values(o.id,o.name,btrim(p_purpose),btrim(p_diligence_ref),btrim(p_agreement_ref),true,a) returning * into b;
 end if;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'gives_back_beneficiary',b.id,'submitted','Private verification and written-arrangement references recorded');
 return b.id;
end; $$;
create function public.admin_gives_back_review_beneficiary(p_id uuid,p_revision int,p_decision text,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); b public.community_gives_back_beneficiaries%rowtype;
begin perform public.gives_back_assert_admin();perform pg_advisory_xact_lock(hashtextextended('gives-back-ledger',0));
 if p_decision is null or p_decision not in('approved','rejected','suspended') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required';end if;
 select * into b from public.community_gives_back_beneficiaries where id=p_id for update;
 if not found or b.revision is distinct from p_revision or not ((b.status='pending' and p_decision in('approved','rejected')) or (b.status='approved' and p_decision='suspended')) then raise exception 'Beneficiary review unavailable';end if;
 if a=b.proposed_by or exists(select 1 from public.community_rescue_representatives r where r.organisation_id=b.organisation_id and r.member_id=a and r.status='approved') then raise exception 'Independent Admin review required';end if;
 if p_decision='approved' and not exists(select 1 from public.community_rescue_organisations where id=b.organisation_id and active) then raise exception 'Verify active organisation first';end if;
 update public.community_gives_back_beneficiaries set status=p_decision,reviewed_by=a,reviewed_at=clock_timestamp(),review_reason=btrim(p_reason) where id=b.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'gives_back_beneficiary',b.id,p_decision,btrim(p_reason));
end; $$;

create function public.gives_back_balances() returns jsonb language sql stable security definer set search_path=pg_catalog,public as $$
with s as(select coalesce(sum(contribution_amount),0) as cumulative_delta from public.community_gives_back where status='verified'),
 t as(select coalesce(sum(actual_amount),0) as actual_paid,coalesce(sum(pledge_applied),0) as pledge_paid from public.community_gives_back_transfers where status='verified')
select jsonb_build_object('cumulative_calculated_delta',s.cumulative_delta,'calculated_target',greatest(0,s.cumulative_delta),'verified_paid',t.actual_paid,'applied_to_pledge',t.pledge_paid,'extra_giving',t.actual_paid-t.pledge_paid,'remaining_calculated',greatest(0,s.cumulative_delta-t.pledge_paid),'over_target_no_clawback',greatest(0,t.pledge_paid-greatest(0,s.cumulative_delta))) from s cross join t;
$$;
create function public.admin_gives_back_record_transfer(p_id uuid,p_beneficiary_id uuid,p_actual_amount numeric,p_pledge_applied numeric,p_paid_on date,p_receipt_ref text,p_confirmation_ref text) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); pol public.community_gives_back_policy%rowtype; b public.community_gives_back_beneficiaries%rowtype; t public.community_gives_back_transfers%rowtype;
begin perform public.gives_back_assert_admin();perform pg_advisory_xact_lock(hashtextextended('gives-back-ledger',0));
 select * into pol from public.community_gives_back_policy where singleton for share;
 if not pol.enabled then raise exception 'Gives Back programme is not activated';end if;
 if p_actual_amount is null or p_actual_amount<=0 or p_actual_amount>999999999 or p_actual_amount<>round(p_actual_amount,2) or p_pledge_applied is null or p_pledge_applied<0 or p_pledge_applied>p_actual_amount or p_pledge_applied<>round(p_pledge_applied,2) or p_paid_on is null or p_paid_on<pol.effective_from or p_paid_on>(now() at time zone 'Asia/Singapore')::date or p_receipt_ref is null or char_length(btrim(p_receipt_ref)) not between 1 and 160 or p_confirmation_ref is null or char_length(btrim(p_confirmation_ref)) not between 1 and 1000 then raise exception 'Valid actual paid amount, allocation, date and receipt confirmation required';end if;
 select * into b from public.community_gives_back_beneficiaries where id=p_beneficiary_id and status='approved' for share;
 if not found or not exists(select 1 from public.community_rescue_organisations where id=b.organisation_id and active) or exists(select 1 from public.community_rescue_representatives r where r.organisation_id=b.organisation_id and r.member_id=a and r.status='approved') then raise exception 'Approved beneficiary and independent record required';end if;
 if p_id is null then
  insert into public.community_gives_back_transfers(beneficiary_id,beneficiary_name,purpose,actual_amount,pledge_applied,paid_on,receipt_reference,confirmation_reference,recorded_by) values(b.id,b.display_name,b.purpose,p_actual_amount,p_pledge_applied,p_paid_on,btrim(p_receipt_ref),btrim(p_confirmation_ref),a) returning * into t;
 else select * into t from public.community_gives_back_transfers where id=p_id for update;
  if not found or t.recorded_by<>a or t.status<>'rejected' then raise exception 'Transfer unavailable for correction';end if;
  update public.community_gives_back_transfers set beneficiary_id=b.id,beneficiary_name=b.display_name,purpose=b.purpose,actual_amount=p_actual_amount,pledge_applied=p_pledge_applied,paid_on=p_paid_on,receipt_reference=btrim(p_receipt_ref),confirmation_reference=btrim(p_confirmation_ref),revision=revision+1,status='pending',reviewed_by=null,reviewed_at=null,review_reason=null where id=t.id returning * into t;
 end if;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'gives_back_transfer',t.id,'submitted','Actual external transfer evidence recorded; no payment initiated');return t.id;
end; $$;
create function public.admin_gives_back_review_transfer(p_id uuid,p_revision int,p_approve boolean,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); t public.community_gives_back_transfers%rowtype; b public.community_gives_back_beneficiaries%rowtype;
begin perform public.gives_back_assert_admin();perform pg_advisory_xact_lock(hashtextextended('gives-back-ledger',0));
 if not exists(select 1 from public.community_gives_back_policy where singleton and enabled) then raise exception 'Gives Back programme is not activated';end if;
 if p_approve is null or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required';end if;
 select * into t from public.community_gives_back_transfers where id=p_id for update;
 if not found or t.status<>'pending' or t.revision is distinct from p_revision then raise exception 'Transfer review unavailable';end if;
 select * into b from public.community_gives_back_beneficiaries where id=t.beneficiary_id;
 if a=t.recorded_by or exists(select 1 from public.community_rescue_representatives r where r.organisation_id=b.organisation_id and r.member_id=a and r.status='approved') then raise exception 'Independent Admin review required';end if;
 if p_approve and (b.status<>'approved' or not b.public_name_permission or not exists(select 1 from public.community_rescue_organisations where id=b.organisation_id and active)) then raise exception 'Beneficiary must be approved and active';end if;
 if p_approve and t.pledge_applied>(public.gives_back_balances()->>'remaining_calculated')::numeric then raise exception 'Applied amount exceeds verified calculated pledge; reconcile sales or record the excess as voluntary extra giving';end if;
 update public.community_gives_back_transfers set status=case when p_approve then 'verified' else 'rejected' end,reviewed_by=a,reviewed_at=clock_timestamp(),review_reason=btrim(p_reason) where id=t.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'gives_back_transfer',t.id,case when p_approve then 'verified' else 'rejected' end,btrim(p_reason));
end; $$;
create function public.admin_gives_back_request_transfer_void(p_id uuid,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); t public.community_gives_back_transfers%rowtype;
begin perform public.gives_back_assert_admin();perform pg_advisory_xact_lock(hashtextextended('gives-back-ledger',0));
 if p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Correction reason required';end if;
 select * into t from public.community_gives_back_transfers where id=p_id for update;
 if not found or t.status<>'verified' or t.recorded_by<>a or (t.void_requested_at is not null and t.void_reviewed_at is null) then raise exception 'Only original recorder may request correction of a verified transfer';end if;
 update public.community_gives_back_transfers set void_requested_by=a,void_requested_at=clock_timestamp(),void_reason=btrim(p_reason),void_reviewed_by=null,void_reviewed_at=null,void_review_reason=null where id=t.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'gives_back_transfer',t.id,'correction_requested',btrim(p_reason));
end; $$;
create function public.admin_gives_back_review_transfer_void(p_id uuid,p_approve boolean,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); t public.community_gives_back_transfers%rowtype; b public.community_gives_back_beneficiaries%rowtype;
begin perform public.gives_back_assert_admin();perform pg_advisory_xact_lock(hashtextextended('gives-back-ledger',0));
 if p_approve is null or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required';end if;
 select * into t from public.community_gives_back_transfers where id=p_id for update;
 if not found or t.status<>'verified' or t.void_requested_at is null or t.void_reviewed_at is not null then raise exception 'Correction request unavailable';end if;
 select * into b from public.community_gives_back_beneficiaries where id=t.beneficiary_id;
 if a in(t.recorded_by,t.void_requested_by) or exists(select 1 from public.community_rescue_representatives r where r.organisation_id=b.organisation_id and r.member_id=a and r.status='approved') then raise exception 'Independent Admin review required';end if;
 update public.community_gives_back_transfers set status=case when p_approve then 'voided' else status end,void_reviewed_by=a,void_reviewed_at=clock_timestamp(),void_review_reason=btrim(p_reason) where id=t.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'gives_back_transfer',t.id,case when p_approve then 'record_voided' else 'correction_rejected' end,btrim(p_reason));
end; $$;

create function public.admin_gives_back_overview() returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); v jsonb;
begin perform public.gives_back_assert_admin();
 select jsonb_build_object('policy',(select to_jsonb(p) from public.community_gives_back_policy p where singleton),'balances',public.gives_back_balances(),
 'periods',coalesce((select jsonb_agg(to_jsonb(g) order by g.period_start desc) from public.community_gives_back g),'[]'::jsonb),
 'beneficiaries',coalesce((select jsonb_agg(to_jsonb(x) order by x.display_name) from (select b.*,b.proposed_by=a as own_record,o.active as directory_active from public.community_gives_back_beneficiaries b join public.community_rescue_organisations o on o.id=b.organisation_id)x),'[]'::jsonb),
 'transfers',coalesce((select jsonb_agg(to_jsonb(x) order by x.paid_on desc,x.recorded_at desc) from (select t.*,t.recorded_by=a as own_record from public.community_gives_back_transfers t order by paid_on desc,recorded_at desc limit 200)x),'[]'::jsonb),
 'directory',coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'name',o.name,'website_url',o.website_url) order by o.name) from public.community_rescue_organisations o where o.active),'[]'::jsonb)) into v;return v;
end; $$;
create function public.community_gives_back_public() returns jsonb language sql stable security definer set search_path=pg_catalog,public as $$
select jsonb_build_object('enabled',p.enabled,'rate_percent',p.contribution_rate_bps/100.0,'effective_from',case when p.enabled then p.effective_from end,
 'verified_paid_total',case when p.enabled then coalesce((select sum(actual_amount) from public.community_gives_back_transfers where status='verified'),0) else null end,
 'contributions',case when p.enabled then coalesce((select jsonb_agg(to_jsonb(x) order by x.paid_on desc) from (select beneficiary_name,purpose,actual_amount,paid_on from public.community_gives_back_transfers where status='verified' order by paid_on desc,id limit 100)x),'[]'::jsonb) else '[]'::jsonb end)
 from public.community_gives_back_policy p where singleton;
$$;

-- Private request helpers cannot be called by API roles. Public read intentionally exposes only verified receipts and commitment rate.
revoke all on function public.gives_back_assert_admin(),public.gives_back_assert_open_month(date),public.gives_back_month_totals(date),public.gives_back_balances() from public,anon,authenticated,service_role;
revoke all on function public.community_gives_back_public() from public,anon,authenticated,service_role;
grant execute on function public.community_gives_back_public() to anon,authenticated;
revoke all on function public.admin_gives_back_add_sale(text,text,date,text,numeric,numeric,numeric,numeric,text,integer,numeric,text,uuid),public.admin_gives_back_void_sale(uuid,text),public.admin_gives_back_sales_month(date,integer,integer),public.admin_gives_back_find_sales(text),public.admin_gives_back_submit_month(date,text),public.admin_gives_back_review_month(uuid,integer,boolean,text),public.admin_gives_back_propose_beneficiary(uuid,text,text,text,boolean),public.admin_gives_back_review_beneficiary(uuid,integer,text,text),public.admin_gives_back_record_transfer(uuid,uuid,numeric,numeric,date,text,text),public.admin_gives_back_review_transfer(uuid,integer,boolean,text),public.admin_gives_back_request_transfer_void(uuid,text),public.admin_gives_back_review_transfer_void(uuid,boolean,text),public.admin_gives_back_overview() from public,anon,authenticated,service_role;
grant execute on function public.admin_gives_back_add_sale(text,text,date,text,numeric,numeric,numeric,numeric,text,integer,numeric,text,uuid),public.admin_gives_back_void_sale(uuid,text),public.admin_gives_back_sales_month(date,integer,integer),public.admin_gives_back_find_sales(text),public.admin_gives_back_submit_month(date,text),public.admin_gives_back_review_month(uuid,integer,boolean,text),public.admin_gives_back_propose_beneficiary(uuid,text,text,text,boolean),public.admin_gives_back_review_beneficiary(uuid,integer,text,text),public.admin_gives_back_record_transfer(uuid,uuid,numeric,numeric,date,text,text),public.admin_gives_back_review_transfer(uuid,integer,boolean,text),public.admin_gives_back_request_transfer_void(uuid,text),public.admin_gives_back_review_transfer_void(uuid,boolean,text),public.admin_gives_back_overview() to authenticated;

-- Actual fee reconciliation migration
alter table public.community_gives_back_sales add column fee_confirmation_reference text,add column fee_confirmed_at timestamptz,
 add constraint community_gives_back_actual_fee_confirmation check(fee_confirmed_at is null or (fee_status='actual' and nullif(btrim(fee_confirmation_reference),'') is not null));
create function public.admin_gives_back_confirm_actual_fee(p_id uuid,p_actual_fee numeric,p_reference text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); s public.community_gives_back_sales%rowtype;
begin perform public.gives_back_assert_admin();
 if p_actual_fee is null or p_actual_fee<0 or p_actual_fee>999999999 or p_actual_fee<>round(p_actual_fee,2) or p_reference is null or char_length(btrim(p_reference)) not between 1 and 500 then raise exception 'Actual SGD fee and Shopify statement reference required';end if;
 perform pg_advisory_xact_lock(hashtextextended('gives-back-ledger',0));
 select * into s from public.community_gives_back_sales where id=p_id for update;
 if not found or s.voided_at is not null or s.entry_kind<>'sale' or s.fee_status<>'estimated' or s.recorded_by<>a then raise exception 'Only the original recorder may reconcile an open estimated fee';end if;
 perform public.gives_back_assert_open_month(s.transaction_date);
 update public.community_gives_back_sales set shopify_fee=p_actual_fee,fee_status='actual',fee_rate_bps=null,fee_confirmation_reference=btrim(p_reference),fee_confirmed_at=clock_timestamp() where id=s.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'gives_back_sale',s.id,'actual_fee_confirmed','Estimated SGD '||s.shopify_fee||' at '||s.fee_rate_bps||' bps replaced with actual SGD '||p_actual_fee);
end; $$;
revoke all on function public.admin_gives_back_confirm_actual_fee(uuid,numeric,text) from public,anon,authenticated,service_role;
grant execute on function public.admin_gives_back_confirm_actual_fee(uuid,numeric,text) to authenticated;