-- =====================================================================
--  تحديث: الأصناف بوحداتها + البيع بالكسور + الخصومات + الهدايا والتذوق + العروض
--         + الجرد والعجز + مرتجع المشتريات + رقم المستند
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run
--  آمن: مش بيمسح أي بيانات، وينفع يتشغل أكتر من مرة. محتاج 07 يكون اتشغل قبله.
-- =====================================================================

-- ============================ الأصناف: كود وتصنيف ووحدة وعدد قطع لكل صنف ============================
alter table public.products
  add column if not exists code       text,
  add column if not exists category   text not null default '',
  add column if not exists unit_name  text not null default 'باكتة',
  add column if not exists piece_name text not null default 'ظرف',
  add column if not exists pieces     integer,
  add column if not exists weight     numeric(10,3),
  add column if not exists is_gift    boolean not null default false;
update public.products set pieces = public.pack_size() where pieces is null;
alter table public.products alter column pieces set not null;
do $$ begin
  alter table public.products add constraint products_pieces_chk check (pieces between 1 and 100000);
exception when duplicate_object then null; end $$;
create unique index if not exists products_code_uq on public.products(code) where code is not null and code <> '';

-- عدد القطع في وحدة الصنف
create or replace function public.ppu(p_product text) returns integer
language sql stable security definer set search_path = public as $$
  select coalesce((select pieces from public.products where id = p_product), public.pack_size());
$$;

-- عدد القطع مينفعش يتغير بعد ما الصنف يبقى ليه حركة
create or replace function public.guard_product_pieces() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.pieces is distinct from old.pieces and (
       exists (select 1 from public.stock_moves where product_id = old.id)
    or exists (select 1 from public.invoice_items where product_id = old.id)
    or exists (select 1 from public.warehouse_stock where product_id = old.id and qty <> 0)
    or exists (select 1 from public.van_stock where product_id = old.id and qty <> 0)) then
    raise exception 'مينفعش تغيّر عدد القطع في وحدة «%» بعد ما بقى ليه حركة. اعمل صنف جديد بالوحدة الجديدة.', old.short;
  end if;
  if tg_op = 'INSERT' and new.pieces is null then new.pieces := public.pack_size(); end if;
  return new;
end $$;
drop trigger if exists products_pieces_guard on public.products;
create trigger products_pieces_guard before insert or update on public.products for each row execute function public.guard_product_pieces();

-- تحويل كمية بالوحدة (ممكن بكسور) لقطع، مع التأكد إنها رقم صحيح من القطع
create or replace function public.to_pieces(p_product text, p_units numeric, p_pieces numeric default 0)
returns integer language plpgsql stable security definer set search_path = public as $$
declare v_ppu int := public.ppu(p_product); v numeric;
begin
  v := coalesce(p_units, 0) * v_ppu + coalesce(p_pieces, 0);
  if abs(v - round(v)) > 0.0001 then
    raise exception 'الكمية لازم تبقى بعدد صحيح من القطع (أقل كسر %)', trim_scale(round(1::numeric / v_ppu, 4));
  end if;
  return round(v)::int;
end $$;

-- عرض كمية بوحدة الصنف: «3 كيلو + 50 ظرف»
create or replace function public.fmt_pq(p_product text, p_q bigint) returns text
language sql stable security definer set search_path = public as $$
  select case
    when coalesce(p_q, 0) = 0 then '0'
    when p_q % p.pieces = 0 then (p_q / p.pieces) || ' ' || p.unit_name
    when p_q < p.pieces then p_q || ' ' || p.piece_name
    else (p_q / p.pieces) || ' ' || p.unit_name || ' + ' || (p_q % p.pieces) || ' ' || p.piece_name end
  from public.products p where p.id = p_product;
$$;

-- ============================ حركات المخزون: أنواع جديدة + رقم المستند ============================
alter table public.stock_moves drop constraint if exists stock_moves_type_check;
alter table public.stock_moves add constraint stock_moves_type_check
  check (type in ('opening', 'receipt', 'load', 'unload', 'sale', 'bonus', 'tasting', 'gift', 'offer', 'return', 'count', 'purchase_return'));
alter table public.stock_moves drop constraint if exists stock_moves_from_kind_check;
alter table public.stock_moves add constraint stock_moves_from_kind_check check (from_kind in ('warehouse', 'van', 'customer', 'supplier', 'count'));
alter table public.stock_moves drop constraint if exists stock_moves_to_kind_check;
alter table public.stock_moves add constraint stock_moves_to_kind_check check (to_kind in ('warehouse', 'van', 'customer', 'supplier', 'count'));
alter table public.stock_moves add column if not exists doc_no text;
alter table public.batches add column if not exists doc_no text;
alter table public.batches add column if not exists supplier_id uuid references public.suppliers(id) on delete set null;

-- ============================ الفواتير: كسور + خصومات + أنواع السطور ============================
alter table public.invoice_items alter column qty type numeric(12,3);
alter table public.invoice_items add column if not exists kind text not null default 'sale';
do $$ begin
  alter table public.invoice_items add constraint invoice_items_kind_chk check (kind in ('sale', 'tasting', 'gift', 'offer'));
exception when duplicate_object then null; end $$;
alter table public.invoices
  add column if not exists gross     numeric(12,2),
  add column if not exists discount  numeric(12,2) not null default 0,
  add column if not exists discounts jsonb not null default '[]'::jsonb,
  add column if not exists offers    jsonb not null default '[]'::jsonb;
update public.invoices set gross = total where gross is null;

alter table public.app_settings
  add column if not exists max_discount_pct numeric(5,2) not null default 5,
  add column if not exists discount_types   jsonb not null default '[{"key":"cash","name":"خصم نقدي"},{"key":"wholesale","name":"خصم جملة"},{"key":"cafe","name":"خصم بن قهاوي"},{"key":"other","name":"خصم آخر"}]'::jsonb;

-- حساب الخصم المسموح به (بيقلل الإيرادات)
do $$ declare g uuid; begin
  if not exists (select 1 from public.accounts where sys = 'sales_disc') then
    select id into g from public.accounts where code = '4' and is_group;
    insert into public.accounts (code, name, type, parent_id, sys) values ('4103', 'خصم مسموح به', 'revenue', g, 'sales_disc');
  end if;
  if not exists (select 1 from public.accounts where sys = 'count_diff') then
    select id into g from public.accounts where code = '4' and is_group;
    insert into public.accounts (code, name, type, parent_id, sys) values ('4104', 'فروق جرد محمّلة على المناديب', 'revenue', g, 'count_diff');
  end if;
end $$;

-- ============================ العروض ============================
-- الشرط: [{"pid": "...", "min": 2}] أو [{"category": "تلقيمة", "min": 2}] (الكمية بالوحدة)
-- المكافأة: [{"pid": "...", "pieces": 5}] (بالقطعة) • repeat = كل ما الكمية تتضاعف المكافأة تتضاعف
create table if not exists public.offers (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  conditions jsonb not null default '[]'::jsonb,
  rewards    jsonb not null default '[]'::jsonb,
  repeat     boolean not null default true,
  active     boolean not null default true,
  sort       integer not null default 0,
  created_at timestamptz not null default now()
);
alter table public.offers enable row level security;
drop policy if exists offers_select on public.offers;
create policy offers_select on public.offers for select to authenticated using (public.is_active_user());
drop policy if exists offers_admin on public.offers;
create policy offers_admin on public.offers for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant select, insert, update, delete on public.offers to authenticated;

-- ============================ البيع ============================
drop function if exists public.sell(uuid, jsonb, numeric);
drop function if exists public.create_invoice(uuid, jsonb);

