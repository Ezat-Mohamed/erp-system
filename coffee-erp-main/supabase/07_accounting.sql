-- =====================================================================
--  تحديث: الحسابات (قيود مزدوجة) + المحاسب + البيع النقدي والآجل + عهدة المناديب
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run
--  آمن: مش بيمسح أي بيانات، وينفع يتشغل أكتر من مرة. محتاج 06 يكون اتشغل قبله.
--  الحسابات بتبدأ من يوم التشغيل: الفواتير القديمة بتتعتبر اتدفعت كاش ومش بتدخل في القيود،
--  والمخزون الحالي بيتسجل كرصيد افتتاحي بتكلفته.
-- =====================================================================

-- تاريخ النهارده بتوقيت مصر (السيرفر شغال UTC)
create or replace function public.cairo_today() returns date
language sql stable as $$ select (now() at time zone 'Africa/Cairo')::date; $$;

-- ============================ المحاسب ============================
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('admin', 'rep', 'keeper', 'accountant'));

create or replace function public.is_accountant() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'accountant' and active);
$$;
create or replace function public.can_account() returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_admin() or public.is_accountant();
$$;

-- المحاسب بيشوف المبيعات والعملاء والمخزون (قراءة بس)
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_admin() or public.is_accountant());
drop policy if exists customers_select on public.customers;
create policy customers_select on public.customers for select to authenticated
  using (public.is_admin() or public.is_accountant() or (public.is_active_user()
         and (route = any(public.my_routes()) or created_by = auth.uid())));
drop policy if exists invoices_select on public.invoices;
create policy invoices_select on public.invoices for select to authenticated
  using (public.is_admin() or public.is_accountant() or rep_id = auth.uid());
drop policy if exists items_select on public.invoice_items;
create policy items_select on public.invoice_items for select to authenticated
  using (exists (select 1 from public.invoices i where i.id = invoice_id
                 and (public.is_admin() or public.is_accountant() or i.rep_id = auth.uid())));
drop policy if exists invoice_costs_admin on public.invoice_costs;
create policy invoice_costs_admin on public.invoice_costs for select to authenticated using (public.can_account());
drop policy if exists costs_accountant on public.product_costs;
create policy costs_accountant on public.product_costs for select to authenticated using (public.is_accountant());
drop policy if exists batches_admin on public.batches;
create policy batches_admin on public.batches for select to authenticated using (public.can_account());
drop policy if exists wh_stock_select on public.warehouse_stock;
create policy wh_stock_select on public.warehouse_stock for select to authenticated using (public.is_admin() or public.is_keeper() or public.is_accountant());
drop policy if exists van_stock_select on public.van_stock;
create policy van_stock_select on public.van_stock for select to authenticated
  using (public.is_admin() or public.is_keeper() or public.is_accountant() or rep_id = auth.uid());

-- ============================ العملاء: حد الآجل ============================
alter table public.customers add column if not exists credit_limit numeric(12,2);
-- الفواتير اللي قبل الحسابات: بتتعتبر مدفوعة ومش بتتقيد
alter table public.invoices add column if not exists pre_acc boolean not null default false;
do $$ begin
  if not exists (select 1 from information_schema.tables where table_schema = 'public' and table_name = 'journal_entries') then
    update public.invoices set pre_acc = true where true;
  end if;
end $$;

