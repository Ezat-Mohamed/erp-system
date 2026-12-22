-- =====================================================================
--  تحديث: مرتجعات المبيعات (العميل يرجّع جزء من فاتورة)
--  البضاعة السليمة بترجع عربية المندوب، والتالفة بتتسجل خسارة.
--  فلوس المرتجع: يا إما تتخصم من حساب العميل (وتتخصم من فاتورته الجاية)، يا إما المندوب يرجّعهاله كاش من عهدته.
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run
--  آمن: مش بيمسح أي بيانات، وينفع يتشغل أكتر من مرة. محتاج 10 يكون اتشغل قبله.
-- =====================================================================

-- حساب مردودات المبيعات (بيتخصم من الإيرادات)
do $$
declare g_rev uuid;
begin
  if exists (select 1 from public.accounts where sys = 'sales_ret') then return; end if;
  select parent_id into g_rev from public.accounts where sys = 'sales';
  insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_rev), 'مردودات المبيعات', 'revenue', g_rev, 'sales_ret');
end $$;

alter table public.journal_entries drop constraint if exists journal_entries_source_check;
alter table public.journal_entries add constraint journal_entries_source_check check (source in (
  'manual', 'invoice', 'payment', 'handover', 'purchase', 'stock', 'opening', 'receipt', 'disbursement', 'bill', 'adjust', 'reversal',
  'treasury', 'transfer', 'advance', 'payroll', 'return'));

-- ============================ المرتجعات ============================
create sequence if not exists public.return_no_seq start 1;
create table if not exists public.sales_returns (
  id          uuid primary key default gen_random_uuid(),
  no          bigint not null unique default nextval('public.return_no_seq'),
  created_at  timestamptz not null default now(),
  invoice_id  uuid not null references public.invoices(id) on delete restrict,
  invoice_no  bigint,
  customer_id uuid not null references public.customers(id) on delete restrict,
  customer_name text,
  rep_id      uuid references public.profiles(id) on delete set null,   -- العربية اللي البضاعة رجعتلها
  by_user     uuid references public.profiles(id) on delete set null,
  by_name     text,
  items       jsonb not null default '[]'::jsonb,   -- [{pid, name, pieces, qty, price, value, cost, damaged}]
  total       numeric(12,2) not null default 0,
  cost        numeric(12,2) not null default 0,
  commission  numeric(12,2) not null default 0,
  refund      numeric(12,2) not null default 0,     -- اللي اترجع للعميل كاش
  refund_box  uuid references public.accounts(id) on delete restrict,  -- فاضي = من عهدة المندوب
  note        text,
  entry_id    uuid references public.journal_entries(id) on delete set null,
  voided      boolean not null default false,
  void_reason text,
  voided_at   timestamptz
);
-- لو الفاتورة اتلغت (بعد إلغاء مرتجعاتها) المرتجعات الملغية بتتمسح معاها
alter table public.sales_returns drop constraint if exists sales_returns_invoice_id_fkey;
alter table public.sales_returns add constraint sales_returns_invoice_id_fkey foreign key (invoice_id) references public.invoices(id) on delete cascade;
create index if not exists sales_returns_invoice on public.sales_returns(invoice_id);
create index if not exists sales_returns_customer on public.sales_returns(customer_id);

-- الكمية اللي لسه ينفع ترجع من كل صنف في الفاتورة (بالقطع)
create or replace function public.returnable(p_invoice uuid)
returns table (product_id text, sold bigint, returned bigint)
language sql stable security definer set search_path = public as $$
  select ii.product_id, round(sum(ii.qty * p.pieces))::bigint,
         coalesce((select sum((x->>'pieces')::bigint) from public.sales_returns r, jsonb_array_elements(r.items) x
                    where r.invoice_id = p_invoice and not r.voided and x->>'pid' = ii.product_id), 0)::bigint
    from public.invoice_items ii join public.products p on p.id = ii.product_id
   where ii.invoice_id = p_invoice and ii.kind = 'sale' and ii.qty > 0
     and exists (select 1 from public.invoices i where i.id = p_invoice and (public.is_admin() or public.is_accountant() or i.rep_id = auth.uid()))
   group by ii.product_id;
$$;