-- سطور الفاتورة: [{pid, qty (بالوحدة وممكن كسور), bonus, tasting, gift (بالقطعة)}]
-- الخصومات: [{type, amount}] • العروض بتتحسب لوحدها
create or replace function public.create_invoice(p_customer uuid, p_items jsonb, p_discounts jsonb default '[]'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_prof  public.profiles;
  v_cust  public.customers;
  v_prod  public.products;
  v_set   public.app_settings;
  v_item  record;
  v_have  int;
  v_unit  numeric;
  v_gross numeric := 0;
  v_cost  numeric := 0;
  v_free  int := 0;
  v_fval  numeric := 0;
  v_disc  numeric := 0;
  v_dlist jsonb := '[]'::jsonb;
  v_inv   public.invoices;
  v_q     int; v_k text; v_n int;
  d jsonb; o public.offers; c jsonb; rw jsonb; v_times int; v_t int; v_sum numeric;
  v_applied jsonb := '[]'::jsonb; v_skipped jsonb := '[]'::jsonb;
begin
  select * into v_prof from public.profiles where id = auth.uid() and active;
  if not found then raise exception 'الحساب غير نشط أو غير مسجل'; end if;
  if v_prof.role = 'rep' and public.open_shift(v_prof.id) is null then raise exception 'دوس «بدء العمل» الأول عشان تقدر تبيع'; end if;
  if v_prof.role not in ('rep', 'admin') then raise exception 'غير مسموح'; end if;
  select * into v_set from public.app_settings where id = 1;

  select * into v_cust from public.customers where id = p_customer;
  if not found then raise exception 'من فضلك اختر العميل أولاً'; end if;
  if v_prof.role <> 'admin' and not (v_cust.route = any(v_prof.routes) or coalesce(v_cust.created_by = v_prof.id, false)) then
    raise exception 'هذا العميل ليس ضمن خطوط سيرك';
  end if;
  if exists (select 1 from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::numeric, 0) < 0 or coalesce((x->>'bonus')::numeric, 0) < 0
             or coalesce((x->>'tasting')::numeric, 0) < 0 or coalesce((x->>'gift')::numeric, 0) < 0) then
    raise exception 'الكمية لا يمكن أن تكون سالبة';
  end if;

  insert into public.invoices (rep_id, rep_name, customer_id, customer_name, route, comm_rate)
  values (v_prof.id, v_prof.name, v_cust.id, v_cust.shop, v_cust.route, v_prof.commission)
  returning * into v_inv;

  -- 1) سطور البيع والبونص والتذوق والهدايا
  for v_item in
    select x->>'pid' as pid, sum(coalesce((x->>'qty')::numeric, 0)) as qty, sum(coalesce((x->>'bonus')::numeric, 0))::int as bonus,
           sum(coalesce((x->>'tasting')::numeric, 0))::int as tasting, sum(coalesce((x->>'gift')::numeric, 0))::int as gift
      from jsonb_array_elements(p_items) x group by 1
  loop
    continue when v_item.qty + v_item.bonus + v_item.tasting + v_item.gift <= 0;
    select * into v_prod from public.products where id = v_item.pid;
    if not found then raise exception 'صنف غير موجود'; end if;
    v_q := public.to_pieces(v_prod.id, v_item.qty);
    select qty into v_have from public.van_stock where rep_id = v_prof.id and product_id = v_prod.id for update;
    if coalesce(v_have, 0) < v_q + v_item.bonus + v_item.tasting + v_item.gift then
      raise exception 'العربية مش فيها كفاية من %: محتاج % والمتاح %. اطلب تحميل.', v_prod.short,
        public.fmt_pq(v_prod.id, v_q + v_item.bonus + v_item.tasting + v_item.gift), public.fmt_pq(v_prod.id, coalesce(v_have, 0));
    end if;
    select (coalesce(c2.raw, 0) + coalesce(c2.pack, 0) * v_prod.pieces) / v_prod.pieces::numeric into v_unit from public.product_costs c2 where c2.product_id = v_prod.id;
    v_unit := coalesce(v_unit, 0);

    if v_item.qty > 0 or v_item.bonus > 0 then
      insert into public.invoice_items (invoice_id, product_id, name, qty, price, bonus, kind)
      values (v_inv.id, v_prod.id, v_prod.short, v_item.qty, v_prod.price, v_item.bonus, 'sale');
    end if;
    if v_item.tasting > 0 then
      insert into public.invoice_items (invoice_id, product_id, name, qty, price, bonus, kind) values (v_inv.id, v_prod.id, v_prod.short, 0, v_prod.price, v_item.tasting, 'tasting');
    end if;
    if v_item.gift > 0 then
      insert into public.invoice_items (invoice_id, product_id, name, qty, price, bonus, kind) values (v_inv.id, v_prod.id, v_prod.short, 0, v_prod.price, v_item.gift, 'gift');
    end if;
    update public.van_stock set qty = qty - (v_q + v_item.bonus + v_item.tasting + v_item.gift) where rep_id = v_prof.id and product_id = v_prod.id;
    foreach v_k in array array['sale', 'bonus', 'tasting', 'gift'] loop
      v_n := case v_k when 'sale' then v_q when 'bonus' then v_item.bonus when 'tasting' then v_item.tasting else v_item.gift end;
      if v_n > 0 then
        insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, invoice_id, by_user)
        values (v_k, v_prod.id, v_n, 'van', v_prof.id, 'customer', v_cust.id, v_inv.id, v_prof.id);
      end if;
    end loop;

    v_gross := v_gross + v_item.qty * v_prod.price;
    v_free  := v_free + v_item.bonus + v_item.tasting + v_item.gift;
    v_fval  := v_fval + (v_item.bonus + v_item.tasting + v_item.gift) * v_prod.price / v_prod.pieces::numeric;
    v_cost  := v_cost + (v_q + v_item.bonus + v_item.tasting + v_item.gift) * v_unit;
  end loop;

  if v_gross <= 0 then raise exception 'أدخل كمية لصنف واحد على الأقل (البونص والهدايا لازم يكونوا مع بيعة)'; end if;
  if v_fval > round(v_gross * coalesce(v_set.max_bonus_pct, 0) / 100, 2) + 0.005 then
    raise exception 'البونص والتذوق والهدايا أكبر من المسموح: قيمتهم % ج.م والحد الأقصى %%% من الفاتورة (% ج.م)', round(v_fval, 2), trim_scale(coalesce(v_set.max_bonus_pct, 0)), round(v_gross * coalesce(v_set.max_bonus_pct, 0) / 100, 2);
  end if;

  -- 2) الخصومات
  for d in select * from jsonb_array_elements(coalesce(p_discounts, '[]'::jsonb)) loop
    continue when coalesce((d->>'amount')::numeric, 0) = 0;
    if (d->>'amount')::numeric < 0 then raise exception 'الخصم مينفعش يكون بالسالب'; end if;
    v_disc := v_disc + round((d->>'amount')::numeric, 2);
    v_dlist := v_dlist || jsonb_build_object('type', d->>'type', 'name',
      coalesce((select t->>'name' from jsonb_array_elements(v_set.discount_types) t where t->>'key' = d->>'type'), d->>'type'), 'amount', round((d->>'amount')::numeric, 2));
  end loop;
  if v_disc > round(v_gross * coalesce(v_set.max_discount_pct, 0) / 100, 2) + 0.005 then
    raise exception 'الخصم أكبر من المسموح: % ج.م والحد الأقصى %%% من الفاتورة (% ج.م)', v_disc, trim_scale(coalesce(v_set.max_discount_pct, 0)), round(v_gross * coalesce(v_set.max_discount_pct, 0) / 100, 2);
  end if;

  -- 3) العروض التلقائية (من بضاعة العربية، ولو مش موجودة بتتسجل إنها اتفوّتت)
  for o in select * from public.offers where active order by sort, created_at loop
    v_times := null;
    for c in select * from jsonb_array_elements(o.conditions) loop
      select coalesce(sum(ii.qty), 0) into v_sum from public.invoice_items ii join public.products p on p.id = ii.product_id
       where ii.invoice_id = v_inv.id and ii.kind = 'sale'
         and ((c ? 'pid' and ii.product_id = c->>'pid') or (c ? 'category' and p.category = c->>'category'));
      v_t := floor(v_sum / greatest((c->>'min')::numeric, 0.001));
      v_times := least(coalesce(v_times, v_t), v_t);
    end loop;
    continue when coalesce(v_times, 0) < 1;
    if not o.repeat then v_times := 1; end if;
    for rw in select * from jsonb_array_elements(o.rewards) loop
      select * into v_prod from public.products where id = rw->>'pid';
      continue when not found;
      v_n := (rw->>'pieces')::int * v_times;
      select qty into v_have from public.van_stock where rep_id = v_prof.id and product_id = v_prod.id for update;
      if coalesce(v_have, 0) < v_n then
        v_skipped := v_skipped || jsonb_build_object('offer', o.name, 'product', v_prod.short, 'qty', public.fmt_pq(v_prod.id, v_n));
        continue;
      end if;
      select (coalesce(c2.raw, 0) + coalesce(c2.pack, 0) * v_prod.pieces) / v_prod.pieces::numeric into v_unit from public.product_costs c2 where c2.product_id = v_prod.id;
      insert into public.invoice_items (invoice_id, product_id, name, qty, price, bonus, kind) values (v_inv.id, v_prod.id, v_prod.short, 0, v_prod.price, v_n, 'offer');
      update public.van_stock set qty = qty - v_n where rep_id = v_prof.id and product_id = v_prod.id;
      insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, invoice_id, by_user, note)
      values ('offer', v_prod.id, v_n, 'van', v_prof.id, 'customer', v_cust.id, v_inv.id, v_prof.id, o.name);
      v_cost := v_cost + v_n * coalesce(v_unit, 0);
      v_free := v_free + v_n;
      v_applied := v_applied || jsonb_build_object('id', o.id, 'name', o.name, 'times', v_times, 'pid', v_prod.id, 'product', v_prod.short, 'pieces', v_n);
    end loop;
  end loop;

  update public.invoices
     set gross = round(v_gross, 2), discount = v_disc, discounts = v_dlist, offers = v_applied,
         total = round(v_gross - v_disc, 2), commission = round((v_gross - v_disc) * comm_rate / 100, 2),
         bonus_sachets = v_free, bonus_value = round(v_fval, 2)
   where id = v_inv.id
  returning * into v_inv;
  insert into public.invoice_costs (invoice_id, cost) values (v_inv.id, round(v_cost, 2));

  return jsonb_build_object('id', v_inv.id, 'no', v_inv.no, 'date', v_inv.created_at,
    'customerName', v_inv.customer_name, 'route', v_inv.route, 'gross', v_inv.gross, 'discount', v_inv.discount, 'discounts', v_inv.discounts,
    'total', v_inv.total, 'commission', v_inv.commission, 'bonusSachets', v_inv.bonus_sachets, 'bonusValue', v_inv.bonus_value,
    'offers', v_applied, 'skippedOffers', v_skipped);