-- ============================ دليل الحسابات ============================
create table if not exists public.accounts (
  id         uuid primary key default gen_random_uuid(),
  code       text not null unique,
  name       text not null,
  type       text not null check (type in ('asset', 'liability', 'equity', 'revenue', 'expense')),
  parent_id  uuid references public.accounts(id) on delete restrict,
  is_group   boolean not null default false,
  kind       text check (kind in ('cash', 'bank')),            -- خزينة أو بنك
  party      text check (party in ('customer', 'supplier', 'rep')), -- حساب ليه حسابات فرعية
  sys        text unique,                                       -- حساب بيستخدمه السيستم في القيود التلقائية
  active     boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.suppliers (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  phone      text,
  notes      text,
  active     boolean not null default true,
  created_at timestamptz not null default now()
);

create sequence if not exists public.journal_no_seq start 1;
create table if not exists public.journal_entries (
  id         uuid primary key default gen_random_uuid(),
  no         bigint not null unique default nextval('public.journal_no_seq'),
  date       date not null default public.cairo_today(),
  memo       text,
  source     text not null default 'manual'
             check (source in ('manual', 'invoice', 'payment', 'handover', 'purchase', 'stock', 'opening', 'receipt', 'disbursement', 'bill', 'adjust', 'reversal')),
  source_id  uuid,
  reverses   uuid references public.journal_entries(id) on delete set null,
  reversed   boolean not null default false,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists journal_entries_date on public.journal_entries(date);
create index if not exists journal_entries_source on public.journal_entries(source, source_id);

create table if not exists public.journal_lines (
  id         bigserial primary key,
  entry_id   uuid not null references public.journal_entries(id) on delete cascade,
  account_id uuid not null references public.accounts(id) on delete restrict,
  debit      numeric(14,2) not null default 0 check (debit >= 0),
  credit     numeric(14,2) not null default 0 check (credit >= 0),
  party_type text check (party_type in ('customer', 'supplier', 'rep')),
  party_id   uuid,
  memo       text,
  check (debit = 0 or credit = 0),
  check (debit + credit > 0)
);
create index if not exists journal_lines_entry on public.journal_lines(entry_id);
create index if not exists journal_lines_account on public.journal_lines(account_id);
create index if not exists journal_lines_party on public.journal_lines(party_type, party_id);

create sequence if not exists public.payment_no_seq start 1;
create table if not exists public.customer_payments (
  id          uuid primary key default gen_random_uuid(),
  no          bigint not null unique default nextval('public.payment_no_seq'),
  created_at  timestamptz not null default now(),
  date        date not null default public.cairo_today(),
  customer_id uuid not null references public.customers(id) on delete restrict,
  amount      numeric(12,2) not null check (amount > 0),
  rep_id      uuid references public.profiles(id) on delete set null,   -- المندوب اللي حصّل (بيدخل عهدته)
  account_id  uuid references public.accounts(id) on delete restrict,   -- أو دخل خزينة/بنك على طول
  invoice_id  uuid references public.invoices(id) on delete set null,
  at_sale     boolean not null default false,
  note        text,
  created_by  uuid references public.profiles(id) on delete set null default auth.uid(),
  voided      boolean not null default false,
  voided_at   timestamptz,
  void_reason text,
  check (rep_id is not null or account_id is not null)
);
create index if not exists customer_payments_customer on public.customer_payments(customer_id);
create index if not exists customer_payments_invoice on public.customer_payments(invoice_id);

create sequence if not exists public.handover_no_seq start 1;
create table if not exists public.cash_handovers (
  id            uuid primary key default gen_random_uuid(),
  no            bigint not null unique default nextval('public.handover_no_seq'),
  created_at    timestamptz not null default now(),
  rep_id        uuid not null references public.profiles(id) on delete cascade,
  amount        numeric(12,2) not null check (amount > 0),
  note          text,
  status        text not null default 'pending' check (status in ('pending', 'confirmed', 'rejected')),
  received      numeric(12,2),
  account_id    uuid references public.accounts(id) on delete restrict,
  decided_by    uuid references public.profiles(id) on delete set null,
  decided_at    timestamptz,
  decision_note text
);

alter table public.app_settings add column if not exists books_locked_until date;

-- الحسابات الأساسية (بتتضاف مرة واحدة)
do $$
declare g_assets uuid; g_cur uuid; g_fixed uuid; g_liab uuid; g_eq uuid; g_rev uuid; g_cogs uuid; g_exp uuid;
begin
  if exists (select 1 from public.accounts) then return; end if;
  insert into public.accounts (code, name, type, is_group) values ('1', 'الأصول', 'asset', true) returning id into g_assets;
  insert into public.accounts (code, name, type, is_group, parent_id) values ('11', 'الأصول المتداولة', 'asset', true, g_assets) returning id into g_cur;
  insert into public.accounts (code, name, type, is_group, parent_id) values ('12', 'الأصول الثابتة', 'asset', true, g_assets) returning id into g_fixed;
  insert into public.accounts (code, name, type, is_group) values ('2', 'الخصوم', 'liability', true) returning id into g_liab;
  insert into public.accounts (code, name, type, is_group) values ('3', 'حقوق الملكية', 'equity', true) returning id into g_eq;
  insert into public.accounts (code, name, type, is_group) values ('4', 'الإيرادات', 'revenue', true) returning id into g_rev;
  insert into public.accounts (code, name, type, is_group) values ('5', 'تكلفة المبيعات', 'expense', true) returning id into g_cogs;
  insert into public.accounts (code, name, type, is_group) values ('6', 'المصروفات', 'expense', true) returning id into g_exp;
  insert into public.accounts (code, name, type, parent_id, kind, party, sys) values
    ('1101', 'الخزينة الرئيسية',      'asset', g_cur, 'cash', null, 'cash_main'),
    ('1102', 'البنك',                 'asset', g_cur, 'bank', null, 'bank'),
    ('1103', 'عهدة المناديب النقدية', 'asset', g_cur, null, 'rep', 'rep_custody'),
    ('1104', 'العملاء',               'asset', g_cur, null, 'customer', 'ar'),
    ('1105', 'المخزون',               'asset', g_cur, null, null, 'inventory'),
    ('1201', 'عربيات التوزيع',        'asset', g_fixed, null, null, null),
    ('1202', 'أجهزة ومعدات',          'asset', g_fixed, null, null, null),
    ('2101', 'الموردين',              'liability', g_liab, null, 'supplier', 'ap'),
    ('2102', 'عمولات مستحقة للمناديب', 'liability', g_liab, null, 'rep', 'comm_payable'),
    ('2103', 'بضاعة مستلمة تحت التسوية', 'liability', g_liab, null, null, 'grni'),
    ('2104', 'مصروفات مستحقة',        'liability', g_liab, null, null, null),
    ('3101', 'رأس المال',             'equity', g_eq, null, null, 'capital'),
    ('3102', 'جاري المالك',           'equity', g_eq, null, null, 'drawings'),
    ('3103', 'أرصدة افتتاحية',        'equity', g_eq, null, null, 'opening'),
    ('3104', 'أرباح محتجزة',          'equity', g_eq, null, null, 'retained'),
    ('4101', 'المبيعات',              'revenue', g_rev, null, null, 'sales'),
    ('4102', 'إيرادات أخرى',          'revenue', g_rev, null, null, null),
    ('5101', 'تكلفة البضاعة المباعة', 'expense', g_cogs, null, null, 'cogs'),
    ('6101', 'عمولات المناديب',       'expense', g_exp, null, null, 'comm_exp'),
    ('6102', 'مرتبات وأجور',          'expense', g_exp, null, null, null),
    ('6103', 'بنزين وصيانة عربيات',   'expense', g_exp, null, null, null),
    ('6104', 'إيجار',                 'expense', g_exp, null, null, null),
    ('6105', 'كهرباء ومياه وتليفونات', 'expense', g_exp, null, null, null),
    ('6106', 'عجز وزيادة النقدية',    'expense', g_exp, null, null, 'cash_diff'),
    ('6107', 'هالك وتسويات مخزون',    'expense', g_exp, null, null, 'inv_adj'),
    ('6108', 'مصروفات متنوعة',        'expense', g_exp, null, null, null);
end $$;

-- حماية الحسابات الأساسية من التغيير اللي يبوّظ القيود
create or replace function public.guard_accounts() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if old.sys is not null then raise exception 'ده حساب أساسي في السيستم ومينفعش يتمسح'; end if;
    if exists (select 1 from public.journal_lines where account_id = old.id) then raise exception 'الحساب عليه قيود. اقفله بدل ما تمسحه'; end if;
    if exists (select 1 from public.accounts where parent_id = old.id) then raise exception 'الحساب جواه حسابات فرعية'; end if;
    return old;
  end if;
  if tg_op = 'UPDATE' and old.sys is not null and (new.sys is distinct from old.sys or new.type <> old.type or new.party is distinct from old.party or new.is_group <> old.is_group or not new.active) then
    raise exception 'ده حساب أساسي: تقدر تغيّر اسمه وكوده بس';
  end if;
  if tg_op = 'UPDATE' and new.is_group and not old.is_group and exists (select 1 from public.journal_lines where account_id = old.id) then
    raise exception 'الحساب عليه قيود ومينفعش يتحول لمجموعة';
  end if;
  if new.parent_id is not null and not exists (select 1 from public.accounts where id = new.parent_id and is_group) then
    raise exception 'الحساب الرئيسي لازم يكون مجموعة';
  end if;
  return new;
end $$;
drop trigger if exists accounts_guard on public.accounts;
create trigger accounts_guard before insert or update or delete on public.accounts for each row execute function public.guard_accounts();

-- ============================ الصلاحيات (RLS) ============================
alter table public.accounts enable row level security;
alter table public.suppliers enable row level security;
alter table public.journal_entries enable row level security;
alter table public.journal_lines enable row level security;
alter table public.customer_payments enable row level security;
alter table public.cash_handovers enable row level security;

drop policy if exists accounts_select on public.accounts;
create policy accounts_select on public.accounts for select to authenticated using (public.can_account() or (public.is_active_user() and kind is not null));
drop policy if exists accounts_insert on public.accounts;
create policy accounts_insert on public.accounts for insert to authenticated with check (public.can_account());
drop policy if exists accounts_update on public.accounts;
create policy accounts_update on public.accounts for update to authenticated using (public.can_account()) with check (public.can_account());
drop policy if exists accounts_delete on public.accounts;
create policy accounts_delete on public.accounts for delete to authenticated using (public.can_account());
drop policy if exists suppliers_all on public.suppliers;
create policy suppliers_all on public.suppliers for all to authenticated using (public.can_account()) with check (public.can_account());
drop policy if exists journal_select on public.journal_entries;
create policy journal_select on public.journal_entries for select to authenticated using (public.can_account());
drop policy if exists journal_lines_select on public.journal_lines;
create policy journal_lines_select on public.journal_lines for select to authenticated using (public.can_account());
drop policy if exists payments_select on public.customer_payments;
create policy payments_select on public.customer_payments for select to authenticated using (public.can_account() or rep_id = auth.uid());
drop policy if exists handovers_select on public.cash_handovers;
create policy handovers_select on public.cash_handovers for select to authenticated using (public.can_account() or rep_id = auth.uid());

-- ============================ محرك القيود ============================
create or replace function public.acc_id(p_sys text) returns uuid
language sql stable security definer set search_path = public as $$
  select id from public.accounts where sys = p_sys;
$$;

-- بيسجل قيد متوازن. السطور: [{"acc": uuid | "sys": key, "dr": n, "cr": n, "party": uuid, "memo": text}]
create or replace function public.post_entry(p_date date, p_memo text, p_source text, p_source_id uuid, p_lines jsonb, p_reverses uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; l jsonb; v_acc public.accounts; v_dr numeric := 0; v_cr numeric := 0; v_n int := 0; d numeric; c numeric; v_lock date;
begin
  select books_locked_until into v_lock from public.app_settings where id = 1;
  if v_lock is not null and coalesce(p_date, public.cairo_today()) <= v_lock and p_source in ('manual', 'receipt', 'disbursement', 'bill', 'adjust') then
    raise exception 'الدفاتر مقفولة لحد %. اختار تاريخ بعده', to_char(v_lock, 'YYYY-MM-DD');
  end if;
  insert into public.journal_entries (date, memo, source, source_id, reverses, created_by)
  values (coalesce(p_date, public.cairo_today()), nullif(btrim(coalesce(p_memo, '')), ''), p_source, p_source_id, p_reverses, auth.uid())
  returning id into v_id;
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) loop
    d := round(coalesce((l->>'dr')::numeric, 0), 2); c := round(coalesce((l->>'cr')::numeric, 0), 2);
    if d < 0 then c := c - d; d := 0; end if;
    if c < 0 then d := d - c; c := 0; end if;
    if d > 0 and c > 0 then d := d - c; c := 0; if d < 0 then c := -d; d := 0; end if; end if;
    continue when d = 0 and c = 0;
    if l ? 'acc' then select * into v_acc from public.accounts where id = (l->>'acc')::uuid;
    else select * into v_acc from public.accounts where sys = l->>'sys'; end if;
    if v_acc.id is null then raise exception 'حساب غير موجود في القيد'; end if;
    if v_acc.is_group then raise exception 'مينفعش تقيّد على حساب مجموعة (%)', v_acc.name; end if;
    if v_acc.party is not null and nullif(l->>'party', '') is null then raise exception 'حساب «%» محتاج تختار (عميل / مورد / مندوب)', v_acc.name; end if;
    insert into public.journal_lines (entry_id, account_id, debit, credit, party_type, party_id, memo)
    values (v_id, v_acc.id, d, c, v_acc.party, case when v_acc.party is null then null else (l->>'party')::uuid end, nullif(l->>'memo', ''));
    v_dr := v_dr + d; v_cr := v_cr + c; v_n := v_n + 1;
    v_acc := null;
  end loop;
  if v_n = 0 then delete from public.journal_entries where id = v_id; return null; end if;
  if v_n < 2 or abs(v_dr - v_cr) > 0.004 then
    raise exception 'القيد مش متوازن: المدين % والدائن %', v_dr, v_cr;
  end if;
  return v_id;
end $$;

create or replace function public.reverse_entry(p_id uuid, p_memo text default null, p_date date default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_e public.journal_entries; v_id uuid;
begin
  select * into v_e from public.journal_entries where id = p_id for update;
  if not found or v_e.reversed or v_e.source = 'reversal' then return null; end if;
  insert into public.journal_entries (date, memo, source, source_id, reverses, created_by)
  values (coalesce(p_date, greatest(public.cairo_today(), v_e.date)), coalesce(p_memo, 'عكس قيد #' || v_e.no || coalesce(' — ' || v_e.memo, '')), 'reversal', v_e.source_id, v_e.id, auth.uid())
  returning id into v_id;
  insert into public.journal_lines (entry_id, account_id, debit, credit, party_type, party_id, memo)
  select v_id, account_id, credit, debit, party_type, party_id, memo from public.journal_lines where entry_id = p_id;
  update public.journal_entries set reversed = true where id = p_id;
  return v_id;
end $$;

create or replace function public.reverse_source(p_source text, p_source_id uuid, p_memo text default null)
returns integer language plpgsql security definer set search_path = public as $$
declare e record; n int := 0;
begin
  for e in select id from public.journal_entries where source = p_source and source_id = p_source_id and not reversed order by no loop
    perform public.reverse_entry(e.id, p_memo); n := n + 1;
  end loop;
  return n;
end $$;

-- ============================ القيود التلقائية ============================
-- الفاتورة: من حـ/ العملاء إلى حـ/ المبيعات • من حـ/ تكلفة المبيعات إلى حـ/ المخزون • العمولة
create or replace function public.post_invoice(p_invoice uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_inv public.invoices; v_cost numeric; v_had int; v_date date;
begin
  select * into v_inv from public.invoices where id = p_invoice;
  if not found or v_inv.pre_acc then return; end if;
  v_had := public.reverse_source('invoice', p_invoice, 'تعديل فاتورة #' || v_inv.no);
  v_date := case when v_had = 0 then (v_inv.created_at at time zone 'Africa/Cairo')::date else public.cairo_today() end;
  select cost into v_cost from public.invoice_costs where invoice_id = p_invoice;
  if coalesce(v_inv.total, 0) <= 0 then return; end if;
  perform public.post_entry(v_date, 'فاتورة #' || v_inv.no || ' — ' || coalesce(v_inv.customer_name, ''), 'invoice', p_invoice, jsonb_build_array(
    jsonb_build_object('sys', 'ar', 'dr', v_inv.total, 'party', v_inv.customer_id),
    jsonb_build_object('sys', 'sales', 'cr', v_inv.total),
    jsonb_build_object('sys', 'cogs', 'dr', coalesce(v_cost, 0)),
    jsonb_build_object('sys', 'inventory', 'cr', coalesce(v_cost, 0)),
    jsonb_build_object('sys', 'comm_exp', 'dr', coalesce(v_inv.commission, 0)),
    jsonb_build_object('sys', 'comm_payable', 'cr', coalesce(v_inv.commission, 0), 'party', v_inv.rep_id)));
end $$;

create or replace function public.trg_invoice_cost_post() returns trigger
language plpgsql security definer set search_path = public as $$
begin perform public.post_invoice(new.invoice_id); return new; end $$;
drop trigger if exists invoice_costs_post on public.invoice_costs;
create trigger invoice_costs_post after insert or update on public.invoice_costs for each row execute function public.trg_invoice_cost_post();

create or replace function public.trg_invoice_delete_post() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not old.pre_acc then
    perform public.reverse_source('invoice', old.id, 'إلغاء فاتورة #' || old.no);
    -- اللي العميل دفعه بيفضل رصيد ليه (يتخصم من الجاي أو المحاسب يرجّعهوله بسند صرف)
  end if;
  return old;
end $$;
drop trigger if exists invoices_delete_post on public.invoices;
create trigger invoices_delete_post before delete on public.invoices for each row execute function public.trg_invoice_delete_post();

-- التحصيل: من حـ/ عهدة المندوب (أو الخزينة) إلى حـ/ العميل
create or replace function public.trg_payment_post() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_cust text;
begin
  select shop into v_cust from public.customers where id = new.customer_id;
  if tg_op = 'INSERT' and not new.voided then
    perform public.post_entry(new.date, 'تحصيل #' || new.no || ' من ' || coalesce(v_cust, '') || coalesce(' — ' || new.note, ''), 'payment', new.id, jsonb_build_array(
      case when new.account_id is not null then jsonb_build_object('acc', new.account_id, 'dr', new.amount)
           else jsonb_build_object('sys', 'rep_custody', 'dr', new.amount, 'party', new.rep_id) end,
      jsonb_build_object('sys', 'ar', 'cr', new.amount, 'party', new.customer_id)));
  elsif tg_op = 'UPDATE' and new.voided and not old.voided then
    perform public.reverse_source('payment', new.id, 'إلغاء تحصيل #' || new.no || coalesce(' — ' || new.void_reason, ''));
  end if;
  return new;
end $$;
drop trigger if exists customer_payments_post on public.customer_payments;
create trigger customer_payments_post after insert or update on public.customer_payments for each row execute function public.trg_payment_post();

-- استلام بضاعة بالكمية (من مسؤول المخزن): من حـ/ المخزون إلى حـ/ بضاعة تحت التسوية بالتكلفة الحالية
create or replace function public.trg_stock_receipt_post() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_unit numeric; v_val numeric; v_name text;
begin
  if new.type <> 'receipt' or coalesce(new.from_kind, '') <> 'supplier' or coalesce(current_setting('app.skip_inv_post', true), '') = 'on' then return new; end if;
  select (coalesce(c.raw, 0) + coalesce(c.pack, 0) * public.pack_size()) / public.pack_size()::numeric into v_unit from public.product_costs c where c.product_id = new.product_id;
  v_val := round(new.qty * coalesce(v_unit, 0), 2);
  if v_val <= 0 then return new; end if;
  select short into v_name from public.products where id = new.product_id;
  perform public.post_entry(public.cairo_today(), 'استلام بضاعة: ' || public.fmt_qty(new.qty::bigint) || ' ' || coalesce(v_name, '') || coalesce(' — ' || new.note, ''), 'stock', null, jsonb_build_array(
    jsonb_build_object('sys', 'inventory', 'dr', v_val), jsonb_build_object('sys', 'grni', 'cr', v_val)));
  return new;
end $$;
drop trigger if exists stock_moves_post on public.stock_moves;
create trigger stock_moves_post after insert on public.stock_moves for each row execute function public.trg_stock_receipt_post();

-- ============================ البيع النقدي والآجل ============================
create or replace function public.customer_balance(p_customer uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l
   where l.account_id = public.acc_id('ar') and l.party_id = p_customer;
$$;

create or replace function public.can_see_customer(p_customer uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.can_account() or exists (select 1 from public.customers c where c.id = p_customer and public.is_active_user()
         and (c.route = any(public.my_routes()) or c.created_by = auth.uid()));
$$;

-- البيعة + المدفوع منها (الباقي بيتسجل آجل على العميل)
create or replace function public.sell(p_customer uuid, p_items jsonb, p_paid numeric default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v jsonb; v_paid numeric; v_lim numeric; v_bal numeric; v_inv uuid;
begin
  v := public.create_invoice(p_customer, p_items);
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

-- المندوب بيحصّل من عميل (فلوس قديمة) — بتدخل عهدته
create or replace function public.collect_payment(p_customer uuid, p_amount numeric, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.customer_payments;
begin
  if not public.is_active_user() or not public.can_see_customer(p_customer) then raise exception 'غير مسموح'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'اكتب مبلغ صحيح'; end if;
  insert into public.customer_payments (customer_id, amount, rep_id, note)
  values (p_customer, round(p_amount, 2), auth.uid(), nullif(btrim(coalesce(p_note, '')), '')) returning * into v;
  return jsonb_build_object('id', v.id, 'no', v.no, 'amount', v.amount, 'balance', public.customer_balance(p_customer));
end $$;

-- المحاسب بيستلم من العميل في الخزينة أو البنك
create or replace function public.receive_payment(p_customer uuid, p_amount numeric, p_account uuid, p_date date default null, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'اكتب مبلغ صحيح'; end if;
  if not exists (select 1 from public.accounts where id = p_account and kind is not null and active) then raise exception 'اختار خزينة أو بنك'; end if;
  insert into public.customer_payments (customer_id, amount, account_id, date, note)
  values (p_customer, round(p_amount, 2), p_account, coalesce(p_date, public.cairo_today()), nullif(btrim(coalesce(p_note, '')), '')) returning id into v;
  return v;
end $$;

create or replace function public.void_payment(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if btrim(coalesce(p_reason, '')) = '' then raise exception 'اكتب سبب الإلغاء'; end if;
  update public.customer_payments set voided = true, voided_at = now(), void_reason = btrim(p_reason) where id = p_id and not voided;
  if not found then raise exception 'التحصيل مش موجود أو ملغي'; end if;
end $$;

create or replace function public.set_credit_limit(p_customer uuid, p_limit numeric)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  update public.customers set credit_limit = case when p_limit is null or p_limit < 0 then null else round(p_limit, 2) end where id = p_customer;
end $$;

-- ============================ عهدة المناديب والتوريد ============================
create or replace function public.rep_custody(p_rep uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l where l.account_id = public.acc_id('rep_custody') and l.party_id = p_rep;
$$;

create or replace function public.request_handover(p_amount numeric, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; v_have numeric; v_pending numeric;
begin
  if not public.is_active_user() or public.can_account() then raise exception 'غير مسموح'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'اكتب مبلغ صحيح'; end if;
  v_have := public.rep_custody(auth.uid());
  select coalesce(sum(amount), 0) into v_pending from public.cash_handovers where rep_id = auth.uid() and status = 'pending';
  if p_amount > v_have - v_pending + 0.005 then raise exception 'المبلغ أكبر من اللي في عهدتك (% ج.م، منهم % مستني تأكيد)', round(v_have, 2), round(v_pending, 2); end if;
  insert into public.cash_handovers (rep_id, amount, note) values (auth.uid(), round(p_amount, 2), nullif(btrim(coalesce(p_note, '')), '')) returning id into v;
  return v;
end $$;

create or replace function public.decide_handover(p_id uuid, p_approve boolean, p_received numeric default null, p_account uuid default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare h public.cash_handovers; v_rec numeric; v_name text;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  select * into h from public.cash_handovers where id = p_id for update;
  if not found or h.status <> 'pending' then raise exception 'الطلب ده اتقرر قبل كده'; end if;
  if not p_approve then
    update public.cash_handovers set status = 'rejected', decided_by = auth.uid(), decided_at = now(), decision_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
    return;
  end if;
  if not exists (select 1 from public.accounts where id = p_account and kind is not null and active) then raise exception 'اختار الخزينة اللي استلمت فيها'; end if;
  v_rec := round(coalesce(p_received, h.amount), 2);
  if v_rec <= 0 then raise exception 'اكتب المبلغ اللي استلمته'; end if;
  select name into v_name from public.profiles where id = h.rep_id;
  update public.cash_handovers set status = 'confirmed', received = v_rec, account_id = p_account, decided_by = auth.uid(), decided_at = now(),
    decision_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  perform public.post_entry(public.cairo_today(), 'توريد نقدية #' || h.no || ' من ' || coalesce(v_name, '') ||
      case when v_rec < h.amount then ' (المطلوب ' || h.amount || ' والمستلم ' || v_rec || ')' else '' end, 'handover', h.id, jsonb_build_array(
    jsonb_build_object('acc', p_account, 'dr', v_rec),
    jsonb_build_object('sys', 'rep_custody', 'cr', v_rec, 'party', h.rep_id)));
end $$;

-- المحاسب بيستلم من المندوب على طول (من غير طلب)
create or replace function public.receive_from_rep(p_rep uuid, p_amount numeric, p_account uuid, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'اكتب مبلغ صحيح'; end if;
  insert into public.cash_handovers (rep_id, amount, note) values (p_rep, round(p_amount, 2), nullif(btrim(coalesce(p_note, '')), '')) returning id into v;
  perform public.decide_handover(v, true, p_amount, p_account, p_note);
  return v;
end $$;

-- ============================ السندات والقيود اليدوية ============================
-- سند قبض (فلوس داخلة الخزينة) أو سند صرف (فلوس خارجة)
create or replace function public.record_voucher(p_kind text, p_date date, p_box uuid, p_account uuid, p_party uuid, p_amount numeric, p_memo text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_acc public.accounts; v_amt numeric := round(coalesce(p_amount, 0), 2);
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if p_kind not in ('receipt', 'disbursement') then raise exception 'نوع السند غير صحيح'; end if;
  if v_amt <= 0 then raise exception 'اكتب مبلغ صحيح'; end if;
  if not exists (select 1 from public.accounts where id = p_box and kind is not null and active) then raise exception 'اختار الخزينة أو البنك'; end if;
  select * into v_acc from public.accounts where id = p_account;
  if v_acc.id is null or v_acc.is_group or not v_acc.active then raise exception 'اختار الحساب'; end if;
  if v_acc.id = p_box then raise exception 'الحساب لازم يكون غير الخزينة'; end if;
  if p_kind = 'receipt' and v_acc.sys = 'ar' then
    return public.receive_payment(p_party, v_amt, p_box, p_date, p_memo);
  end if;
  if p_kind = 'receipt' then
    return public.post_entry(p_date, coalesce(nullif(btrim(p_memo), ''), 'سند قبض'), 'receipt', null, jsonb_build_array(
      jsonb_build_object('acc', p_box, 'dr', v_amt), jsonb_build_object('acc', v_acc.id, 'cr', v_amt, 'party', p_party)));
  end if;
  return public.post_entry(p_date, coalesce(nullif(btrim(p_memo), ''), 'سند صرف'), 'disbursement', null, jsonb_build_array(
    jsonb_build_object('acc', v_acc.id, 'dr', v_amt, 'party', p_party), jsonb_build_object('acc', p_box, 'cr', v_amt)));
end $$;

-- فاتورة مورد آجلة: من حـ/ (مخزون أو مصروف أو بضاعة تحت التسوية) إلى حـ/ الموردين
create or replace function public.record_bill(p_date date, p_supplier uuid, p_account uuid, p_amount numeric, p_memo text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_amt numeric := round(coalesce(p_amount, 0), 2);
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if v_amt <= 0 then raise exception 'اكتب مبلغ صحيح'; end if;
  if not exists (select 1 from public.suppliers where id = p_supplier) then raise exception 'اختار المورد'; end if;
  return public.post_entry(p_date, coalesce(nullif(btrim(p_memo), ''), 'فاتورة مورد'), 'bill', p_supplier, jsonb_build_array(
    jsonb_build_object('acc', p_account, 'dr', v_amt), jsonb_build_object('sys', 'ap', 'cr', v_amt, 'party', p_supplier)));
end $$;

create or replace function public.post_manual(p_date date, p_memo text, p_lines jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if btrim(coalesce(p_memo, '')) = '' then raise exception 'اكتب بيان القيد'; end if;
  if exists (select 1 from jsonb_array_elements(p_lines) l where not (l ? 'acc')) then raise exception 'كل سطر لازم يكون ليه حساب'; end if;
  v := public.post_entry(p_date, p_memo, 'manual', null, p_lines);
  if v is null then raise exception 'القيد فاضي'; end if;
  return v;
end $$;

create or replace function public.void_entry(p_id uuid, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare e public.journal_entries; v_lock date;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  select * into e from public.journal_entries where id = p_id;
  if not found then raise exception 'القيد غير موجود'; end if;
  if e.reversed then raise exception 'القيد ده اتعكس قبل كده'; end if;
  if e.source not in ('manual', 'receipt', 'disbursement', 'bill', 'adjust', 'opening', 'stock', 'purchase') then
    raise exception 'القيد ده تلقائي: اتعامل معاه من مكانه (إلغاء الفاتورة أو التحصيل أو التوريد)';
  end if;
  if btrim(coalesce(p_reason, '')) = '' then raise exception 'اكتب سبب الإلغاء'; end if;
  select books_locked_until into v_lock from public.app_settings where id = 1;
  if v_lock is not null and public.cairo_today() <= v_lock then raise exception 'الدفاتر مقفولة'; end if;
  return public.reverse_entry(p_id, 'إلغاء قيد #' || e.no || ': ' || btrim(p_reason));
end $$;

create or replace function public.set_books_lock(p_date date)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  update public.app_settings set books_locked_until = p_date where id = 1;
end $$;

-- ============================ التقارير ============================
create or replace function public.account_balances(p_from date, p_to date)
returns table (account_id uuid, opening numeric, debit numeric, credit numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  return query
  select l.account_id,
         coalesce(sum(l.debit - l.credit) filter (where e.date < p_from), 0)::numeric,
         coalesce(sum(l.debit) filter (where e.date >= p_from and e.date <= p_to), 0)::numeric,
         coalesce(sum(l.credit) filter (where e.date >= p_from and e.date <= p_to), 0)::numeric
    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where e.date <= p_to
   group by l.account_id;
end $$;

-- أرصدة الحسابات الفرعية (عملاء / موردين / مناديب)
create or replace function public.party_balances(p_sys text)
returns table (party_id uuid, balance numeric, last_date date)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  return query
  select l.party_id, sum(l.debit - l.credit)::numeric, max(e.date)
    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.account_id = public.acc_id(p_sys) and l.party_id is not null
   group by l.party_id;
end $$;

-- أرصدة العملاء: المحاسب بيشوف الكل، والمندوب عملاءه بس
create or replace function public.customer_balances()
returns table (customer_id uuid, balance numeric)
language sql stable security definer set search_path = public as $$
  select l.party_id, sum(l.debit - l.credit)::numeric
    from public.journal_lines l
   where l.account_id = public.acc_id('ar') and l.party_id is not null and public.can_see_customer(l.party_id)
   group by l.party_id;
$$;

-- عهدة وعمولة المناديب: المحاسب بيشوف الكل، والمندوب نفسه
create or replace function public.rep_balances()
returns table (rep_id uuid, custody numeric, commission_due numeric)
language sql stable security definer set search_path = public as $$
  select p.id,
         coalesce((select sum(l.debit - l.credit) from public.journal_lines l where l.account_id = public.acc_id('rep_custody') and l.party_id = p.id), 0)::numeric,
         coalesce((select sum(l.credit - l.debit) from public.journal_lines l where l.account_id = public.acc_id('comm_payable') and l.party_id = p.id), 0)::numeric
    from public.profiles p
   where p.role = 'rep' and (public.can_account() or p.id = auth.uid());
$$;

-- كشف حساب (أي حساب، ولو ليه حسابات فرعية تختار الطرف)
create or replace function public.account_ledger(p_account uuid, p_party uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_acc public.accounts; v_open numeric; v_rows jsonb;
begin
  select * into v_acc from public.accounts where id = p_account;
  if v_acc.id is null then raise exception 'الحساب غير موجود'; end if;
  if not public.can_account() then
    if not ((v_acc.sys = 'ar' and p_party is not null and public.can_see_customer(p_party))
         or (v_acc.sys in ('rep_custody', 'comm_payable') and p_party = auth.uid())) then raise exception 'غير مسموح'; end if;
  end if;
  select coalesce(sum(l.debit - l.credit), 0) into v_open
    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.account_id = p_account and (p_party is null or l.party_id = p_party) and e.date < p_from;
  select coalesce(jsonb_agg(r order by r.date, r.no, r.line), '[]'::jsonb) into v_rows from (
    select e.date, e.no, l.id as line, e.memo, e.source, e.source_id, e.id as entry_id, l.debit, l.credit, l.party_id, l.memo as line_memo
      from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
     where l.account_id = p_account and (p_party is null or l.party_id = p_party) and e.date between p_from and p_to
  ) r;
  return jsonb_build_object('opening', v_open, 'rows', v_rows);
end $$;

-- كشف حساب بالنوع (للمندوب: عهدته وعمولته وكشف حساب عملائه)
create or replace function public.party_statement(p_sys text, p_party uuid, p_from date, p_to date)
returns jsonb language sql stable security definer set search_path = public as $$
  select public.account_ledger(public.acc_id(p_sys), p_party, p_from, p_to);
$$;

-- مطابقة المخزون: رصيد حساب المخزون في الدفاتر مقابل قيمة البضاعة الفعلية بالتكلفة الحالية
create or replace function public.stock_value() returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(q.qty * (coalesce(c.raw, 0) + coalesce(c.pack, 0) * public.pack_size()) / public.pack_size()::numeric), 0)
    from (select product_id, sum(qty) qty from (select product_id, qty from public.warehouse_stock union all select product_id, qty from public.van_stock) s group by product_id) q
    left join public.product_costs c on c.product_id = q.product_id;
$$;
create or replace function public.inventory_check()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_book numeric;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  select coalesce(sum(debit - credit), 0) into v_book from public.journal_lines where account_id = public.acc_id('inventory');
  return jsonb_build_object('book', round(v_book, 2), 'actual', round(public.stock_value(), 2));
end $$;
create or replace function public.adjust_inventory(p_memo text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v jsonb; d numeric;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  v := public.inventory_check(); d := (v->>'actual')::numeric - (v->>'book')::numeric;
  if abs(d) < 0.01 then raise exception 'المخزون متطابق، مفيش تسوية'; end if;
  return public.post_entry(public.cairo_today(), coalesce(nullif(btrim(p_memo), ''), 'تسوية المخزون مع الجرد الفعلي'), 'adjust', null, jsonb_build_array(
    jsonb_build_object('sys', 'inventory', 'dr', d), jsonb_build_object('sys', 'inv_adj', 'cr', d)));
end $$;

create or replace function public.post_opening_inventory()
returns void language plpgsql security definer set search_path = public as $$
declare v numeric := round(public.stock_value(), 2);
begin
  if v > 0 then
    perform public.post_entry(public.cairo_today(), 'رصيد افتتاحي: المخزون الحالي بالتكلفة', 'opening', null, jsonb_build_array(
      jsonb_build_object('sys', 'inventory', 'dr', v), jsonb_build_object('sys', 'opening', 'cr', v)));
  end if;
end $$;
-- ============================ دفعة الشراء/الإنتاج بقيدها ============================
drop function if exists public.add_purchase(text, integer, jsonb, text, boolean, uuid);
create or replace function public.add_purchase(p_product text, p_packets integer, p_items jsonb, p_note text default null,
  p_update_cost boolean default true, p_warehouse uuid default null,
  p_pay_account uuid default null, p_supplier uuid default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_ps int := public.pack_size();
  v_wh uuid := p_warehouse;
  v_have numeric; v_old jsonb; v_new jsonb := '[]'::jsonb; x jsonb; o jsonb;
  v_unit numeric; v_per_pack numeric; v_per_unit numeric;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if coalesce(p_packets, 0) <= 0 then raise exception 'اكتب عدد باكتات صحيح'; end if;
  if not exists (select 1 from public.products where id = p_product) then raise exception 'صنف غير موجود'; end if;
  if v_wh is null then select id into v_wh from public.warehouses where active order by created_at limit 1; end if;
  p_items := coalesce(p_items, '[]'::jsonb);
  select coalesce(sum((e->>'amount')::numeric) filter (where coalesce(e->>'per', 'pack') = 'pack'), 0),
         coalesce(sum((e->>'amount')::numeric) filter (where e->>'per' = 'unit'), 0)
    into v_per_pack, v_per_unit from jsonb_array_elements(p_items) e;
  v_unit := v_per_pack + v_per_unit * v_ps;

  if p_update_cost and jsonb_array_length(p_items) > 0 then
    select (coalesce((select sum(qty) from public.warehouse_stock where product_id = p_product), 0)
          + coalesce((select sum(qty) from public.van_stock where product_id = p_product), 0))::numeric / v_ps into v_have;
    v_have := greatest(coalesce(v_have, 0), 0);
    select coalesce(items, '[]'::jsonb) into v_old from public.product_costs where product_id = p_product;
    v_old := coalesce(v_old, '[]'::jsonb);
    -- كل بند في الدفعة: متوسط مرجّح مع نفس البند القديم (بنفس الاسم والنوع)
    for x in select * from jsonb_array_elements(p_items) loop
      select e into o from jsonb_array_elements(v_old) e where e->>'name' = x->>'name' and coalesce(e->>'per', 'pack') = coalesce(x->>'per', 'pack') limit 1;
      v_new := v_new || jsonb_build_object('name', x->>'name', 'per', coalesce(x->>'per', 'pack'), 'amount',
        round((v_have * coalesce((o->>'amount')::numeric, (x->>'amount')::numeric) + p_packets * (x->>'amount')::numeric) / (v_have + p_packets), 3));
    end loop;
    -- البنود القديمة اللي مش في الدفعة بتفضل زي ما هي
    for o in select * from jsonb_array_elements(v_old) loop
      if not exists (select 1 from jsonb_array_elements(p_items) e where e->>'name' = o->>'name' and coalesce(e->>'per', 'pack') = coalesce(o->>'per', 'pack')) then
        v_new := v_new || o;
      end if;
    end loop;
    insert into public.product_costs (product_id, items) values (p_product, v_new)
    on conflict (product_id) do update set items = excluded.items;
  end if;

  -- القيد بيتعمل تحت (بتكلفة الدفعة)، فمتسجلش استلام بالتكلفة الحالية
  perform set_config('app.skip_inv_post', 'on', true);
  insert into public.warehouse_stock (warehouse_id, product_id, qty) values (v_wh, p_product, p_packets * v_ps)
  on conflict (warehouse_id, product_id) do update set qty = public.warehouse_stock.qty + excluded.qty;
  insert into public.stock_moves (type, product_id, qty, from_kind, to_kind, to_id, by_user, note)
  values ('receipt', p_product, p_packets * v_ps, 'supplier', 'warehouse', v_wh, auth.uid(), coalesce(nullif(p_note, ''), 'دفعة شراء / إنتاج'));
  insert into public.batches (product_id, kilos, packets, tier, pack, raw_kg, cost, note, warehouse_id, items, unit_cost)
  values (p_product, 0, p_packets, null, v_per_unit, v_per_pack, round(p_packets * v_unit, 2),
          coalesce(nullif(p_note, ''), 'دفعة شراء / إنتاج'), v_wh, p_items, round(v_unit, 3));
  perform set_config('app.skip_inv_post', 'off', true);
  -- القيد: من حـ/ المخزون إلى حـ/ الخزينة (اتدفعت) أو حـ/ المورد (آجل) أو بضاعة تحت التسوية
  if round(p_packets * v_unit, 2) > 0 then
    perform public.post_entry(public.cairo_today(), 'دفعة شراء/إنتاج: ' || p_packets || ' باكتة ' || coalesce((select short from public.products where id = p_product), '') || coalesce(' — ' || nullif(p_note, ''), ''),
      'purchase', p_supplier, jsonb_build_array(
        jsonb_build_object('sys', 'inventory', 'dr', round(p_packets * v_unit, 2)),
        case when p_pay_account is not null then jsonb_build_object('acc', p_pay_account, 'cr', round(p_packets * v_unit, 2))
             when p_supplier is not null then jsonb_build_object('sys', 'ap', 'cr', round(p_packets * v_unit, 2), 'party', p_supplier)
             else jsonb_build_object('sys', 'grni', 'cr', round(p_packets * v_unit, 2)) end));
  end if;
end $$;

create or replace function public.admin_create_user(p_username text, p_password text, p_name text,
  p_phone text, p_target numeric, p_commission numeric, p_routes text[], p_active boolean,
  p_role text default 'rep', p_warehouse uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_user text := lower(btrim(p_username));
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if coalesce(p_role, 'rep') not in ('rep', 'keeper', 'accountant') then raise exception 'نوع الموظف غير صحيح'; end if;
  if v_user !~ '^[a-z0-9._-]{3,30}$' then raise exception 'اسم المستخدم: حروف إنجليزي صغيرة وأرقام فقط (3 حروف على الأقل)'; end if;
  if length(p_password) < 6 then raise exception 'كلمة المرور لازم تكون 6 حروف أو أرقام على الأقل'; end if;
  if exists (select 1 from public.profiles where username = v_user) then raise exception 'اسم المستخدم مستخدم بالفعل'; end if;
  v_id := public._create_login(v_user, p_password);
  insert into public.profiles (id, role, name, username, phone, target, commission, routes, active, warehouse_id)
  values (v_id, coalesce(p_role, 'rep'), p_name, v_user, p_phone, coalesce(p_target, 0), coalesce(p_commission, 0),
          coalesce(p_routes, '{}'), coalesce(p_active, true), p_warehouse);
  return v_id;
end $$;

create or replace function public.admin_update_user(p_id uuid, p_username text, p_password text, p_name text,
  p_phone text, p_target numeric, p_commission numeric, p_routes text[], p_active boolean,
  p_role text default null, p_warehouse uuid default null)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare v_user text := lower(btrim(p_username)); v_old public.profiles;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  select * into v_old from public.profiles where id = p_id;
  if not found then raise exception 'الموظف غير موجود'; end if;
  if v_user !~ '^[a-z0-9._-]{3,30}$' then raise exception 'اسم المستخدم: حروف إنجليزي صغيرة وأرقام فقط (3 حروف على الأقل)'; end if;
  if exists (select 1 from public.profiles where username = v_user and id <> p_id) then raise exception 'اسم المستخدم مستخدم بالفعل'; end if;
  if p_id = auth.uid() and coalesce(p_active, true) = false then raise exception 'لا يمكنك إيقاف حسابك'; end if;
  if p_role is not null and v_old.role = 'admin' and p_role <> 'admin' then raise exception 'مينفعش تغيّر نوع حساب الأدمن'; end if;
  if p_role is not null and p_role not in ('rep', 'keeper', 'accountant', 'admin') then raise exception 'نوع الموظف غير صحيح'; end if;
  update public.profiles set username = v_user, name = p_name, phone = p_phone, target = coalesce(p_target, 0),
    commission = coalesce(p_commission, 0), routes = coalesce(p_routes, '{}'), active = coalesce(p_active, true),
    role = coalesce(p_role, role), warehouse_id = p_warehouse
  where id = p_id;
  update auth.users set email = v_user || '@coffee.local', updated_at = now() where id = p_id;
  update auth.identities set identity_data = identity_data || jsonb_build_object('email', v_user || '@coffee.local')
   where user_id = p_id and provider = 'email';
  if p_password is not null and p_password <> '' then
    if length(p_password) < 6 then raise exception 'كلمة المرور لازم تكون 6 حروف أو أرقام على الأقل'; end if;
    update auth.users set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')), updated_at = now() where id = p_id;
  end if;
end $$;

create or replace function public.start_fresh(p_confirm text, p_delete_customers boolean default true, p_delete_staff boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if btrim(coalesce(p_confirm, '')) <> 'امسح' then raise exception 'اكتب كلمة «امسح» للتأكيد'; end if;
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

create or replace function public.reset_demo()
returns void language plpgsql security definer set search_path = public as $$
declare v_wh uuid; v_ps int := public.pack_size();
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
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
  insert into public.warehouse_stock (warehouse_id, product_id, qty) select v_wh, id, 100 * v_ps from public.products where active;
  insert into public.stock_moves (type, product_id, qty, to_kind, to_id, by_user, note)
    select 'opening', id, 100 * v_ps, 'warehouse', v_wh, auth.uid(), 'مخزون افتتاحي' from public.products where active;
  perform setval('public.invoice_no_seq', 1001, false);
  perform public.post_opening_inventory();
end $$;

-- ============================ الحماية والصلاحيات ============================
drop trigger if exists maintenance_guard on public.customer_payments;
create trigger maintenance_guard before insert on public.customer_payments for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.cash_handovers;
create trigger maintenance_guard before insert on public.cash_handovers for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.journal_entries;
create trigger maintenance_guard before insert on public.journal_entries for each row execute function public.block_in_maintenance();

revoke all on function public.post_entry(date, text, text, uuid, jsonb, uuid), public.reverse_entry(uuid, text, date),
  public.reverse_source(text, uuid, text), public.post_invoice(uuid), public.post_opening_inventory() from public, anon, authenticated;
revoke all on function public.is_accountant(), public.can_account(), public.acc_id(text), public.customer_balance(uuid), public.can_see_customer(uuid),
  public.sell(uuid, jsonb, numeric), public.collect_payment(uuid, numeric, text), public.receive_payment(uuid, numeric, uuid, date, text),
  public.void_payment(uuid, text), public.set_credit_limit(uuid, numeric), public.rep_custody(uuid), public.request_handover(numeric, text),
  public.decide_handover(uuid, boolean, numeric, uuid, text), public.receive_from_rep(uuid, numeric, uuid, text),
  public.record_voucher(text, date, uuid, uuid, uuid, numeric, text), public.record_bill(date, uuid, uuid, numeric, text),
  public.post_manual(date, text, jsonb), public.void_entry(uuid, text), public.set_books_lock(date),
  public.account_balances(date, date), public.party_balances(text), public.customer_balances(), public.rep_balances(),
  public.account_ledger(uuid, uuid, date, date), public.party_statement(text, uuid, date, date), public.stock_value(), public.inventory_check(), public.adjust_inventory(text),
  public.add_purchase(text, integer, jsonb, text, boolean, uuid, uuid, uuid) from public, anon;
grant execute on function public.is_accountant(), public.can_account(), public.acc_id(text), public.customer_balance(uuid), public.can_see_customer(uuid),
  public.sell(uuid, jsonb, numeric), public.collect_payment(uuid, numeric, text), public.receive_payment(uuid, numeric, uuid, date, text),
  public.void_payment(uuid, text), public.set_credit_limit(uuid, numeric), public.rep_custody(uuid), public.request_handover(numeric, text),
  public.decide_handover(uuid, boolean, numeric, uuid, text), public.receive_from_rep(uuid, numeric, uuid, text),
  public.record_voucher(text, date, uuid, uuid, uuid, numeric, text), public.record_bill(date, uuid, uuid, numeric, text),
  public.post_manual(date, text, jsonb), public.void_entry(uuid, text), public.set_books_lock(date),
  public.account_balances(date, date), public.party_balances(text), public.customer_balances(), public.rep_balances(),
  public.account_ledger(uuid, uuid, date, date), public.party_statement(text, uuid, date, date), public.stock_value(), public.inventory_check(), public.adjust_inventory(text),
  public.add_purchase(text, integer, jsonb, text, boolean, uuid, uuid, uuid) to authenticated;
grant select, insert, update, delete on public.accounts, public.suppliers to authenticated;
grant select on public.journal_entries, public.journal_lines, public.customer_payments, public.cash_handovers to authenticated;

do $$ declare t text; begin
  foreach t in array array['accounts', 'suppliers', 'customer_payments', 'cash_handovers'] loop
    begin execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null; when undefined_object then null; end;
  end loop;
end $$;

-- الرصيد الافتتاحي للمخزون (مرة واحدة)
do $$ begin
  if not exists (select 1 from public.journal_entries where source = 'opening' and memo like 'رصيد افتتاحي: المخزون%') then
    perform public.post_opening_inventory();
  end if;
end $$;

-- تم ✔