-- p_items: [{"pid": "...", "qty": 1.5 (بالوحدة), "pieces": 3 (قطع زيادة), "damaged": false}]
-- p_refund: المبلغ اللي هيترجع للعميل كاش (بحد أقصى الرصيد اللي هيبقى ليه بعد المرتجع)
-- p_box: للأدمن/المحاسب لو هيرجّع كاش من خزنة. المندوب بيرجّع من عهدته.
create or replace function public.create_return(p_invoice uuid, p_items jsonb, p_refund numeric default 0, p_box uuid default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_prof public.profiles; v_inv public.invoices; v_prod public.products; x jsonb; v_q int; v_left bigint; v_price numeric; v_ratio numeric;
  v_val numeric; v_cost numeric; v_lines jsonb := '[]'::jsonb; v_total numeric := 0; v_tcost numeric := 0; v_good numeric := 0; v_bad numeric := 0;
  v_comm numeric; v_refund numeric := round(coalesce(p_refund, 0), 2); v_bal numeric; v_ret public.sales_returns; v_e uuid; v_branch uuid;
begin
  select * into v_prof from public.profiles where id = auth.uid() and active;
  if v_prof.id is null or v_prof.role not in ('admin', 'rep', 'accountant') then raise exception 'غير مسموح'; end if;
  select * into v_inv from public.invoices where id = p_invoice for update;
  if v_inv.id is null then raise exception 'اختار الفاتورة'; end if;
  if coalesce(v_inv.pre_acc, false) then raise exception 'الفاتورة دي من قبل تشغيل الحسابات، ومينفعش يتعمل عليها مرتجع. كلّم الإدارة'; end if;
  if v_prof.role = 'rep' then
    if v_inv.rep_id <> v_prof.id then raise exception 'المرتجع بيتعمل على فواتيرك بس'; end if;
    if public.open_shift(v_prof.id) is null then raise exception 'دوس «بدء العمل» الأول'; end if;
  end if;
  if exists (select 1 from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) y where coalesce((y->>'qty')::numeric, 0) < 0 or coalesce((y->>'pieces')::numeric, 0) < 0) then
    raise exception 'الكمية مينفعش تكون بالسالب'; end if;
  v_ratio := case when coalesce(v_inv.gross, 0) > 0 then coalesce(v_inv.total, 0) / v_inv.gross else 1 end;  -- نسبة بعد الخصم

  for x in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    select * into v_prod from public.products where id = x->>'pid';
    if v_prod.id is null then raise exception 'صنف غير موجود'; end if;
    v_q := public.to_pieces(v_prod.id, coalesce((x->>'qty')::numeric, 0), coalesce((x->>'pieces')::numeric, 0));
    continue when v_q <= 0;
    select r.sold - r.returned into v_left from public.returnable(p_invoice) r where r.product_id = v_prod.id;
    if v_left is null then raise exception '% مش مباع في الفاتورة دي', v_prod.short; end if;
    -- لو نفس الصنف متكرر في الطلب
    v_left := v_left - coalesce((select sum((l->>'pieces')::int) from jsonb_array_elements(v_lines) l where l->>'pid' = v_prod.id), 0);
    if v_q > v_left then raise exception 'المرتجع من % أكبر من اللي اتباع: الباقي %', v_prod.short, public.fmt_pq(v_prod.id, greatest(v_left, 0)); end if;
    select ii.price into v_price from public.invoice_items ii where ii.invoice_id = p_invoice and ii.product_id = v_prod.id and ii.kind = 'sale' and ii.qty > 0 order by ii.price desc limit 1;
    v_val := round(v_q * v_price / v_prod.pieces * v_ratio, 2);
    v_cost := round(v_q * public.unit_cost_piece(v_prod.id), 2);
    v_lines := v_lines || jsonb_build_object('pid', v_prod.id, 'name', v_prod.short, 'pieces', v_q, 'qty', round(v_q::numeric / v_prod.pieces, 3),
      'price', v_price, 'value', v_val, 'cost', v_cost, 'damaged', coalesce((x->>'damaged')::boolean, false));
    v_total := v_total + v_val; v_tcost := v_tcost + v_cost;
    if coalesce((x->>'damaged')::boolean, false) then v_bad := v_bad + v_cost; else v_good := v_good + v_cost; end if;
  end loop;
  if jsonb_array_length(v_lines) = 0 then raise exception 'اكتب كمية المرتجع'; end if;
  v_comm := round(v_total * coalesce(v_inv.comm_rate, 0) / 100, 2);

  -- الفلوس اللي ترجع كاش: بحد أقصى اللي هيبقى للعميل بعد المرتجع
  if v_refund < 0 then raise exception 'المبلغ غلط'; end if;
  v_bal := public.customer_balance(v_inv.customer_id) - v_total;   -- بالسالب = ليه
  if v_refund > greatest(-v_bal, 0) + 0.004 then
    raise exception 'مينفعش ترجّع أكتر من % ج.م كاش: العميل كان عليه فلوس والمرتجع اتخصم منها', round(greatest(-v_bal, 0), 2);
  end if;
  if v_refund > 0 then
    if v_prof.role = 'rep' then
      if v_refund > public.rep_custody(v_prof.id) + 0.004 then raise exception 'العهدة اللي معاك % بس', public.rep_custody(v_prof.id); end if;
    else
      if p_box is null then raise exception 'اختار الخزنة اللي هترجّع منها الفلوس'; end if;
      perform public.check_box(p_box); perform public.check_funds(p_box, v_refund);
    end if;
  end if;

  insert into public.sales_returns (invoice_id, invoice_no, customer_id, customer_name, rep_id, by_user, by_name, items, total, cost, commission, refund, refund_box, note)
  values (v_inv.id, v_inv.no, v_inv.customer_id, v_inv.customer_name, v_inv.rep_id, v_prof.id, v_prof.name, v_lines, round(v_total, 2), round(v_tcost, 2), v_comm,
          v_refund, case when v_refund > 0 and v_prof.role <> 'rep' then p_box end, nullif(btrim(coalesce(p_note, '')), ''))
  returning * into v_ret;

  -- البضاعة السليمة ترجع العربية
  for x in select * from jsonb_array_elements(v_lines) loop
    continue when (x->>'damaged')::boolean;
    insert into public.van_stock (rep_id, product_id, qty) values (v_inv.rep_id, x->>'pid', (x->>'pieces')::int)
      on conflict (rep_id, product_id) do update set qty = public.van_stock.qty + excluded.qty;
    insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, invoice_id, by_user, note, doc_no)
    values ('return', x->>'pid', (x->>'pieces')::int, 'customer', v_inv.customer_id, 'van', v_inv.rep_id, v_inv.id, v_prof.id, 'مرتجع من فاتورة #' || v_inv.no, 'R' || v_ret.no);
  end loop;

  v_e := public.post_entry(public.cairo_today(), 'مرتجع #' || v_ret.no || ' من فاتورة #' || v_inv.no || ' — ' || coalesce(v_inv.customer_name, ''), 'return', v_ret.id, jsonb_build_array(
    jsonb_build_object('sys', 'sales_ret', 'dr', v_total),
    jsonb_build_object('sys', 'ar', 'cr', v_total, 'party', v_inv.customer_id),
    jsonb_build_object('sys', 'inventory', 'dr', v_good),
    jsonb_build_object('sys', 'inv_adj', 'dr', v_bad, 'memo', 'مرتجع تالف'),
    jsonb_build_object('sys', 'cogs', 'cr', v_tcost),
    jsonb_build_object('sys', 'comm_payable', 'dr', v_comm, 'party', v_inv.rep_id),
    jsonb_build_object('sys', 'comm_exp', 'cr', v_comm),
    jsonb_build_object('sys', 'ar', 'dr', v_refund, 'party', v_inv.customer_id, 'memo', 'رد نقدية للعميل'),
    case when v_refund > 0 and v_prof.role <> 'rep' then jsonb_build_object('acc', p_box, 'cr', v_refund)
         else jsonb_build_object('sys', 'rep_custody', 'cr', v_refund, 'party', coalesce(v_inv.rep_id, v_prof.id)) end));
  select branch_id into v_branch from public.profiles where id = v_inv.rep_id;
  update public.journal_entries set branch_id = coalesce(v_branch, branch_id) where id = v_e;
  update public.sales_returns set entry_id = v_e where id = v_ret.id;

  return jsonb_build_object('id', v_ret.id, 'no', v_ret.no, 'invoiceNo', v_inv.no, 'total', round(v_total, 2), 'refund', v_refund,
    'items', v_lines, 'balance', round(public.customer_balance(v_inv.customer_id), 2), 'date', v_ret.created_at);