end $$;

create or replace function public.sell(p_customer uuid, p_items jsonb, p_paid numeric default null, p_discounts jsonb default '[]'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v jsonb; v_paid numeric; v_lim numeric; v_bal numeric; v_inv uuid;
begin
  v := public.create_invoice(p_customer, p_items, p_discounts);
  v_inv := (v->>'id')::uuid;
  v_paid := round(coalesce(p_paid, (v->>'total')::numeric), 2);
  if v_paid < 0 then raise exception 'المدفوع مينفعش يكون بالسالب'; end if;
  if v_paid > 0 then
    insert into public.customer_payments (customer_id, amount, rep_id, invoice_id, at_sale, note)
    values (p_customer, v_paid, auth.uid(), v_inv, true, 'مع فاتورة #' || (v->>'no'));
  end if;
  v_bal := public.customer_balance(p_customer);
  select credit_limit into v_lim from public.customers where id = p_customer;
  if v_lim is not null and v_bal > v_lim + 0.005 then
    raise exception 'العميل كده هيعدّي حد الآجل بتاعه (% ج.م). رصيده هيبقى % ج.م. خلّيه يدفع أكتر أو كلّم الإدارة', v_lim, round(v_bal, 2);
  end if;
  return v || jsonb_build_object('paid', v_paid, 'balance', round(v_bal, 2));
end $$;

-- القيد: من حـ/ العملاء (الصافي) + حـ/ خصم مسموح به إلى حـ/ المبيعات (الإجمالي)
create or replace function public.post_invoice(p_invoice uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_inv public.invoices; v_cost numeric; v_had int; v_date date;
begin
  select * into v_inv from public.invoices where id = p_invoice;
  if not found or v_inv.pre_acc then return; end if;
  v_had := public.reverse_source('invoice', p_invoice, 'تعديل فاتورة #' || v_inv.no);
  v_date := case when v_had = 0 then (v_inv.created_at at time zone 'Africa/Cairo')::date else public.cairo_today() end;
  select cost into v_cost from public.invoice_costs where invoice_id = p_invoice;
  if coalesce(v_inv.total, 0) <= 0 and coalesce(v_inv.gross, 0) <= 0 then return; end if;
  perform public.post_entry(v_date, 'فاتورة #' || v_inv.no || ' — ' || coalesce(v_inv.customer_name, ''), 'invoice', p_invoice, jsonb_build_array(
    jsonb_build_object('sys', 'ar', 'dr', v_inv.total, 'party', v_inv.customer_id),
    jsonb_build_object('sys', 'sales_disc', 'dr', coalesce(v_inv.discount, 0)),
    jsonb_build_object('sys', 'sales', 'cr', coalesce(v_inv.gross, v_inv.total)),
    jsonb_build_object('sys', 'cogs', 'dr', coalesce(v_cost, 0)),
    jsonb_build_object('sys', 'inventory', 'cr', coalesce(v_cost, 0)),
    jsonb_build_object('sys', 'comm_exp', 'dr', coalesce(v_inv.commission, 0)),
    jsonb_build_object('sys', 'comm_payable', 'cr', coalesce(v_inv.commission, 0), 'party', v_inv.rep_id)));
end $$;

create or replace function public.cancel_invoice(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_inv public.invoices; it record; v_wh uuid;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  select * into v_inv from public.invoices where id = p_id for update;
  if not found then raise exception 'الفاتورة غير موجودة'; end if;
  update public.invoice_edit_requests
     set status = 'rejected', admin_note = 'الفاتورة اتلغت من الإدارة', decided_at = now(), decided_by = auth.uid()
   where invoice_id = p_id and status = 'pending';
  select id into v_wh from public.warehouses where active order by created_at limit 1;
  for it in select ii.product_id as pid, sum(round(ii.qty * p.pieces) + ii.bonus)::int as q
              from public.invoice_items ii join public.products p on p.id = ii.product_id where ii.invoice_id = p_id group by 1 loop
    continue when it.q <= 0;
    if v_inv.rep_id is not null then
      insert into public.van_stock (rep_id, product_id, qty) values (v_inv.rep_id, it.pid, it.q)
      on conflict (rep_id, product_id) do update set qty = public.van_stock.qty + excluded.qty;
      insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, invoice_id, by_user, note)
      values ('return', it.pid, it.q, 'customer', v_inv.customer_id, 'van', v_inv.rep_id, null, auth.uid(), 'إلغاء فاتورة #' || v_inv.no);
    else
      insert into public.warehouse_stock (warehouse_id, product_id, qty) values (v_wh, it.pid, it.q)
      on conflict (warehouse_id, product_id) do update set qty = public.warehouse_stock.qty + excluded.qty;
      insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, by_user, note)
      values ('return', it.pid, it.q, 'customer', v_inv.customer_id, 'warehouse', v_wh, auth.uid(), 'إلغاء فاتورة #' || v_inv.no);
    end if;
  end loop;
  delete from public.invoices where id = p_id;
end $$;

-- طلب تعديل: بيلمس سطور البيع بس (البونص والهدايا والعروض والخصم بيفضلوا زي ما هم)
create or replace function public.request_invoice_edit(p_invoice uuid, p_items jsonb, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_prof public.profiles; v_inv public.invoices; v_old jsonb; v_new jsonb; v_total numeric; v_id uuid;
begin
  select * into v_prof from public.profiles where id = auth.uid() and active;
  if not found then raise exception 'الحساب غير نشط أو غير مسجل'; end if;
  select * into v_inv from public.invoices where id = p_invoice;
  if not found then raise exception 'الفاتورة غير موجودة'; end if;
  if v_prof.role <> 'admin' and v_inv.rep_id is distinct from v_prof.id then raise exception 'تقدر تطلب تعديل على فواتيرك بس'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب التعديل'; end if;
  if exists (select 1 from public.invoice_edit_requests where invoice_id = p_invoice and status = 'pending') then
    raise exception 'فيه طلب تعديل على الفاتورة دي لسه مستني موافقة الإدارة';
  end if;
  if exists (select 1 from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::numeric, 0) < 0) then raise exception 'الكمية لا يمكن أن تكون سالبة'; end if;
  perform public.to_pieces(x->>'pid', (x->>'qty')::numeric) from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::numeric, 0) > 0;
  select coalesce(jsonb_agg(jsonb_build_object('pid', product_id, 'name', name, 'qty', trim_scale(qty), 'price', price) order by product_id desc), '[]')
    into v_old from public.invoice_items where invoice_id = p_invoice and kind = 'sale' and qty > 0;
  select coalesce(jsonb_agg(jsonb_build_object('pid', p.id, 'name', p.short, 'qty', trim_scale(q.qty), 'price', coalesce(oi.price, p.price)) order by p.id desc), '[]'),
         coalesce(sum(q.qty * coalesce(oi.price, p.price)), 0)
    into v_new, v_total
  from (select x->>'pid' as pid, sum((x->>'qty')::numeric) as qty from jsonb_array_elements(p_items) x group by 1) q
  join public.products p on p.id = q.pid
  left join public.invoice_items oi on oi.invoice_id = p_invoice and oi.product_id = q.pid and oi.kind = 'sale'
  where q.qty > 0;
  if v_new = v_old then raise exception 'مفيش أي تغيير عن الفاتورة الحالية'; end if;
  v_total := greatest(v_total - coalesce(v_inv.discount, 0), 0);
  insert into public.invoice_edit_requests (invoice_id, invoice_no, rep_id, rep_name, customer_name, reason, old_items, new_items, old_total, new_total)
  values (v_inv.id, v_inv.no, v_prof.id, v_prof.name, v_inv.customer_name, btrim(p_reason), v_old, v_new, v_inv.total, v_total)
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.decide_invoice_edit(p_request uuid, p_approve boolean, p_note text)
returns text language plpgsql security definer set search_path = public as $$
declare r public.invoice_edit_requests; v_inv public.invoices; it record; v_have int; v_unit numeric; v_delta numeric := 0;
        v_gross numeric; v_short text; v_d numeric; v_p int; v_disc numeric;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  select * into r from public.invoice_edit_requests where id = p_request for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  if r.status <> 'pending' then raise exception 'الطلب ده اتقرر قبل كده'; end if;
  if not p_approve then
    update public.invoice_edit_requests set status = 'rejected', admin_note = nullif(btrim(coalesce(p_note, '')), ''), decided_at = now(), decided_by = auth.uid() where id = p_request;
    return 'rejected';
  end if;
  select * into v_inv from public.invoices where id = r.invoice_id for update;
  if not found then raise exception 'الفاتورة دي اتلغت، مينفعش تتعدل'; end if;
  if v_inv.rep_id is null then raise exception 'المندوب بتاع الفاتورة دي اتحذف'; end if;

  if jsonb_array_length(r.new_items) = 0 then
    for it in select ii.product_id as pid, sum(round(ii.qty * p.pieces) + ii.bonus)::int as q
                from public.invoice_items ii join public.products p on p.id = ii.product_id where ii.invoice_id = v_inv.id group by 1 loop
      continue when it.q <= 0;
      insert into public.van_stock (rep_id, product_id, qty) values (v_inv.rep_id, it.pid, it.q)
      on conflict (rep_id, product_id) do update set qty = public.van_stock.qty + excluded.qty;
      insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, by_user, note)
      values ('return', it.pid, it.q, 'customer', v_inv.customer_id, 'van', v_inv.rep_id, auth.uid(), 'إلغاء فاتورة #' || v_inv.no || ' بطلب تعديل');
    end loop;
    update public.invoice_edit_requests set status = 'approved', admin_note = nullif(btrim(coalesce(p_note, '')), ''), decided_at = now(), decided_by = auth.uid() where id = p_request;
    delete from public.invoices where id = v_inv.id;
    return 'cancelled';
  end if;

  for it in
    select coalesce(n.pid, o.pid) as pid, coalesce(n.qty, 0) as new_qty, coalesce(o.qty, 0) as old_qty, n.price as new_price, n.name as new_name
    from (select x->>'pid' as pid, (x->>'qty')::numeric as qty, (x->>'price')::numeric as price, x->>'name' as name from jsonb_array_elements(r.new_items) x) n
    full join (select product_id as pid, sum(qty) as qty from public.invoice_items where invoice_id = v_inv.id and kind = 'sale' group by 1) o on o.pid = n.pid
  loop
    v_d := it.new_qty - it.old_qty;
    if v_d <> 0 then
      v_p := public.to_pieces(it.pid, abs(v_d));
      select qty into v_have from public.van_stock where rep_id = v_inv.rep_id and product_id = it.pid for update;
      select short into v_short from public.products where id = it.pid;
      if v_d > 0 and coalesce(v_have, 0) < v_p then
        raise exception 'عربية المندوب مش فيها كفاية: التعديل محتاج % زيادة من % والعربية فيها %', public.fmt_pq(it.pid, v_p), v_short, public.fmt_pq(it.pid, coalesce(v_have, 0));
      end if;
      if v_d > 0 then
        update public.van_stock set qty = qty - v_p where rep_id = v_inv.rep_id and product_id = it.pid;
      else
        insert into public.van_stock (rep_id, product_id, qty) values (v_inv.rep_id, it.pid, v_p)
        on conflict (rep_id, product_id) do update set qty = public.van_stock.qty + excluded.qty;
      end if;
      insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, invoice_id, by_user, note)
      values (case when v_d > 0 then 'sale' else 'return' end, it.pid, v_p,
              case when v_d > 0 then 'van' else 'customer' end, case when v_d > 0 then v_inv.rep_id else v_inv.customer_id end,
              case when v_d > 0 then 'customer' else 'van' end, case when v_d > 0 then v_inv.customer_id else v_inv.rep_id end,
              v_inv.id, auth.uid(), 'تعديل فاتورة #' || v_inv.no);
      select (coalesce(c.raw, 0) + coalesce(c.pack, 0) * public.ppu(it.pid)) / public.ppu(it.pid)::numeric into v_unit from public.product_costs c where c.product_id = it.pid;
      v_delta := v_delta + sign(v_d) * v_p * coalesce(v_unit, 0);
    end if;
    if exists (select 1 from public.invoice_items where invoice_id = v_inv.id and product_id = it.pid and kind = 'sale') then
      update public.invoice_items set qty = it.new_qty, price = coalesce(it.new_price, price) where invoice_id = v_inv.id and product_id = it.pid and kind = 'sale';
    elsif it.new_qty > 0 then
      insert into public.invoice_items (invoice_id, product_id, name, qty, price, kind) values (v_inv.id, it.pid, it.new_name, it.new_qty, it.new_price, 'sale');
    end if;
  end loop;
  delete from public.invoice_items where invoice_id = v_inv.id and qty = 0 and bonus = 0;

  update public.invoice_edit_requests set status = 'approved', admin_note = nullif(btrim(coalesce(p_note, '')), ''), decided_at = now(), decided_by = auth.uid() where id = p_request;
  select coalesce(sum(qty * price), 0) into v_gross from public.invoice_items where invoice_id = v_inv.id and kind = 'sale';
  v_disc := least(coalesce(v_inv.discount, 0), v_gross);
  update public.invoices set gross = round(v_gross, 2), discount = v_disc, total = round(v_gross - v_disc, 2),
    commission = round((v_gross - v_disc) * comm_rate / 100, 2) where id = v_inv.id;
  insert into public.invoice_costs (invoice_id, cost) values (v_inv.id, greatest(v_delta, 0))
  on conflict (invoice_id) do update set cost = greatest(public.invoice_costs.cost + v_delta, 0);
  return 'approved';
end $$;

-- ============================ المخزن والتحميل (بوحدة كل صنف + رقم المستند) ============================
-- السطور: [{pid, packets (بالوحدة وممكن كسور), sachets (قطع)}]
drop function if exists public.receive_stock(uuid, jsonb, text);
create or replace function public.receive_stock(p_warehouse uuid, p_items jsonb, p_note text default null, p_doc text default null)
returns void language plpgsql security definer set search_path = public as $$
declare it record; v_n int := 0; v_q int;
begin
  if not public.can_manage_wh(p_warehouse) then raise exception 'غير مسموح'; end if;
  if not exists (select 1 from public.warehouses where id = p_warehouse and active) then raise exception 'المخزن غير موجود'; end if;
  for it in select x->>'pid' as pid, sum(coalesce((x->>'packets')::numeric, 0)) as u, sum(coalesce((x->>'sachets')::numeric, 0)) as s from jsonb_array_elements(p_items) x group by 1 loop
    if not exists (select 1 from public.products where id = it.pid) then raise exception 'صنف غير موجود'; end if;
    v_q := public.to_pieces(it.pid, it.u, it.s);
    continue when v_q = 0;
    if v_q < 0 then raise exception 'الكمية لا يمكن أن تكون سالبة'; end if;
    insert into public.warehouse_stock (warehouse_id, product_id, qty) values (p_warehouse, it.pid, v_q)
    on conflict (warehouse_id, product_id) do update set qty = public.warehouse_stock.qty + excluded.qty;
    insert into public.stock_moves (type, product_id, qty, from_kind, to_kind, to_id, by_user, note, doc_no)
    values ('receipt', it.pid, v_q, 'supplier', 'warehouse', p_warehouse, auth.uid(), nullif(btrim(coalesce(p_note, '')), ''), nullif(btrim(coalesce(p_doc, '')), ''));
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'أدخل كمية لصنف واحد على الأقل'; end if;
end $$;