end $$;

-- إلغاء مرتجع (الأدمن): البضاعة السليمة بتطلع من العربية تاني والقيد بيتعكس
create or replace function public.void_return(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare r public.sales_returns; x jsonb; v_have int;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'اكتب سبب الإلغاء'; end if;
  select * into r from public.sales_returns where id = p_id for update;
  if r.id is null or r.voided then raise exception 'المرتجع مش موجود أو اتلغى قبل كده'; end if;
  for x in select * from jsonb_array_elements(r.items) loop
    continue when (x->>'damaged')::boolean;
    select qty into v_have from public.van_stock where rep_id = r.rep_id and product_id = x->>'pid' for update;
    if coalesce(v_have, 0) < (x->>'pieces')::int then
      raise exception 'العربية مفيهاش % من % (اتباع تاني؟). مينفعش يتلغى', public.fmt_pq(x->>'pid', (x->>'pieces')::int), x->>'name';
    end if;
    update public.van_stock set qty = qty - (x->>'pieces')::int where rep_id = r.rep_id and product_id = x->>'pid';
    insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, invoice_id, by_user, note, doc_no)
    values ('return', x->>'pid', (x->>'pieces')::int, 'van', r.rep_id, 'customer', r.customer_id, r.invoice_id, auth.uid(), 'إلغاء مرتجع #' || r.no, 'R' || r.no);
  end loop;
  if r.entry_id is not null then perform public.reverse_entry(r.entry_id, 'إلغاء مرتجع #' || r.no || ' — ' || btrim(p_reason)); end if;
  update public.sales_returns set voided = true, void_reason = btrim(p_reason), voided_at = now() where id = p_id;