create or replace function public.request_load(p_warehouse uuid, p_items jsonb, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_prof public.profiles; v_items jsonb; v_id uuid;
begin
  select * into v_prof from public.profiles where id = auth.uid() and active and role = 'rep';
  if not found then raise exception 'طلب التحميل للمناديب بس'; end if;
  if not exists (select 1 from public.warehouses where id = p_warehouse and active) then raise exception 'اختار المخزن'; end if;
  if exists (select 1 from public.load_requests where rep_id = v_prof.id and status in ('pending', 'preparing')) then
    raise exception 'عندك طلب تحميل لسه متنفذش. استنى لما يتحمّل أو الغيه.';
  end if;
  perform public.to_pieces(x->>'pid', (x->>'packets')::numeric) from jsonb_array_elements(p_items) x where coalesce((x->>'packets')::numeric, 0) > 0;
  select coalesce(jsonb_agg(jsonb_build_object('pid', q.pid, 'name', p.short, 'packets', trim_scale(q.packets), 'unit', p.unit_name) order by p.sort, p.id), '[]')
    into v_items
  from (select x->>'pid' as pid, sum((x->>'packets')::numeric) as packets from jsonb_array_elements(p_items) x group by 1) q
  join public.products p on p.id = q.pid where q.packets > 0;
  if jsonb_array_length(v_items) = 0 then raise exception 'اكتب الكمية لصنف واحد على الأقل'; end if;
  insert into public.load_requests (rep_id, rep_name, warehouse_id, items, note)
  values (v_prof.id, v_prof.name, p_warehouse, v_items, nullif(btrim(coalesce(p_note, '')), ''))
  returning id into v_id;
  return v_id;
end $$;

drop function if exists public.load_van(uuid, uuid, jsonb, uuid, text);
create or replace function public.load_van(p_rep uuid, p_warehouse uuid, p_items jsonb, p_request uuid default null, p_note text default null, p_doc text default null)
returns void language plpgsql security definer set search_path = public as $$
declare it record; v_have int; v_loaded jsonb := '[]'; r public.load_requests; v_short text; v_q int;
begin
  if not public.can_manage_wh(p_warehouse) then raise exception 'غير مسموح'; end if;
  if not exists (select 1 from public.profiles where id = p_rep and role = 'rep') then raise exception 'المندوب غير موجود'; end if;
  if p_request is not null then
    select * into r from public.load_requests where id = p_request for update;
    if not found or r.rep_id <> p_rep then raise exception 'طلب التحميل غير موجود'; end if;
    if r.status not in ('pending', 'preparing') then raise exception 'الطلب ده اتقفل قبل كده'; end if;
  end if;
  for it in select x->>'pid' as pid, sum(coalesce((x->>'packets')::numeric, 0)) as u, sum(coalesce((x->>'sachets')::numeric, 0)) as s from jsonb_array_elements(p_items) x group by 1 loop
    select short into v_short from public.products where id = it.pid;
    if v_short is null then raise exception 'صنف غير موجود'; end if;
    v_q := public.to_pieces(it.pid, it.u, it.s);
    continue when v_q <= 0;
    select qty into v_have from public.warehouse_stock where warehouse_id = p_warehouse and product_id = it.pid for update;
    if coalesce(v_have, 0) < v_q then
      raise exception 'المخزن مش فيه كفاية من %: المطلوب % والمتاح %', v_short, public.fmt_pq(it.pid, v_q), public.fmt_pq(it.pid, coalesce(v_have, 0));
    end if;
    update public.warehouse_stock set qty = qty - v_q where warehouse_id = p_warehouse and product_id = it.pid;
    insert into public.van_stock (rep_id, product_id, qty) values (p_rep, it.pid, v_q)
    on conflict (rep_id, product_id) do update set qty = public.van_stock.qty + excluded.qty;
    insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, request_id, by_user, note, doc_no)
    values ('load', it.pid, v_q, 'warehouse', p_warehouse, 'van', p_rep, p_request, auth.uid(), nullif(btrim(coalesce(p_note, '')), ''), nullif(btrim(coalesce(p_doc, '')), ''));
    v_loaded := v_loaded || jsonb_build_object('pid', it.pid, 'name', v_short, 'sachets', v_q);
  end loop;
  if jsonb_array_length(v_loaded) = 0 then raise exception 'اكتب الكمية اللي اتحمّلت'; end if;
  if p_request is not null then
    update public.load_requests set status = 'loaded', loaded_items = v_loaded, keeper_note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), keeper_note),
      updated_at = now(), handled_by = auth.uid() where id = p_request;
  end if;
end $$;

create or replace function public.unload_van(p_rep uuid, p_warehouse uuid, p_items jsonb default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare it record; v_have int; v_n int := 0; v_short text;
begin
  if not public.can_manage_wh(p_warehouse) then raise exception 'غير مسموح'; end if;
  for it in
    select v.product_id as pid,
           case when p_items is null then v.qty
                else coalesce((select public.to_pieces(v.product_id, sum(coalesce((x->>'packets')::numeric, 0)), sum(coalesce((x->>'sachets')::numeric, 0)))
                                 from jsonb_array_elements(p_items) x where x->>'pid' = v.product_id), 0) end as q
      from public.van_stock v where v.rep_id = p_rep
  loop
    continue when it.q <= 0;
    select qty into v_have from public.van_stock where rep_id = p_rep and product_id = it.pid for update;
    select short into v_short from public.products where id = it.pid;
    if v_have < it.q then raise exception 'العربية فيها % بس من %', public.fmt_pq(it.pid, v_have), v_short; end if;
    update public.van_stock set qty = qty - it.q where rep_id = p_rep and product_id = it.pid;
    insert into public.warehouse_stock (warehouse_id, product_id, qty) values (p_warehouse, it.pid, it.q)
    on conflict (warehouse_id, product_id) do update set qty = public.warehouse_stock.qty + excluded.qty;
    insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, by_user, note)
    values ('unload', it.pid, it.q, 'van', p_rep, 'warehouse', p_warehouse, auth.uid(),
            coalesce(nullif(btrim(coalesce(p_note, '')), ''), case when p_items is null then 'تصفير العربية' else null end));
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'العربية فاضية أو مفيش كمية للتنزيل'; end if;
end $$;

-- ============================ قيمة المخزون والاستلام بالتكلفة (بقطع كل صنف) ============================
create or replace function public.unit_cost_piece(p_product text) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select (coalesce(c.raw, 0) + coalesce(c.pack, 0) * p.pieces) / p.pieces::numeric
                     from public.products p left join public.product_costs c on c.product_id = p.id where p.id = p_product), 0);
$$;
create or replace function public.stock_value() returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(q.qty * public.unit_cost_piece(q.product_id)), 0)
    from (select product_id, sum(qty) qty from (select product_id, qty from public.warehouse_stock union all select product_id, qty from public.van_stock) s group by product_id) q;
$$;
create or replace function public.trg_stock_receipt_post() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_val numeric; v_name text;
begin
  if new.type <> 'receipt' or coalesce(new.from_kind, '') <> 'supplier' or coalesce(current_setting('app.skip_inv_post', true), '') = 'on' then return new; end if;
  v_val := round(new.qty * public.unit_cost_piece(new.product_id), 2);
  if v_val <= 0 then return new; end if;
  select short into v_name from public.products where id = new.product_id;
  perform public.post_entry(public.cairo_today(), 'استلام بضاعة: ' || public.fmt_pq(new.product_id, new.qty::bigint) || ' ' || coalesce(v_name, '')
      || coalesce(' — مستند ' || new.doc_no, '') || coalesce(' — ' || new.note, ''), 'stock', null, jsonb_build_array(
    jsonb_build_object('sys', 'inventory', 'dr', v_val), jsonb_build_object('sys', 'grni', 'cr', v_val)));
  return new;
end $$;

-- دفعة شراء/إنتاج (بالوحدة وممكن كسور + رقم مستند + المورد)
drop function if exists public.add_purchase(text, integer, jsonb, text, boolean, uuid, uuid, uuid);
create or replace function public.add_purchase(p_product text, p_packets numeric, p_items jsonb, p_note text default null,
  p_update_cost boolean default true, p_warehouse uuid default null, p_pay_account uuid default null, p_supplier uuid default null, p_doc text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_ps int := public.ppu(p_product); v_q int;
  v_wh uuid := p_warehouse;
  v_have numeric; v_old jsonb; v_new jsonb := '[]'::jsonb; x jsonb; o jsonb;
  v_unit numeric; v_per_pack numeric; v_per_unit numeric; v_total numeric;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if coalesce(p_packets, 0) <= 0 then raise exception 'اكتب كمية صحيحة'; end if;
  if not exists (select 1 from public.products where id = p_product) then raise exception 'صنف غير موجود'; end if;
  v_q := public.to_pieces(p_product, p_packets);
  if v_wh is null then select id into v_wh from public.warehouses where active order by created_at limit 1; end if;
  p_items := coalesce(p_items, '[]'::jsonb);
  select coalesce(sum((e->>'amount')::numeric) filter (where coalesce(e->>'per', 'pack') = 'pack'), 0),
         coalesce(sum((e->>'amount')::numeric) filter (where e->>'per' = 'unit'), 0)
    into v_per_pack, v_per_unit from jsonb_array_elements(p_items) e;
  v_unit := v_per_pack + v_per_unit * v_ps;
  v_total := round(p_packets * v_unit, 2);

  if p_update_cost and jsonb_array_length(p_items) > 0 then
    select (coalesce((select sum(qty) from public.warehouse_stock where product_id = p_product), 0)
          + coalesce((select sum(qty) from public.van_stock where product_id = p_product), 0))::numeric / v_ps into v_have;
    v_have := greatest(coalesce(v_have, 0), 0);
    select coalesce(items, '[]'::jsonb) into v_old from public.product_costs where product_id = p_product;
    v_old := coalesce(v_old, '[]'::jsonb);
    for x in select * from jsonb_array_elements(p_items) loop
      select e into o from jsonb_array_elements(v_old) e where e->>'name' = x->>'name' and coalesce(e->>'per', 'pack') = coalesce(x->>'per', 'pack') limit 1;
      v_new := v_new || jsonb_build_object('name', x->>'name', 'per', coalesce(x->>'per', 'pack'), 'amount',
        round((v_have * coalesce((o->>'amount')::numeric, (x->>'amount')::numeric) + p_packets * (x->>'amount')::numeric) / (v_have + p_packets), 3));
    end loop;
    for o in select * from jsonb_array_elements(v_old) loop
      if not exists (select 1 from jsonb_array_elements(p_items) e where e->>'name' = o->>'name' and coalesce(e->>'per', 'pack') = coalesce(o->>'per', 'pack')) then
        v_new := v_new || o;
      end if;
    end loop;
    insert into public.product_costs (product_id, items) values (p_product, v_new)
    on conflict (product_id) do update set items = excluded.items;
  end if;

  perform set_config('app.skip_inv_post', 'on', true);
  insert into public.warehouse_stock (warehouse_id, product_id, qty) values (v_wh, p_product, v_q)
  on conflict (warehouse_id, product_id) do update set qty = public.warehouse_stock.qty + excluded.qty;
  insert into public.stock_moves (type, product_id, qty, from_kind, to_kind, to_id, by_user, note, doc_no)
  values ('receipt', p_product, v_q, 'supplier', 'warehouse', v_wh, auth.uid(), coalesce(nullif(p_note, ''), 'دفعة شراء / إنتاج'), nullif(btrim(coalesce(p_doc, '')), ''));
  perform set_config('app.skip_inv_post', 'off', true);
  insert into public.batches (product_id, kilos, packets, tier, pack, raw_kg, cost, note, warehouse_id, items, unit_cost, doc_no, supplier_id)
  values (p_product, 0, ceil(p_packets), null, v_per_unit, v_per_pack, v_total,
          coalesce(nullif(p_note, ''), 'دفعة شراء / إنتاج'), v_wh, p_items, round(v_unit, 3), nullif(btrim(coalesce(p_doc, '')), ''), p_supplier);
  if v_total > 0 then
    perform public.post_entry(public.cairo_today(), 'دفعة شراء/إنتاج: ' || public.fmt_pq(p_product, v_q) || ' ' || coalesce((select short from public.products where id = p_product), '')
        || coalesce(' — مستند ' || nullif(btrim(coalesce(p_doc, '')), ''), '') || coalesce(' — ' || nullif(p_note, ''), ''),
      'purchase', p_supplier, jsonb_build_array(
        jsonb_build_object('sys', 'inventory', 'dr', v_total),
        case when p_pay_account is not null then jsonb_build_object('acc', p_pay_account, 'cr', v_total)
             when p_supplier is not null then jsonb_build_object('sys', 'ap', 'cr', v_total, 'party', p_supplier)
             else jsonb_build_object('sys', 'grni', 'cr', v_total) end));
  end if;
end $$;

-- ============================ مرتجع المشتريات ============================
create or replace function public.return_purchase(p_warehouse uuid, p_items jsonb, p_supplier uuid default null, p_refund_account uuid default null,
  p_note text default null, p_doc text default null)
returns numeric language plpgsql security definer set search_path = public as $$
declare it record; v_q int; v_have int; v_val numeric := 0; v_short text; v_n int := 0; v_memo text;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  for it in select x->>'pid' as pid, sum(coalesce((x->>'packets')::numeric, 0)) as u, sum(coalesce((x->>'sachets')::numeric, 0)) as s from jsonb_array_elements(p_items) x group by 1 loop
    select short into v_short from public.products where id = it.pid;
    if v_short is null then raise exception 'صنف غير موجود'; end if;
    v_q := public.to_pieces(it.pid, it.u, it.s);
    continue when v_q <= 0;
    select qty into v_have from public.warehouse_stock where warehouse_id = p_warehouse and product_id = it.pid for update;
    if coalesce(v_have, 0) < v_q then raise exception 'المخزن فيه % بس من %', public.fmt_pq(it.pid, coalesce(v_have, 0)), v_short; end if;
    update public.warehouse_stock set qty = qty - v_q where warehouse_id = p_warehouse and product_id = it.pid;
    insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, by_user, note, doc_no)
    values ('purchase_return', it.pid, v_q, 'warehouse', p_warehouse, 'supplier', p_supplier, auth.uid(), nullif(btrim(coalesce(p_note, '')), ''), nullif(btrim(coalesce(p_doc, '')), ''));
    v_val := v_val + v_q * public.unit_cost_piece(it.pid);
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'اكتب الكمية المرتجعة'; end if;
  v_val := round(v_val, 2);
  v_memo := 'مرتجع مشتريات' || coalesce(' — مستند ' || nullif(btrim(coalesce(p_doc, '')), ''), '') || coalesce(' — ' || nullif(btrim(coalesce(p_note, '')), ''), '');
  if v_val > 0 then
    perform public.post_entry(public.cairo_today(), v_memo, 'purchase', p_supplier, jsonb_build_array(
      case when p_refund_account is not null then jsonb_build_object('acc', p_refund_account, 'dr', v_val)
           when p_supplier is not null then jsonb_build_object('sys', 'ap', 'dr', v_val, 'party', p_supplier)
           else jsonb_build_object('sys', 'grni', 'dr', v_val) end,
      jsonb_build_object('sys', 'inventory', 'cr', v_val)));
  end if;
  return v_val;