end $$;

-- الفاتورة اللي عليها مرتجع مينفعش تتعدل أو تتلغى (لازم المرتجع يتلغى الأول)
create or replace function public.guard_invoice_returns() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.sales_returns where invoice_id = old.invoice_id and not voided) then
    raise exception 'الفاتورة دي عليها مرتجع. لازم تلغي المرتجع الأول';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
drop trigger if exists invoice_items_returns_guard on public.invoice_items;
create trigger invoice_items_returns_guard before update or delete on public.invoice_items for each row execute function public.guard_invoice_returns();

-- ملخص الفروع: المبيعات صافي بعد الخصم والمرتجعات
create or replace function public.branch_summary(p_from date, p_to date)
returns table (branch_id uuid, sales numeric, collected numeric, cogs numeric, expenses numeric, other_income numeric, cash numeric, invoices bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  return query
  select b.id,
    coalesce((select sum(l.credit - l.debit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              where e.branch_id = b.id and e.date between p_from and p_to and l.account_id in (select id from public.accounts where sys in ('sales', 'sales_disc', 'sales_ret'))), 0)::numeric,
    coalesce((select sum(x.amount) from public.customer_payments x join public.profiles p on p.id = x.rep_id
              where p.branch_id = b.id and not x.voided and x.date between p_from and p_to), 0)::numeric,
    coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              where e.branch_id = b.id and e.date between p_from and p_to and l.account_id = public.acc_id('cogs')), 0)::numeric,
    coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              join public.accounts a on a.id = l.account_id
              where e.branch_id = b.id and e.date between p_from and p_to and a.type = 'expense' and a.sys is distinct from 'cogs'), 0)::numeric,
    coalesce((select sum(l.credit - l.debit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              join public.accounts a on a.id = l.account_id
              where e.branch_id = b.id and e.date between p_from and p_to and a.type = 'revenue' and coalesce(a.sys, '') not in ('sales', 'sales_disc', 'sales_ret')), 0)::numeric,
    coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              join public.accounts a on a.id = l.account_id
              where a.kind is not null and a.branch_id = b.id and e.date <= p_to), 0)::numeric,
    (select count(*) from public.invoices i join public.profiles p on p.id = i.rep_id
      where p.branch_id = b.id and (i.created_at at time zone 'Africa/Cairo')::date between p_from and p_to)
  from public.branches b;
end $$;

-- ============================ الصلاحيات ============================
alter table public.sales_returns enable row level security;
drop policy if exists sales_returns_select on public.sales_returns;
create policy sales_returns_select on public.sales_returns for select to authenticated
  using (public.is_admin() or public.is_accountant() or rep_id = auth.uid());
revoke all on public.sales_returns from anon;
grant select on public.sales_returns to authenticated;

-- التصفير
create or replace function public.reset_demo()
returns void language plpgsql security definer set search_path = public as $$
declare v_wh uuid;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  delete from public.sales_returns where true;
  perform setval('public.return_no_seq', 1, false);
  delete from public.payroll where true;
  delete from public.emp_advances where true;
  delete from public.treasury_tx where true;
  perform setval('public.treasury_no_seq', 1, false); perform setval('public.advance_no_seq', 1, false);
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
  delete from public.sales_returns where true;
  perform setval('public.return_no_seq', 1, false);
  delete from public.payroll where true;
  delete from public.emp_advances where true;
  delete from public.treasury_tx where true;
  perform setval('public.treasury_no_seq', 1, false); perform setval('public.advance_no_seq', 1, false);
  delete from public.calls where true;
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
    delete from public.employees where true;
    delete from auth.users where id in (select id from public.profiles where role <> 'admin');
  end if;
  perform setval('public.invoice_no_seq', 1001, false);
end $$;

drop trigger if exists maintenance_guard on public.sales_returns;
create trigger maintenance_guard before insert on public.sales_returns for each row execute function public.block_in_maintenance();

revoke all on function public.guard_invoice_returns() from public, anon, authenticated;
revoke all on function public.returnable(uuid), public.create_return(uuid, jsonb, numeric, uuid, text), public.void_return(uuid, text) from public, anon;
grant execute on function public.returnable(uuid), public.create_return(uuid, jsonb, numeric, uuid, text), public.void_return(uuid, text) to authenticated;

do $$ begin
  alter publication supabase_realtime add table public.sales_returns;
exception when duplicate_object then null; when undefined_object then null; end $$;

-- تم ✔