end $$;

-- ============================ الجرد والعجز ============================
create sequence if not exists public.stock_count_no_seq start 1;
create table if not exists public.stock_counts (
  id          uuid primary key default gen_random_uuid(),
  no          bigint not null unique default nextval('public.stock_count_no_seq'),
  created_at  timestamptz not null default now(),
  kind        text not null check (kind in ('warehouse', 'van')),
  loc_id      uuid not null,
  loc_name    text,
  by_user     uuid references public.profiles(id) on delete set null,
  note        text,
  charge_rep  boolean not null default false,
  lines       jsonb not null default '[]'::jsonb,   -- [{pid, name, book, actual, diff, cost, price}]
  short_cost  numeric(12,2) not null default 0,
  short_price numeric(12,2) not null default 0,
  over_cost   numeric(12,2) not null default 0
);
alter table public.stock_counts enable row level security;
drop policy if exists stock_counts_select on public.stock_counts;
create policy stock_counts_select on public.stock_counts for select to authenticated
  using (public.is_admin() or public.is_keeper() or public.is_accountant() or (kind = 'van' and loc_id = auth.uid()));
grant select on public.stock_counts to authenticated;

-- السطور: [{pid, packets, sachets}] = الكمية الفعلية اللي اتعدّت (الأصناف اللي مش مكتوبة مش بتتلمس)
-- العجز في العربية ممكن يتحمّل على المندوب بسعر البيع (بيتخصم من عهدته)
create or replace function public.stock_count(p_kind text, p_id uuid, p_items jsonb, p_note text default null, p_charge_rep boolean default true)
returns jsonb language plpgsql security definer set search_path = public as $$
declare it record; v_book int; v_act int; v_diff int; v_lines jsonb := '[]'; v_sc numeric := 0; v_sp numeric := 0; v_oc numeric := 0;
        v_p public.products; v_uc numeric; v_name text; v_id uuid; v_no bigint; v_charge boolean;
begin
  if p_kind not in ('warehouse', 'van') then raise exception 'نوع غير صحيح'; end if;
  if p_kind = 'warehouse' and not public.can_manage_wh(p_id) then raise exception 'غير مسموح'; end if;
  if p_kind = 'van' and not (public.is_admin() or public.is_keeper()) then raise exception 'غير مسموح'; end if;
  v_charge := p_kind = 'van' and coalesce(p_charge_rep, false);
  v_name := case when p_kind = 'warehouse' then (select name from public.warehouses where id = p_id) else (select name from public.profiles where id = p_id) end;
  if v_name is null then raise exception 'المكان غير موجود'; end if;
  for it in select x->>'pid' as pid, sum(coalesce((x->>'packets')::numeric, 0)) as u, sum(coalesce((x->>'sachets')::numeric, 0)) as s from jsonb_array_elements(p_items) x group by 1 loop
    select * into v_p from public.products where id = it.pid;
    if not found then raise exception 'صنف غير موجود'; end if;
    v_act := public.to_pieces(it.pid, it.u, it.s);
    if v_act < 0 then raise exception 'الكمية الفعلية مينفعش تبقى بالسالب'; end if;
    if p_kind = 'warehouse' then select qty into v_book from public.warehouse_stock where warehouse_id = p_id and product_id = it.pid for update;
    else select qty into v_book from public.van_stock where rep_id = p_id and product_id = it.pid for update; end if;
    v_book := coalesce(v_book, 0); v_diff := v_act - v_book;
    v_uc := public.unit_cost_piece(it.pid);
    v_lines := v_lines || jsonb_build_object('pid', it.pid, 'name', v_p.short, 'book', v_book, 'actual', v_act, 'diff', v_diff,
      'cost', round(abs(v_diff) * v_uc, 2), 'price', round(abs(v_diff) * v_p.price / v_p.pieces::numeric, 2));
    continue when v_diff = 0;
    if p_kind = 'warehouse' then
      insert into public.warehouse_stock (warehouse_id, product_id, qty) values (p_id, it.pid, v_act)
      on conflict (warehouse_id, product_id) do update set qty = excluded.qty;
    else
      insert into public.van_stock (rep_id, product_id, qty) values (p_id, it.pid, v_act)
      on conflict (rep_id, product_id) do update set qty = excluded.qty;
    end if;
    insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, by_user, note)
    values ('count', it.pid, abs(v_diff), case when v_diff < 0 then p_kind else 'count' end, case when v_diff < 0 then p_id else null end,
            case when v_diff < 0 then 'count' else p_kind end, case when v_diff < 0 then null else p_id end, auth.uid(),
            case when v_diff < 0 then 'عجز جرد' else 'زيادة جرد' end || coalesce(' — ' || nullif(btrim(coalesce(p_note, '')), ''), ''));
    if v_diff < 0 then v_sc := v_sc + -v_diff * v_uc; v_sp := v_sp + -v_diff * v_p.price / v_p.pieces::numeric;
    else v_oc := v_oc + v_diff * v_uc; end if;
  end loop;
  if jsonb_array_length(v_lines) = 0 then raise exception 'اكتب الجرد لصنف واحد على الأقل'; end if;
  v_sc := round(v_sc, 2); v_sp := round(v_sp, 2); v_oc := round(v_oc, 2);
  insert into public.stock_counts (kind, loc_id, loc_name, by_user, note, charge_rep, lines, short_cost, short_price, over_cost)
  values (p_kind, p_id, v_name, auth.uid(), nullif(btrim(coalesce(p_note, '')), ''), v_charge, v_lines, v_sc, v_sp, v_oc)
  returning id, no into v_id, v_no;
  -- القيود
  if v_sc > 0 and v_charge then
    perform public.post_entry(public.cairo_today(), 'جرد #' || v_no || ': عجز عربية ' || v_name || ' محمّل عليه بسعر البيع', 'adjust', v_id, jsonb_build_array(
      jsonb_build_object('sys', 'rep_custody', 'dr', v_sp, 'party', p_id),
      jsonb_build_object('sys', 'inventory', 'cr', v_sc),
      jsonb_build_object('sys', 'count_diff', 'cr', v_sp - v_sc)));
  elsif v_sc > 0 then
    perform public.post_entry(public.cairo_today(), 'جرد #' || v_no || ': عجز ' || v_name, 'adjust', v_id, jsonb_build_array(
      jsonb_build_object('sys', 'inv_adj', 'dr', v_sc), jsonb_build_object('sys', 'inventory', 'cr', v_sc)));
  end if;
  if v_oc > 0 then
    perform public.post_entry(public.cairo_today(), 'جرد #' || v_no || ': زيادة ' || v_name, 'adjust', v_id, jsonb_build_array(
      jsonb_build_object('sys', 'inventory', 'dr', v_oc), jsonb_build_object('sys', 'inv_adj', 'cr', v_oc)));
  end if;
  return jsonb_build_object('id', v_id, 'no', v_no, 'shortCost', v_sc, 'shortPrice', v_sp, 'overCost', v_oc, 'lines', v_lines);
end $$;

-- ============================ تقرير الحركة (بيشمل الجرد والمرتجع) ============================
create or replace function public.stock_report(p_kind text, p_id uuid, p_from timestamptz, p_to timestamptz)
returns table (product_id text, opening bigint, inflow bigint, outflow bigint, closing bigint, details jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_kind not in ('warehouse', 'van') then raise exception 'نوع غير صحيح'; end if;
  if not (public.is_admin() or public.is_keeper() or public.is_accountant() or (p_kind = 'van' and p_id = auth.uid())) then raise exception 'غير مسموح'; end if;
  return query
  with cur as (
    select p.id as pid,
      coalesce(case when p_kind = 'warehouse'
        then (select qty from public.warehouse_stock w where w.warehouse_id = p_id and w.product_id = p.id)
        else (select qty from public.van_stock v where v.rep_id = p_id and v.product_id = p.id) end, 0)::bigint as now_qty
    from public.products p
  ), m as (
    select s.product_id as pid, s.type || case when s.type = 'count' then case when s.to_kind = p_kind then '_over' else '_short' end else '' end as type, s.created_at,
      case when s.to_kind = p_kind and s.to_id = p_id then s.qty else 0 end as inq,
      case when s.from_kind = p_kind and s.from_id = p_id then s.qty else 0 end as outq
    from public.stock_moves s
    where ((s.to_kind = p_kind and s.to_id = p_id) or (s.from_kind = p_kind and s.from_id = p_id)) and s.created_at >= p_from
  )
  select c.pid,
    (c.now_qty - coalesce(sum(m.inq - m.outq), 0))::bigint,
    coalesce(sum(m.inq) filter (where m.created_at <= p_to), 0)::bigint,
    coalesce(sum(m.outq) filter (where m.created_at <= p_to), 0)::bigint,
    (c.now_qty - coalesce(sum(m.inq - m.outq) filter (where m.created_at > p_to), 0))::bigint,
    coalesce((select jsonb_object_agg(t.type, t.q) from (
       select m2.type, sum(m2.inq + m2.outq) as q from m m2 where m2.pid = c.pid and m2.created_at <= p_to group by m2.type) t), '{}'::jsonb)
  from cur c left join m on m.pid = c.pid
  group by c.pid, c.now_qty
  order by c.pid desc;
end $$;

-- ============================ بيانات التجربة ============================
create or replace function public.reset_demo()
returns void language plpgsql security definer set search_path = public as $$
declare v_wh uuid; v_ps int := public.pack_size();
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  delete from public.stock_counts where true;
  delete from public.cash_handovers where true;
  delete from public.customer_payments where true;
  delete from public.journal_entries where true;
  perform setval('public.journal_no_seq', 1, false); perform setval('public.payment_no_seq', 1, false); perform setval('public.handover_no_seq', 1, false);
  delete from public.invoice_edit_requests where true;
  delete from public.invoices where true;
  delete from public.batches where true;
  delete from public.stock_moves where true;
  delete from public.load_requests where true;
  delete from public.van_stock where true;
  delete from public.warehouse_stock where true;
  update public.products set stock = 100 where true;
  select id into v_wh from public.warehouses where active order by created_at limit 1;
  insert into public.warehouse_stock (warehouse_id, product_id, qty) select v_wh, id, 100 * pieces from public.products where active;
  insert into public.stock_moves (type, product_id, qty, to_kind, to_id, by_user, note)
    select 'opening', id, 100 * pieces, 'warehouse', v_wh, auth.uid(), 'مخزون افتتاحي' from public.products where active;
  perform setval('public.invoice_no_seq', 1001, false);
  perform public.post_opening_inventory();
end $$;

create or replace function public.start_fresh(p_confirm text, p_delete_customers boolean default true, p_delete_staff boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if btrim(coalesce(p_confirm, '')) <> 'امسح' then raise exception 'اكتب كلمة «امسح» للتأكيد'; end if;
  delete from public.stock_counts where true;
  delete from public.cash_handovers where true;
  delete from public.customer_payments where true;
  delete from public.journal_entries where true;
  perform setval('public.journal_no_seq', 1, false); perform setval('public.payment_no_seq', 1, false); perform setval('public.handover_no_seq', 1, false);
  delete from public.invoice_edit_requests where true;
  delete from public.invoices where true;
  delete from public.batches where true;
  delete from public.stock_moves where true;
  delete from public.load_requests where true;
  delete from public.van_stock where true;
  delete from public.warehouse_stock where true;
  delete from public.shifts where true;
  delete from public.rep_location_log where true;
  delete from public.rep_locations where true;
  update public.products set stock = 0 where true;
  if p_delete_customers then
    delete from public.customers where true;
    perform setval('public.customer_code_seq', 1, false);
  end if;
  if p_delete_staff then
    delete from auth.users where id in (select id from public.profiles where role <> 'admin');
  end if;
  perform setval('public.invoice_no_seq', 1001, false);
end $$;

-- ============================ الحماية والصلاحيات ============================
drop trigger if exists maintenance_guard on public.stock_counts;
create trigger maintenance_guard before insert on public.stock_counts for each row execute function public.block_in_maintenance();

revoke all on function public.ppu(text), public.to_pieces(text, numeric, numeric), public.fmt_pq(text, bigint), public.unit_cost_piece(text),
  public.create_invoice(uuid, jsonb, jsonb), public.sell(uuid, jsonb, numeric, jsonb), public.receive_stock(uuid, jsonb, text, text),
  public.load_van(uuid, uuid, jsonb, uuid, text, text), public.add_purchase(text, numeric, jsonb, text, boolean, uuid, uuid, uuid, text),
  public.return_purchase(uuid, jsonb, uuid, uuid, text, text), public.stock_count(text, uuid, jsonb, text, boolean) from public, anon;
grant execute on function public.ppu(text), public.to_pieces(text, numeric, numeric), public.fmt_pq(text, bigint), public.unit_cost_piece(text),
  public.create_invoice(uuid, jsonb, jsonb), public.sell(uuid, jsonb, numeric, jsonb), public.receive_stock(uuid, jsonb, text, text),
  public.load_van(uuid, uuid, jsonb, uuid, text, text), public.add_purchase(text, numeric, jsonb, text, boolean, uuid, uuid, uuid, text),
  public.return_purchase(uuid, jsonb, uuid, uuid, text, text), public.stock_count(text, uuid, jsonb, text, boolean) to authenticated;

do $$ declare t text; begin
  foreach t in array array['offers', 'stock_counts'] loop
    begin execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null; when undefined_object then null; end;
  end loop;
end $$;

-- تم ✔
