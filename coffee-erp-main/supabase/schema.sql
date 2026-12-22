-- =====================================================================
--  بن التلقيمة بالجملة — قاعدة بيانات Supabase
--  انسخ الملف كله والصقه في Supabase → SQL Editor → New query → Run
--  آمن لإعادة التشغيل على مشروع جديد فقط (يمسح الجداول لو موجودة).
-- =====================================================================

-- تنظيف (لو شغّلت الملف قبل كده)
drop table if exists public.support_access, public.wh_transfers, public.audit_log, public.day_closings, public.attendance, public.vendor_auth, public.sales_returns, public.payroll, public.emp_advances, public.employees, public.treasury_tx, public.cash_categories, public.branches, public.calls, public.stock_counts, public.offers, public.journal_lines, public.journal_entries, public.customer_payments, public.cash_handovers, public.suppliers, public.accounts, public.stock_moves, public.load_requests, public.shifts, public.van_stock, public.warehouse_stock, public.warehouses, public.app_settings, public.rep_location_log, public.rep_locations, public.invoice_edit_requests, public.invoice_costs, public.invoice_items, public.invoices,
  public.batches, public.customers, public.product_costs, public.products, public.profiles, public.license cascade;
drop sequence if exists public.invoice_no_seq, public.customer_code_seq, public.journal_no_seq, public.payment_no_seq, public.handover_no_seq, public.stock_count_no_seq, public.treasury_no_seq, public.advance_no_seq, public.return_no_seq;

-- ============================ الجداول ============================

-- الموظفين: الأدمن والمناديب (مربوطين بحسابات الدخول في auth.users)
create table public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  role        text not null default 'rep' check (role in ('admin','rep')),
  name        text not null,
  username    text not null unique,
  phone       text,
  target      numeric(12,2) not null default 0,
  commission  numeric(5,2)  not null default 0 check (commission between 0 and 100),
  routes      text[] not null default '{}',
  active      boolean not null default true,
  created_at  timestamptz not null default now()
);

-- المنتجات: البيانات اللي يشوفها المندوب (السعر والمخزون فقط)
create table public.products (
  id     text primary key,
  name   text not null,
  short  text not null,
  price  numeric(10,2) not null check (price >= 0),
  stock  integer not null default 0 check (stock >= 0)
);

-- التكاليف السرية: الأدمن فقط
create table public.product_costs (
  product_id text primary key references public.products(id) on delete cascade,
  raw        numeric(10,2) not null default 0,   -- بن خام للنص كيلو
  pack       numeric(10,3) not null default 0    -- تغليف للظرف
);

-- العملاء
create sequence public.customer_code_seq start 1;
create table public.customers (
  id          uuid primary key default gen_random_uuid(),
  code        text,
  shop        text not null,
  contact     text,
  route       text not null,
  address     text,
  phone       text,
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now()
);
create index on public.customers(route);

-- الفواتير
create sequence public.invoice_no_seq start 1001;
create table public.invoices (
  id            uuid primary key default gen_random_uuid(),
  no            bigint not null unique default nextval('public.invoice_no_seq'),
  created_at    timestamptz not null default now(),
  rep_id        uuid references public.profiles(id) on delete restrict,
  rep_name      text,
  customer_id   uuid references public.customers(id) on delete restrict,
  customer_name text,
  route         text,
  total         numeric(12,2) not null default 0,
  comm_rate     numeric(5,2)  not null default 0,
  commission    numeric(12,2) not null default 0
);
create index on public.invoices(rep_id);
create index on public.invoices(customer_id);
create index on public.invoices(created_at desc);

create table public.invoice_items (
  id          bigint generated always as identity primary key,
  invoice_id  uuid not null references public.invoices(id) on delete cascade,
  product_id  text not null references public.products(id),
  name        text not null,
  qty         integer not null check (qty > 0),
  price       numeric(10,2) not null
);
create index on public.invoice_items(invoice_id);

-- تكلفة كل فاتورة (سرية — الأدمن فقط)
create table public.invoice_costs (
  invoice_id uuid primary key references public.invoices(id) on delete cascade,
  cost       numeric(12,2) not null
);

-- دفعات الإنتاج
create table public.batches (
  id          uuid primary key default gen_random_uuid(),
  created_at  timestamptz not null default now(),
  product_id  text not null references public.products(id),
  kilos       numeric(10,2) not null,
  packets     integer not null,
  tier        text,
  pack        numeric(10,3) not null,
  raw_kg      numeric(10,2) not null,
  cost        numeric(12,2) not null,
  note        text
);

-- كود تلقائي للعميل الجديد لو اتساب فاضي
create or replace function public.customer_default_code() returns trigger
language plpgsql as $$
begin
  if new.code is null or btrim(new.code) = '' then
    new.code := case new.route
      when 'العجوزة' then 'AG' when 'الدقي' then 'DK'
      when 'شارع القصر العيني' then 'QE' when 'الطوابق' then 'TW' else 'CU' end
      || '-N' || lpad(nextval('public.customer_code_seq')::text, 3, '0');
  end if;
  return new;
end $$;
create trigger customers_code before insert on public.customers
  for each row execute function public.customer_default_code();

-- ============================ دوال الصلاحيات ============================
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin' and active);
$$;

create or replace function public.is_active_user() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and active);
$$;

create or replace function public.my_routes() returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce((select routes from public.profiles where id = auth.uid() and active), '{}');
$$;

-- ============================ Row Level Security ============================
alter table public.profiles      enable row level security;
alter table public.products      enable row level security;
alter table public.product_costs enable row level security;
alter table public.customers     enable row level security;
alter table public.invoices      enable row level security;
alter table public.invoice_items enable row level security;
alter table public.invoice_costs enable row level security;
alter table public.batches       enable row level security;

-- الموظفين: كل واحد يشوف نفسه، والأدمن يشوف الكل. التعديل من دوال الأدمن فقط.
create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_admin());
create policy profiles_admin_update on public.profiles for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- المنتجات: كل الموظفين النشطين يقروا، الأدمن بس يعدّل
create policy products_select on public.products for select to authenticated
  using (public.is_active_user());
create policy products_admin_write on public.products for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- التكاليف: الأدمن فقط
create policy costs_admin on public.product_costs for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- العملاء: المندوب يشوف عملاء خطوط سيره + اللي ضافهم، ويقدر يضيف عميل باسمه
create policy customers_select on public.customers for select to authenticated
  using (public.is_admin() or (public.is_active_user()
         and (route = any(public.my_routes()) or created_by = auth.uid())));
create policy customers_insert on public.customers for insert to authenticated
  with check (public.is_admin() or (public.is_active_user() and created_by = auth.uid()));
create policy customers_admin_update on public.customers for update to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy customers_admin_delete on public.customers for delete to authenticated
  using (public.is_admin());

-- الفواتير: المندوب يشوف فواتيره بس. التسجيل عن طريق دالة create_invoice فقط.
create policy invoices_select on public.invoices for select to authenticated
  using (public.is_admin() or rep_id = auth.uid());
create policy items_select on public.invoice_items for select to authenticated
  using (exists (select 1 from public.invoices i where i.id = invoice_id
                 and (public.is_admin() or i.rep_id = auth.uid())));
create policy invoice_costs_admin on public.invoice_costs for select to authenticated
  using (public.is_admin());

-- دفعات الإنتاج: الأدمن فقط
create policy batches_admin on public.batches for select to authenticated
  using (public.is_admin());

-- صلاحيات الجداول (الحماية الفعلية من RLS فوق)
revoke all on all tables in schema public from anon;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- ============================ دوال العمليات ============================

-- تسجيل بيعة: السعر والتكلفة من قاعدة البيانات، وخصم المخزون في نفس العملية
create or replace function public.create_invoice(p_customer uuid, p_items jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_prof  public.profiles;
  v_cust  public.customers;
  v_prod  public.products;
  v_item  record;
  v_unit  numeric;
  v_total numeric := 0;
  v_cost  numeric := 0;
  v_inv   public.invoices;
begin
  select * into v_prof from public.profiles where id = auth.uid() and active;
  if not found then raise exception 'الحساب غير نشط أو غير مسجل'; end if;

  select * into v_cust from public.customers where id = p_customer;
  if not found then raise exception 'من فضلك اختر العميل أولاً'; end if;
  if v_prof.role <> 'admin' and not (v_cust.route = any(v_prof.routes) or coalesce(v_cust.created_by = v_prof.id, false)) then
    raise exception 'هذا العميل ليس ضمن خطوط سيرك';
  end if;

  insert into public.invoices (rep_id, rep_name, customer_id, customer_name, route, comm_rate)
  values (v_prof.id, v_prof.name, v_cust.id, v_cust.shop, v_cust.route, v_prof.commission)
  returning * into v_inv;

  for v_item in
    select x->>'pid' as pid, sum((x->>'qty')::int) as qty
    from jsonb_array_elements(p_items) x
    where coalesce((x->>'qty')::int, 0) > 0
    group by x->>'pid'
  loop
    select * into v_prod from public.products where id = v_item.pid for update;
    if not found then raise exception 'صنف غير موجود'; end if;
    if v_item.qty > v_prod.stock then
      raise exception 'المخزون غير كافٍ: المطلوب من % % باكتة والمتاح % باكتة فقط', v_prod.short, v_item.qty, v_prod.stock;
    end if;
    select coalesce(c.raw, 0) + coalesce(c.pack, 0) * 50 into v_unit
      from public.product_costs c where c.product_id = v_prod.id;
    v_unit := coalesce(v_unit, 0);

    insert into public.invoice_items (invoice_id, product_id, name, qty, price)
    values (v_inv.id, v_prod.id, v_prod.short, v_item.qty, v_prod.price);
    update public.products set stock = stock - v_item.qty where id = v_prod.id;

    v_total := v_total + v_item.qty * v_prod.price;
    v_cost  := v_cost  + v_item.qty * v_unit;
  end loop;

  if v_total <= 0 then raise exception 'أدخل عدد الباكتات لصنف واحد على الأقل'; end if;

  update public.invoices
     set total = v_total, commission = round(v_total * comm_rate / 100, 2)
   where id = v_inv.id
  returning * into v_inv;
  insert into public.invoice_costs (invoice_id, cost) values (v_inv.id, v_cost);

  return jsonb_build_object('id', v_inv.id, 'no', v_inv.no, 'date', v_inv.created_at,
    'customerName', v_inv.customer_name, 'route', v_inv.route,
    'total', v_inv.total, 'commission', v_inv.commission);
end $$;

-- إلغاء فاتورة وإرجاع الكمية للمخزون (أدمن)
create or replace function public.cancel_invoice(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  update public.products p set stock = p.stock + s.qty
    from (select product_id, sum(qty) qty from public.invoice_items where invoice_id = p_id group by product_id) s
   where p.id = s.product_id;
  delete from public.invoices where id = p_id;
end $$;

-- إضافة دفعة إنتاج (أدمن) مع متوسط مرجّح اختياري للتكلفة
create or replace function public.add_batch(p_product text, p_kilos numeric, p_raw_kg numeric,
  p_pack numeric, p_tier text, p_note text, p_update_cost boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_packets int := floor(p_kilos * 2);
  v_prod public.products;
  v_cost public.product_costs;
  v_total int;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if v_packets <= 0 then raise exception 'أدخل كمية صحيحة بالكيلو (نص كيلو على الأقل)'; end if;
  select * into v_prod from public.products where id = p_product for update;
  if not found then raise exception 'صنف غير موجود'; end if;
  select * into v_cost from public.product_costs where product_id = p_product;
  v_total := v_prod.stock + v_packets;

  if p_update_cost then
    insert into public.product_costs (product_id, raw, pack)
    values (p_product,
      round((v_prod.stock * coalesce(v_cost.raw, 0) + v_packets * p_raw_kg / 2) / v_total, 2),
      round((v_prod.stock * coalesce(v_cost.pack, 0) + v_packets * p_pack) / v_total, 3))
    on conflict (product_id) do update set raw = excluded.raw, pack = excluded.pack;
  end if;
  update public.products set stock = v_total where id = p_product;

  insert into public.batches (product_id, kilos, packets, tier, pack, raw_kg, cost, note)
  values (p_product, p_kilos, v_packets, p_tier, p_pack, p_raw_kg,
          v_packets * (p_raw_kg / 2 + p_pack * 50), coalesce(nullif(p_note, ''), 'دفعة إنتاج'));
end $$;

-- إنشاء حساب دخول (يستخدمه الأدمن من التطبيق، ويستخدمه الملف ده لإنشاء الحسابات التجريبية)
create or replace function public._create_login(p_username text, p_password text)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare
  v_id uuid := gen_random_uuid();
  v_email text := lower(btrim(p_username)) || '@coffee.local';
begin
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change,
    email_change_token_current, phone_change, phone_change_token, reauthentication_token)
  values ('00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', v_email,
    extensions.crypt(p_password, extensions.gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}', '{}', now(), now(),
    '', '', '', '', '', '', '', '');
  insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), v_id, v_id::text,
    jsonb_build_object('sub', v_id::text, 'email', v_email, 'email_verified', true),
    'email', now(), now(), now());
  return v_id;
end $$;
revoke all on function public._create_login(text, text) from public, anon, authenticated;

create or replace function public.admin_create_user(p_username text, p_password text, p_name text,
  p_phone text, p_target numeric, p_commission numeric, p_routes text[], p_active boolean)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_user text := lower(btrim(p_username));
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if v_user !~ '^[a-z0-9._-]{3,30}$' then raise exception 'اسم المستخدم: حروف إنجليزي صغيرة وأرقام فقط (3 حروف على الأقل)'; end if;
  if length(p_password) < 6 then raise exception 'كلمة المرور لازم تكون 6 حروف أو أرقام على الأقل'; end if;
  if exists (select 1 from public.profiles where username = v_user) then raise exception 'اسم المستخدم مستخدم بالفعل'; end if;
  v_id := public._create_login(v_user, p_password);
  insert into public.profiles (id, role, name, username, phone, target, commission, routes, active)
  values (v_id, 'rep', p_name, v_user, p_phone, coalesce(p_target, 0), coalesce(p_commission, 0), coalesce(p_routes, '{}'), coalesce(p_active, true));
  return v_id;
end $$;

create or replace function public.admin_update_user(p_id uuid, p_username text, p_password text, p_name text,
  p_phone text, p_target numeric, p_commission numeric, p_routes text[], p_active boolean)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare v_user text := lower(btrim(p_username));
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if v_user !~ '^[a-z0-9._-]{3,30}$' then raise exception 'اسم المستخدم: حروف إنجليزي صغيرة وأرقام فقط (3 حروف على الأقل)'; end if;
  if exists (select 1 from public.profiles where username = v_user and id <> p_id) then raise exception 'اسم المستخدم مستخدم بالفعل'; end if;
  if p_id = auth.uid() and coalesce(p_active, true) = false then raise exception 'لا يمكنك إيقاف حسابك'; end if;
  update public.profiles set username = v_user, name = p_name, phone = p_phone, target = coalesce(p_target, 0),
    commission = coalesce(p_commission, 0), routes = coalesce(p_routes, '{}'), active = coalesce(p_active, true)
  where id = p_id;
  update auth.users set email = v_user || '@coffee.local', updated_at = now() where id = p_id;
  update auth.identities set identity_data = identity_data || jsonb_build_object('email', v_user || '@coffee.local')
   where user_id = p_id and provider = 'email';
  if p_password is not null and p_password <> '' then
    if length(p_password) < 6 then raise exception 'كلمة المرور لازم تكون 6 حروف أو أرقام على الأقل'; end if;
    update auth.users set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')), updated_at = now()
     where id = p_id;
  end if;
end $$;

-- حذف مندوب: لو له فواتير يتوقف بدل ما يتحذف
create or replace function public.admin_delete_user(p_id uuid)
returns text language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if p_id = auth.uid() then raise exception 'لا يمكنك حذف حسابك'; end if;
  if exists (select 1 from public.invoices where rep_id = p_id) then
    update public.profiles set active = false where id = p_id;
    return 'deactivated';
  end if;
  delete from auth.users where id = p_id;
  return 'deleted';
end $$;

-- تصفير المبيعات والمخزون (أدمن): يمسح الفواتير والدفعات ويرجّع المخزون الافتتاحي
create or replace function public.reset_demo()
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  delete from public.invoices where true;
  delete from public.batches where true;
  update public.products set stock = 100, price = case id when 'sada' then 300 else 330 end where true;
  update public.product_costs set raw = case product_id when 'sada' then 130 else 145 end, pack = 1.9 where true;
  insert into public.batches (product_id, kilos, packets, tier, pack, raw_kg, cost, note) values
    ('sada', 50, 100, 'شريحة 100 كجم (نوعين)', 1.9, 260, 22500, 'مخزون افتتاحي'),
    ('mahwag', 50, 100, 'شريحة 100 كجم (نوعين)', 1.9, 290, 24000, 'مخزون افتتاحي');
  perform setval('public.invoice_no_seq', 1001, false);
end $$;

revoke execute on all functions in schema public from public, anon;
grant execute on function public.is_admin(), public.is_active_user(), public.my_routes(),
  public.create_invoice(uuid, jsonb), public.cancel_invoice(uuid),
  public.add_batch(text, numeric, numeric, numeric, text, text, boolean),
  public.admin_create_user(text, text, text, text, numeric, numeric, text[], boolean),
  public.admin_update_user(uuid, text, text, text, text, numeric, numeric, text[], boolean),
  public.admin_delete_user(uuid), public.reset_demo() to authenticated;

-- ============================ التحديث اللحظي (Realtime) ============================
do $$
declare t text;
begin
  foreach t in array array['profiles','products','product_costs','customers','invoices','batches'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null;
    end;
  end loop;
end $$;

-- ============================ البيانات الافتتاحية ============================
insert into public.products (id, name, short, price, stock) values
  ('sada',   'باكتة نص كيلو بن سادة', 'سادة', 300, 100),
  ('mahwag', 'باكتة نص كيلو بن محوج', 'محوج', 330, 100);
insert into public.product_costs (product_id, raw, pack) values
  ('sada', 130, 1.9), ('mahwag', 145, 1.9);
insert into public.batches (product_id, kilos, packets, tier, pack, raw_kg, cost, note) values
  ('sada', 50, 100, 'شريحة 100 كجم (نوعين)', 1.9, 260, 22500, 'مخزون افتتاحي'),
  ('mahwag', 50, 100, 'شريحة 100 كجم (نوعين)', 1.9, 290, 24000, 'مخزون افتتاحي');

-- حسابات الدخول (غيّر كلمات المرور من التطبيق بعد أول دخول)
delete from auth.users where email in ('admin@coffee.local','rep1@coffee.local','rep2@coffee.local','rep3@coffee.local');
do $$
declare v uuid;
begin
  v := public._create_login('admin', 'admin123');
  insert into public.profiles (id, role, name, username) values (v, 'admin', 'مدير النظام', 'admin');
  v := public._create_login('rep1', '123456');
  insert into public.profiles (id, role, name, username, phone, target, commission, routes)
  values (v, 'rep', 'أحمد محمود', 'rep1', '01000000001', 30000, 3, array['العجوزة','الدقي']);
  v := public._create_login('rep2', '123456');
  insert into public.profiles (id, role, name, username, phone, target, commission, routes)
  values (v, 'rep', 'محمود سعيد', 'rep2', '01000000002', 20000, 2.5, array['شارع القصر العيني']);
  v := public._create_login('rep3', '123456');
  insert into public.profiles (id, role, name, username, phone, target, commission, routes)
  values (v, 'rep', 'كريم عادل', 'rep3', '01000000003', 25000, 3, array['الطوابق']);
end $$;

-- العملاء (74 عميل من ملفات خطوط السير — راجع الأرقام الناقصة من شاشة العملاء)
-- (العملاء الحقيقيين اتشالوا من هنا: كل شركة بتضيف عملاءها بنفسها أو بالاستيراد من Excel)

-- =====================================================================
--  تحديث: طلبات تعديل الفواتير (المندوب يطلب ← الأدمن يوافق أو يرفض)
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run
--  آمن: مش بيمسح أي بيانات موجودة، وينفع يتشغل أكتر من مرة.
-- =====================================================================

create table if not exists public.invoice_edit_requests (
  id            uuid primary key default gen_random_uuid(),
  created_at    timestamptz not null default now(),
  invoice_id    uuid references public.invoices(id) on delete set null,
  invoice_no    bigint not null,
  rep_id        uuid references public.profiles(id) on delete set null,
  rep_name      text,
  customer_name text,
  reason        text not null,
  old_items     jsonb not null,
  new_items     jsonb not null,
  old_total     numeric(12,2) not null,
  new_total     numeric(12,2) not null,
  status        text not null default 'pending' check (status in ('pending','approved','rejected')),
  admin_note    text,
  decided_at    timestamptz,
  decided_by    uuid references public.profiles(id) on delete set null
);
create index if not exists invoice_edit_requests_status_idx on public.invoice_edit_requests(status);
create index if not exists invoice_edit_requests_invoice_idx on public.invoice_edit_requests(invoice_id);
-- طلب واحد بس مستني على كل فاتورة
create unique index if not exists invoice_edit_requests_one_pending
  on public.invoice_edit_requests(invoice_id) where status = 'pending';

alter table public.invoice_edit_requests enable row level security;
drop policy if exists edit_requests_select on public.invoice_edit_requests;
create policy edit_requests_select on public.invoice_edit_requests for select to authenticated
  using (public.is_admin() or rep_id = auth.uid());
revoke all on public.invoice_edit_requests from anon;
grant select on public.invoice_edit_requests to authenticated;

-- المندوب يطلب تعديل فاتورته (لازم سبب). الفاتورة مش بتتغير لحد موافقة الأدمن.
-- لو كل الكميات صفر يبقى طلب إلغاء الفاتورة.
create or replace function public.request_invoice_edit(p_invoice uuid, p_items jsonb, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_prof  public.profiles;
  v_inv   public.invoices;
  v_old   jsonb;
  v_new   jsonb;
  v_total numeric;
  v_id    uuid;
begin
  select * into v_prof from public.profiles where id = auth.uid() and active;
  if not found then raise exception 'الحساب غير نشط أو غير مسجل'; end if;
  select * into v_inv from public.invoices where id = p_invoice;
  if not found then raise exception 'الفاتورة غير موجودة'; end if;
  if v_prof.role <> 'admin' and v_inv.rep_id is distinct from v_prof.id then
    raise exception 'تقدر تطلب تعديل على فواتيرك بس';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب التعديل'; end if;
  if exists (select 1 from public.invoice_edit_requests where invoice_id = p_invoice and status = 'pending') then
    raise exception 'فيه طلب تعديل على الفاتورة دي لسه مستني موافقة الإدارة';
  end if;
  if exists (select 1 from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::int, 0) < 0) then
    raise exception 'الكمية لا يمكن أن تكون سالبة';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('pid', product_id, 'name', name, 'qty', qty, 'price', price) order by product_id desc), '[]')
    into v_old from public.invoice_items where invoice_id = p_invoice;

  select coalesce(jsonb_agg(jsonb_build_object('pid', p.id, 'name', p.short, 'qty', q.qty, 'price', coalesce(oi.price, p.price)) order by p.id desc), '[]'),
         coalesce(sum(q.qty * coalesce(oi.price, p.price)), 0)
    into v_new, v_total
  from (select x->>'pid' as pid, sum((x->>'qty')::int) as qty from jsonb_array_elements(p_items) x group by 1) q
  join public.products p on p.id = q.pid
  left join public.invoice_items oi on oi.invoice_id = p_invoice and oi.product_id = q.pid
  where q.qty > 0;

  if v_new = v_old then raise exception 'مفيش أي تغيير عن الفاتورة الحالية'; end if;

  insert into public.invoice_edit_requests (invoice_id, invoice_no, rep_id, rep_name, customer_name, reason,
    old_items, new_items, old_total, new_total)
  values (v_inv.id, v_inv.no, v_prof.id, v_prof.name, v_inv.customer_name, btrim(p_reason),
    v_old, v_new, v_inv.total, v_total)
  returning id into v_id;
  return v_id;
end $$;

-- الأدمن يوافق أو يرفض. الموافقة بتعدّل الفاتورة والمخزون والعمولة والتكلفة في نفس العملية.
create or replace function public.decide_invoice_edit(p_request uuid, p_approve boolean, p_note text)
returns text language plpgsql security definer set search_path = public as $$
declare
  r       public.invoice_edit_requests;
  v_inv   public.invoices;
  v_prod  public.products;
  it      record;
  v_unit  numeric;
  v_delta numeric := 0;
  v_total numeric;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  select * into r from public.invoice_edit_requests where id = p_request for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  if r.status <> 'pending' then raise exception 'الطلب ده اتقرر قبل كده'; end if;

  if not p_approve then
    update public.invoice_edit_requests
       set status = 'rejected', admin_note = nullif(btrim(coalesce(p_note, '')), ''), decided_at = now(), decided_by = auth.uid()
     where id = p_request;
    return 'rejected';
  end if;

  select * into v_inv from public.invoices where id = r.invoice_id for update;
  if not found then raise exception 'الفاتورة دي اتلغت، مينفعش تتعدل'; end if;

  -- فرق الكمية لكل صنف: نخصم الزيادة من المخزون ونرجّع النقص
  for it in
    select coalesce(n.pid, o.pid) as pid, coalesce(n.qty, 0) as new_qty, coalesce(o.qty, 0) as old_qty
    from (select x->>'pid' as pid, (x->>'qty')::int as qty from jsonb_array_elements(r.new_items) x) n
    full join (select product_id as pid, sum(qty)::int as qty from public.invoice_items where invoice_id = v_inv.id group by 1) o
      on o.pid = n.pid
  loop
    continue when it.new_qty = it.old_qty;
    select * into v_prod from public.products where id = it.pid for update;
    if it.new_qty - it.old_qty > v_prod.stock then
      raise exception 'المخزون مش كفاية: التعديل محتاج % باكتة زيادة من % والمتاح % بس', it.new_qty - it.old_qty, v_prod.short, v_prod.stock;
    end if;
    update public.products set stock = stock - (it.new_qty - it.old_qty) where id = it.pid;
    select coalesce(c.raw, 0) + coalesce(c.pack, 0) * 50 into v_unit from public.product_costs c where c.product_id = it.pid;
    v_delta := v_delta + (it.new_qty - it.old_qty) * coalesce(v_unit, 0);
  end loop;

  update public.invoice_edit_requests
     set status = 'approved', admin_note = nullif(btrim(coalesce(p_note, '')), ''), decided_at = now(), decided_by = auth.uid()
   where id = p_request;

  if jsonb_array_length(r.new_items) = 0 then
    delete from public.invoices where id = v_inv.id;  -- طلب إلغاء: الكمية رجعت للمخزون فوق
    return 'cancelled';
  end if;

  delete from public.invoice_items where invoice_id = v_inv.id;
  insert into public.invoice_items (invoice_id, product_id, name, qty, price)
  select v_inv.id, x->>'pid', x->>'name', (x->>'qty')::int, (x->>'price')::numeric
    from jsonb_array_elements(r.new_items) x;
  select sum(qty * price) into v_total from public.invoice_items where invoice_id = v_inv.id;

  update public.invoices set total = v_total, commission = round(v_total * comm_rate / 100, 2) where id = v_inv.id;
  insert into public.invoice_costs (invoice_id, cost) values (v_inv.id, greatest(v_delta, 0))
  on conflict (invoice_id) do update set cost = greatest(public.invoice_costs.cost + v_delta, 0);
  return 'approved';
end $$;

-- إلغاء فاتورة من الأدمن: نقفل أي طلب تعديل مستني عليها
create or replace function public.cancel_invoice(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  update public.invoice_edit_requests
     set status = 'rejected', admin_note = 'الفاتورة اتلغت من الإدارة', decided_at = now(), decided_by = auth.uid()
   where invoice_id = p_id and status = 'pending';
  update public.products p set stock = p.stock + s.qty
    from (select product_id, sum(qty) qty from public.invoice_items where invoice_id = p_id group by product_id) s
   where p.id = s.product_id;
  delete from public.invoices where id = p_id;
end $$;

-- تصفير المبيعات: يمسح طلبات التعديل كمان
create or replace function public.reset_demo()
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  delete from public.invoice_edit_requests where true;
  delete from public.invoices where true;
  delete from public.batches where true;
  update public.products set stock = 100, price = case id when 'sada' then 300 else 330 end where true;
  update public.product_costs set raw = case product_id when 'sada' then 130 else 145 end, pack = 1.9 where true;
  insert into public.batches (product_id, kilos, packets, tier, pack, raw_kg, cost, note) values
    ('sada', 50, 100, 'شريحة 100 كجم (نوعين)', 1.9, 260, 22500, 'مخزون افتتاحي'),
    ('mahwag', 50, 100, 'شريحة 100 كجم (نوعين)', 1.9, 290, 24000, 'مخزون افتتاحي');
  perform setval('public.invoice_no_seq', 1001, false);
end $$;

revoke execute on function public.request_invoice_edit(uuid, jsonb, text) from public, anon;
revoke execute on function public.decide_invoice_edit(uuid, boolean, text) from public, anon;
grant execute on function public.request_invoice_edit(uuid, jsonb, text), public.decide_invoice_edit(uuid, boolean, text),
  public.cancel_invoice(uuid), public.reset_demo() to authenticated;

-- التحديث اللحظي للطلبات
do $$
begin
  alter publication supabase_realtime add table public.invoice_edit_requests;
exception when duplicate_object then null;
end $$;

-- =====================================================================
--  تحديث: مواقع المناديب ومواقع العملاء
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run
--  آمن: مش بيمسح أي بيانات موجودة، وينفع يتشغل أكتر من مرة.
-- =====================================================================

-- مكان العميل على الخريطة
alter table public.customers
  add column if not exists lat double precision,
  add column if not exists lng double precision,
  add column if not exists location_at timestamptz,
  add column if not exists location_by uuid references public.profiles(id) on delete set null;

-- آخر مكان لكل مندوب
create table if not exists public.rep_locations (
  rep_id      uuid primary key references public.profiles(id) on delete cascade,
  lat         double precision not null,
  lng         double precision not null,
  accuracy    real,
  updated_at  timestamptz not null default now()
);

-- خط السير: نقطة كل دقيقة أو كل 50 متر تقريباً (بيتمسح بعد 30 يوم)
create table if not exists public.rep_location_log (
  id          bigint generated always as identity primary key,
  rep_id      uuid not null references public.profiles(id) on delete cascade,
  lat         double precision not null,
  lng         double precision not null,
  accuracy    real,
  created_at  timestamptz not null default now()
);
create index if not exists rep_location_log_rep_time on public.rep_location_log(rep_id, created_at desc);

alter table public.rep_locations    enable row level security;
alter table public.rep_location_log enable row level security;
drop policy if exists rep_locations_select on public.rep_locations;
create policy rep_locations_select on public.rep_locations for select to authenticated
  using (public.is_admin() or rep_id = auth.uid());
drop policy if exists rep_location_log_select on public.rep_location_log;
create policy rep_location_log_select on public.rep_location_log for select to authenticated
  using (public.is_admin() or rep_id = auth.uid());
revoke all on public.rep_locations, public.rep_location_log from anon;
grant select on public.rep_locations, public.rep_location_log to authenticated;

-- المندوب يبعت مكانه (التطبيق بيبعته تلقائياً وهو مفتوح)
create or replace function public.report_location(p_lat double precision, p_lng double precision, p_accuracy real)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_last public.rep_location_log;
  v_dist double precision;
begin
  if not public.is_active_user() then raise exception 'الحساب غير نشط أو غير مسجل'; end if;
  if p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180 then
    raise exception 'إحداثيات غير صحيحة';
  end if;

  insert into public.rep_locations (rep_id, lat, lng, accuracy, updated_at)
  values (auth.uid(), p_lat, p_lng, p_accuracy, now())
  on conflict (rep_id) do update set lat = excluded.lat, lng = excluded.lng, accuracy = excluded.accuracy, updated_at = now();

  select * into v_last from public.rep_location_log where rep_id = auth.uid() order by created_at desc limit 1;
  -- مسافة تقريبية بالمتر
  v_dist := case when v_last.id is null then 1e9 else
    sqrt(power((p_lat - v_last.lat) * 111320, 2) + power((p_lng - v_last.lng) * 111320 * cos(radians(p_lat)), 2)) end;
  if v_last.id is null or v_dist > 50 or v_last.created_at < now() - interval '60 seconds' then
    insert into public.rep_location_log (rep_id, lat, lng, accuracy) values (auth.uid(), p_lat, p_lng, p_accuracy);
  end if;

  delete from public.rep_location_log where rep_id = auth.uid() and created_at < now() - interval '30 days';
end $$;

-- تحديد مكان العميل (المندوب لعملاء خطوط سيره أو اللي ضافهم، والأدمن لأي عميل)
create or replace function public.set_customer_location(p_customer uuid, p_lat double precision, p_lng double precision)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_prof public.profiles;
  v_cust public.customers;
begin
  select * into v_prof from public.profiles where id = auth.uid() and active;
  if not found then raise exception 'الحساب غير نشط أو غير مسجل'; end if;
  select * into v_cust from public.customers where id = p_customer;
  if not found then raise exception 'العميل غير موجود'; end if;
  if v_prof.role <> 'admin' and not (v_cust.route = any(v_prof.routes) or coalesce(v_cust.created_by = v_prof.id, false)) then
    raise exception 'هذا العميل ليس ضمن خطوط سيرك';
  end if;
  if (p_lat is null) <> (p_lng is null) or (p_lat is not null and (p_lat not between -90 and 90 or p_lng not between -180 and 180)) then
    raise exception 'إحداثيات غير صحيحة';
  end if;
  update public.customers
     set lat = p_lat, lng = p_lng,
         location_at = case when p_lat is null then null else now() end,
         location_by = case when p_lat is null then null else v_prof.id end
   where id = p_customer;
end $$;

revoke execute on function public.report_location(double precision, double precision, real) from public, anon;
revoke execute on function public.set_customer_location(uuid, double precision, double precision) from public, anon;
grant execute on function public.report_location(double precision, double precision, real),
  public.set_customer_location(uuid, double precision, double precision) to authenticated;

-- الخريطة بتتحدث لحظياً
do $$
begin
  alter publication supabase_realtime add table public.rep_locations;
exception when duplicate_object then null;
end $$;

-- =====================================================================
--  تحديث: المخازن + عربيات المناديب + مسؤول المخزن + طلبات التحميل
--         + بدء/إنهاء العمل + البونص + ملاحظات وصور العملاء
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run
--  آمن: مش بيمسح أي بيانات، والمخزون الحالي بيتنقل لـ "المخزن الرئيسي".
--  المخزون من هنا ورايح بيتحسب بالظرف (الباكتة = 50 ظرف).
-- =====================================================================

-- ============================ الإعدادات ============================
create table if not exists public.app_settings (
  id             int primary key default 1 check (id = 1),
  max_bonus_pct  numeric(5,2) not null default 10 check (max_bonus_pct between 0 and 100),
  weekly_off     int[] not null default '{5}',   -- 0 = الأحد ... 5 = الجمعة ... 6 = السبت
  updated_at     timestamptz not null default now()
);
insert into public.app_settings (id) values (1) on conflict (id) do nothing;

-- ============================ المخازن والأدوار ============================
create table if not exists public.warehouses (
  id          uuid primary key default gen_random_uuid(),
  name        text not null unique,
  active      boolean not null default true,
  created_at  timestamptz not null default now()
);
insert into public.warehouses (name) select 'المخزن الرئيسي' where not exists (select 1 from public.warehouses);

alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('admin', 'rep', 'keeper'));
alter table public.profiles add column if not exists warehouse_id uuid;
alter table public.profiles drop constraint if exists profiles_warehouse_fk;
alter table public.profiles add constraint profiles_warehouse_fk foreign key (warehouse_id) references public.warehouses(id) on delete set null;

-- رصيد كل مخزن (بالظرف)
create table if not exists public.warehouse_stock (
  warehouse_id uuid not null references public.warehouses(id) on delete cascade,
  product_id   text not null references public.products(id) on delete cascade,
  qty          integer not null default 0 check (qty >= 0),
  primary key (warehouse_id, product_id)
);
-- رصيد عربية كل مندوب (بالظرف)
create table if not exists public.van_stock (
  rep_id     uuid not null references public.profiles(id) on delete cascade,
  product_id text not null references public.products(id) on delete cascade,
  qty        integer not null default 0 check (qty >= 0),
  primary key (rep_id, product_id)
);
-- دفتر حركة البضاعة (كل دخول وخروج)
create table if not exists public.stock_moves (
  id          bigint generated always as identity primary key,
  created_at  timestamptz not null default now(),
  type        text not null check (type in ('opening', 'receipt', 'load', 'unload', 'sale', 'bonus', 'return')),
  product_id  text not null references public.products(id),
  qty         integer not null check (qty > 0),
  from_kind   text check (from_kind in ('warehouse', 'van', 'customer', 'supplier')),
  from_id     uuid,
  to_kind     text check (to_kind in ('warehouse', 'van', 'customer', 'supplier')),
  to_id       uuid,
  invoice_id  uuid,
  request_id  uuid,
  by_user     uuid,
  note        text
);
create index if not exists stock_moves_from on public.stock_moves(from_kind, from_id, created_at);
create index if not exists stock_moves_to on public.stock_moves(to_kind, to_id, created_at);

-- أول مرة بس: المخزون الحالي يتنقل للمخزن الرئيسي
do $$
declare v_wh uuid;
begin
  if not exists (select 1 from public.warehouse_stock) then
    select id into v_wh from public.warehouses order by created_at limit 1;
    insert into public.warehouse_stock (warehouse_id, product_id, qty)
      select v_wh, id, greatest(stock, 0) * 50 from public.products;
    insert into public.stock_moves (type, product_id, qty, to_kind, to_id, note)
      select 'opening', id, stock * 50, 'warehouse', v_wh, 'رصيد افتتاحي عند تفعيل المخازن' from public.products where stock > 0;
  end if;
end $$;

-- طلبات التحميل من المندوب لمسؤول المخزن
create table if not exists public.load_requests (
  id            uuid primary key default gen_random_uuid(),
  created_at    timestamptz not null default now(),
  rep_id        uuid not null references public.profiles(id) on delete cascade,
  rep_name      text,
  warehouse_id  uuid references public.warehouses(id) on delete set null,
  items         jsonb not null,           -- [{pid, packets}]
  note          text,
  status        text not null default 'pending' check (status in ('pending', 'preparing', 'loaded', 'rejected', 'cancelled')),
  loaded_items  jsonb,
  keeper_note   text,
  updated_at    timestamptz not null default now(),
  handled_by    uuid references public.profiles(id) on delete set null
);
create index if not exists load_requests_status on public.load_requests(status, created_at desc);

-- بدء وإنهاء العمل
create table if not exists public.shifts (
  id          uuid primary key default gen_random_uuid(),
  rep_id      uuid not null references public.profiles(id) on delete cascade,
  started_at  timestamptz not null default now(),
  ended_at    timestamptz,
  start_lat   double precision, start_lng double precision,
  end_lat     double precision, end_lng double precision
);
create unique index if not exists shifts_one_open on public.shifts(rep_id) where ended_at is null;
create index if not exists shifts_rep_time on public.shifts(rep_id, started_at desc);

-- البونص في الفواتير + ملاحظات العميل + مخزن دفعة الإنتاج
alter table public.invoice_items add column if not exists bonus integer not null default 0;
alter table public.invoice_items drop constraint if exists invoice_items_qty_check;
alter table public.invoice_items drop constraint if exists invoice_items_qty_bonus_check;
alter table public.invoice_items add constraint invoice_items_qty_bonus_check check (qty >= 0 and bonus >= 0 and qty + bonus > 0);
alter table public.invoices add column if not exists bonus_sachets integer not null default 0;
alter table public.invoices add column if not exists bonus_value numeric(12,2) not null default 0;
alter table public.customers add column if not exists notes text;
alter table public.batches add column if not exists warehouse_id uuid references public.warehouses(id) on delete set null;

-- ============================ دوال الصلاحيات ============================
create or replace function public.is_keeper() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'keeper' and active);
$$;
create or replace function public.my_warehouse() returns uuid
language sql stable security definer set search_path = public as $$
  select warehouse_id from public.profiles where id = auth.uid();
$$;
-- الأدمن يدير كل المخازن، ومسؤول المخزن يدير مخزنه (أو الكل لو مش متحدد له مخزن)
create or replace function public.can_manage_wh(p_wh uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_admin() or (public.is_keeper() and (public.my_warehouse() is null or public.my_warehouse() = p_wh));
$$;
create or replace function public.open_shift(p_rep uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select id from public.shifts where rep_id = p_rep and ended_at is null limit 1;
$$;

-- عرض الكمية بالباكتة والظرف في الرسايل: 1525 ← "30 باكتة + 25 ظرف"
create or replace function public.fmt_qty(p_sachets bigint) returns text
language sql immutable as $$
  select case
    when coalesce(p_sachets, 0) = 0 then '0'
    when p_sachets % 50 = 0 then (p_sachets / 50) || ' باكتة'
    when p_sachets < 50 then p_sachets || ' ظرف'
    else (p_sachets / 50) || ' باكتة + ' || (p_sachets % 50) || ' ظرف' end;
$$;

-- ============================ RLS ============================
alter table public.app_settings    enable row level security;
alter table public.warehouses      enable row level security;
alter table public.warehouse_stock enable row level security;
alter table public.van_stock       enable row level security;
alter table public.stock_moves     enable row level security;
alter table public.load_requests   enable row level security;
alter table public.shifts          enable row level security;

drop policy if exists settings_select on public.app_settings;
create policy settings_select on public.app_settings for select to authenticated using (public.is_active_user());
drop policy if exists settings_update on public.app_settings;
create policy settings_update on public.app_settings for update to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists warehouses_select on public.warehouses;
create policy warehouses_select on public.warehouses for select to authenticated using (public.is_active_user());
drop policy if exists warehouses_admin on public.warehouses;
create policy warehouses_admin on public.warehouses for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists wh_stock_select on public.warehouse_stock;
create policy wh_stock_select on public.warehouse_stock for select to authenticated using (public.is_admin() or public.is_keeper());

drop policy if exists van_stock_select on public.van_stock;
create policy van_stock_select on public.van_stock for select to authenticated
  using (public.is_admin() or public.is_keeper() or rep_id = auth.uid());

drop policy if exists moves_select on public.stock_moves;
create policy moves_select on public.stock_moves for select to authenticated
  using (public.is_admin() or public.is_keeper()
         or (from_kind = 'van' and from_id = auth.uid()) or (to_kind = 'van' and to_id = auth.uid()));

drop policy if exists load_requests_select on public.load_requests;
create policy load_requests_select on public.load_requests for select to authenticated
  using (public.is_admin() or rep_id = auth.uid() or (public.is_keeper() and (public.my_warehouse() is null or public.my_warehouse() = warehouse_id)));

drop policy if exists shifts_select on public.shifts;
create policy shifts_select on public.shifts for select to authenticated using (public.is_admin() or rep_id = auth.uid());

-- الملاحظات على العميل: الأدمن بيعدّلها من نفس سياسة التعديل الموجودة
revoke all on public.app_settings, public.warehouses, public.warehouse_stock, public.van_stock,
  public.stock_moves, public.load_requests, public.shifts from anon;
grant select on public.app_settings, public.warehouses, public.warehouse_stock, public.van_stock,
  public.stock_moves, public.load_requests, public.shifts to authenticated;
grant insert, update, delete on public.warehouses to authenticated;
grant update on public.app_settings to authenticated;

-- ============================ الموظفين ============================
-- قايمة المناديب لمسؤول المخزن (من غير التارجت والعمولة)
create or replace function public.list_reps()
returns table (id uuid, name text, warehouse_id uuid, active boolean)
language sql stable security definer set search_path = public as $$
  select p.id, p.name, p.warehouse_id, p.active from public.profiles p
   where p.role = 'rep' and (public.is_admin() or public.is_keeper()) order by p.created_at;
$$;

drop function if exists public.admin_create_user(text, text, text, text, numeric, numeric, text[], boolean);
drop function if exists public.admin_update_user(uuid, text, text, text, text, numeric, numeric, text[], boolean);

create or replace function public.admin_create_user(p_username text, p_password text, p_name text,
  p_phone text, p_target numeric, p_commission numeric, p_routes text[], p_active boolean,
  p_role text default 'rep', p_warehouse uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_user text := lower(btrim(p_username));
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if coalesce(p_role, 'rep') not in ('rep', 'keeper') then raise exception 'نوع الموظف غير صحيح'; end if;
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
  if p_role is not null and p_role not in ('rep', 'keeper', 'admin') then raise exception 'نوع الموظف غير صحيح'; end if;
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

-- ============================ بدء وإنهاء العمل ============================
create or replace function public.start_shift(p_lat double precision default null, p_lng double precision default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and active and role = 'rep') then raise exception 'بدء العمل للمناديب بس'; end if;
  v_id := public.open_shift(auth.uid());
  if v_id is not null then return v_id; end if;
  insert into public.shifts (rep_id, start_lat, start_lng) values (auth.uid(), p_lat, p_lng) returning id into v_id;
  return v_id;
end $$;

create or replace function public.end_shift(p_lat double precision default null, p_lng double precision default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.shifts set ended_at = now(), end_lat = p_lat, end_lng = p_lng where rep_id = auth.uid() and ended_at is null;
  if not found then raise exception 'إنت مش بادئ شغل'; end if;
end $$;

-- التتبع على الخريطة شغال بس أثناء العمل
create or replace function public.report_location(p_lat double precision, p_lng double precision, p_accuracy real)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_last public.rep_location_log;
  v_dist double precision;
begin
  if not public.is_active_user() then raise exception 'الحساب غير نشط أو غير مسجل'; end if;
  if public.open_shift(auth.uid()) is null then return; end if;
  if p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180 then
    raise exception 'إحداثيات غير صحيحة';
  end if;
  insert into public.rep_locations (rep_id, lat, lng, accuracy, updated_at)
  values (auth.uid(), p_lat, p_lng, p_accuracy, now())
  on conflict (rep_id) do update set lat = excluded.lat, lng = excluded.lng, accuracy = excluded.accuracy, updated_at = now();
  select * into v_last from public.rep_location_log where rep_id = auth.uid() order by created_at desc limit 1;
  v_dist := case when v_last.id is null then 1e9 else
    sqrt(power((p_lat - v_last.lat) * 111320, 2) + power((p_lng - v_last.lng) * 111320 * cos(radians(p_lat)), 2)) end;
  if v_last.id is null or v_dist > 50 or v_last.created_at < now() - interval '60 seconds' then
    insert into public.rep_location_log (rep_id, lat, lng, accuracy) values (auth.uid(), p_lat, p_lng, p_accuracy);
  end if;
  delete from public.rep_location_log where rep_id = auth.uid() and created_at < now() - interval '30 days';
end $$;

-- ============================ حركة المخزون ============================
-- إضافة بضاعة لمخزن (مسؤول المخزن أو الأدمن) — الكمية بالباكتة وممكن ظرف
create or replace function public.receive_stock(p_warehouse uuid, p_items jsonb, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare it record; v_n int := 0;
begin
  if not public.can_manage_wh(p_warehouse) then raise exception 'غير مسموح'; end if;
  if not exists (select 1 from public.warehouses where id = p_warehouse and active) then raise exception 'المخزن غير موجود'; end if;
  for it in
    select x->>'pid' as pid, sum(coalesce((x->>'packets')::int, 0) * 50 + coalesce((x->>'sachets')::int, 0)) as q
      from jsonb_array_elements(p_items) x group by 1
  loop
    continue when it.q is null or it.q = 0;
    if it.q < 0 then raise exception 'الكمية لا يمكن أن تكون سالبة'; end if;
    if not exists (select 1 from public.products where id = it.pid) then raise exception 'صنف غير موجود'; end if;
    insert into public.warehouse_stock (warehouse_id, product_id, qty) values (p_warehouse, it.pid, it.q)
    on conflict (warehouse_id, product_id) do update set qty = public.warehouse_stock.qty + excluded.qty;
    insert into public.stock_moves (type, product_id, qty, from_kind, to_kind, to_id, by_user, note)
    values ('receipt', it.pid, it.q, 'supplier', 'warehouse', p_warehouse, auth.uid(), nullif(btrim(coalesce(p_note, '')), ''));
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'أدخل كمية لصنف واحد على الأقل'; end if;
end $$;

-- دفعة إنتاج بالتكلفة (الأدمن) — بقت بتدخل مخزن معين
drop function if exists public.add_batch(text, numeric, numeric, numeric, text, text, boolean);
create or replace function public.add_batch(p_product text, p_kilos numeric, p_raw_kg numeric,
  p_pack numeric, p_tier text, p_note text, p_update_cost boolean, p_warehouse uuid default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_packets int := floor(p_kilos * 2);
  v_cost public.product_costs;
  v_wh uuid := p_warehouse;
  v_have numeric;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if v_packets <= 0 then raise exception 'أدخل كمية صحيحة بالكيلو (نص كيلو على الأقل)'; end if;
  if not exists (select 1 from public.products where id = p_product) then raise exception 'صنف غير موجود'; end if;
  if v_wh is null then select id into v_wh from public.warehouses where active order by created_at limit 1; end if;
  select * into v_cost from public.product_costs where product_id = p_product;
  -- الرصيد الحالي (كل المخازن + كل العربيات) بالباكتة، للمتوسط المرجّح
  select (coalesce((select sum(qty) from public.warehouse_stock where product_id = p_product), 0)
        + coalesce((select sum(qty) from public.van_stock where product_id = p_product), 0)) / 50.0 into v_have;
  if p_update_cost then
    insert into public.product_costs (product_id, raw, pack)
    values (p_product,
      round((v_have * coalesce(v_cost.raw, 0) + v_packets * p_raw_kg / 2) / (v_have + v_packets), 2),
      round((v_have * coalesce(v_cost.pack, 0) + v_packets * p_pack) / (v_have + v_packets), 3))
    on conflict (product_id) do update set raw = excluded.raw, pack = excluded.pack;
  end if;
  insert into public.warehouse_stock (warehouse_id, product_id, qty) values (v_wh, p_product, v_packets * 50)
  on conflict (warehouse_id, product_id) do update set qty = public.warehouse_stock.qty + excluded.qty;
  insert into public.stock_moves (type, product_id, qty, from_kind, to_kind, to_id, by_user, note)
  values ('receipt', p_product, v_packets * 50, 'supplier', 'warehouse', v_wh, auth.uid(), coalesce(nullif(p_note, ''), 'دفعة إنتاج'));
  insert into public.batches (product_id, kilos, packets, tier, pack, raw_kg, cost, note, warehouse_id)
  values (p_product, p_kilos, v_packets, p_tier, p_pack, p_raw_kg,
          v_packets * (p_raw_kg / 2 + p_pack * 50), coalesce(nullif(p_note, ''), 'دفعة إنتاج'), v_wh);
end $$;

-- المندوب يطلب تحميل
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
  select coalesce(jsonb_agg(jsonb_build_object('pid', q.pid, 'name', p.short, 'packets', q.packets) order by p.id desc), '[]')
    into v_items
  from (select x->>'pid' as pid, sum((x->>'packets')::int) as packets from jsonb_array_elements(p_items) x group by 1) q
  join public.products p on p.id = q.pid where q.packets > 0;
  if jsonb_array_length(v_items) = 0 then raise exception 'اكتب عدد الباكتات لصنف واحد على الأقل'; end if;
  insert into public.load_requests (rep_id, rep_name, warehouse_id, items, note)
  values (v_prof.id, v_prof.name, p_warehouse, v_items, nullif(btrim(coalesce(p_note, '')), ''))
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.cancel_load_request(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.load_requests set status = 'cancelled', updated_at = now()
   where id = p_id and rep_id = auth.uid() and status in ('pending', 'preparing');
  if not found then raise exception 'مينفعش تلغي الطلب ده'; end if;
end $$;

-- مسؤول المخزن: "جاري التجهيز" أو "رفض"
create or replace function public.set_load_status(p_id uuid, p_status text, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare r public.load_requests;
begin
  select * into r from public.load_requests where id = p_id for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  if not public.can_manage_wh(r.warehouse_id) then raise exception 'غير مسموح'; end if;
  if r.status not in ('pending', 'preparing') then raise exception 'الطلب ده اتقفل قبل كده'; end if;
  if p_status not in ('preparing', 'rejected') then raise exception 'حالة غير صحيحة'; end if;
  update public.load_requests set status = p_status, keeper_note = nullif(btrim(coalesce(p_note, '')), ''),
    updated_at = now(), handled_by = auth.uid() where id = p_id;
end $$;

-- تحميل العربية من المخزن (بطلب أو من غير طلب) — الكمية بالباكتة وممكن ظرف
create or replace function public.load_van(p_rep uuid, p_warehouse uuid, p_items jsonb, p_request uuid default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare it record; v_have int; v_loaded jsonb := '[]'; r public.load_requests; v_short text;
begin
  if not public.can_manage_wh(p_warehouse) then raise exception 'غير مسموح'; end if;
  if not exists (select 1 from public.profiles where id = p_rep and role = 'rep') then raise exception 'المندوب غير موجود'; end if;
  if p_request is not null then
    select * into r from public.load_requests where id = p_request for update;
    if not found or r.rep_id <> p_rep then raise exception 'طلب التحميل غير موجود'; end if;
    if r.status not in ('pending', 'preparing') then raise exception 'الطلب ده اتقفل قبل كده'; end if;
  end if;
  for it in
    select x->>'pid' as pid, sum(coalesce((x->>'packets')::int, 0) * 50 + coalesce((x->>'sachets')::int, 0)) as q
      from jsonb_array_elements(p_items) x group by 1
  loop
    continue when it.q is null or it.q <= 0;
    select qty into v_have from public.warehouse_stock where warehouse_id = p_warehouse and product_id = it.pid for update;
    select short into v_short from public.products where id = it.pid;
    if v_short is null then raise exception 'صنف غير موجود'; end if;
    if coalesce(v_have, 0) < it.q then
      raise exception 'المخزن مش فيه كفاية من %: المطلوب % والمتاح %', v_short, public.fmt_qty(it.q), public.fmt_qty(coalesce(v_have, 0));
    end if;
    update public.warehouse_stock set qty = qty - it.q where warehouse_id = p_warehouse and product_id = it.pid;
    insert into public.van_stock (rep_id, product_id, qty) values (p_rep, it.pid, it.q)
    on conflict (rep_id, product_id) do update set qty = public.van_stock.qty + excluded.qty;
    insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, request_id, by_user, note)
    values ('load', it.pid, it.q, 'warehouse', p_warehouse, 'van', p_rep, p_request, auth.uid(), nullif(btrim(coalesce(p_note, '')), ''));
    v_loaded := v_loaded || jsonb_build_object('pid', it.pid, 'name', v_short, 'sachets', it.q);
  end loop;
  if jsonb_array_length(v_loaded) = 0 then raise exception 'اكتب الكمية اللي اتحمّلت'; end if;
  if p_request is not null then
    update public.load_requests set status = 'loaded', loaded_items = v_loaded, keeper_note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), keeper_note),
      updated_at = now(), handled_by = auth.uid() where id = p_request;
  end if;
end $$;

-- تنزيل بضاعة من العربية للمخزن (p_items فاضي = تصفير العربية كلها)
create or replace function public.unload_van(p_rep uuid, p_warehouse uuid, p_items jsonb default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare it record; v_have int; v_n int := 0; v_short text;
begin
  if not public.can_manage_wh(p_warehouse) then raise exception 'غير مسموح'; end if;
  for it in
    select v.product_id as pid,
           case when p_items is null then v.qty
                else coalesce((select sum(coalesce((x->>'packets')::int, 0) * 50 + coalesce((x->>'sachets')::int, 0))
                                 from jsonb_array_elements(p_items) x where x->>'pid' = v.product_id), 0) end as q
      from public.van_stock v where v.rep_id = p_rep
  loop
    continue when it.q <= 0;
    select qty into v_have from public.van_stock where rep_id = p_rep and product_id = it.pid for update;
    select short into v_short from public.products where id = it.pid;
    if v_have < it.q then raise exception 'العربية فيها % بس من %', public.fmt_qty(v_have), v_short; end if;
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

-- تقرير الحركة: رصيد أول المدة + الوارد + الصادر + رصيد آخر المدة (بالظرف)
create or replace function public.stock_report(p_kind text, p_id uuid, p_from timestamptz, p_to timestamptz)
returns table (product_id text, opening bigint, inflow bigint, outflow bigint, closing bigint, details jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_kind not in ('warehouse', 'van') then raise exception 'نوع غير صحيح'; end if;
  if not (public.is_admin() or public.is_keeper() or (p_kind = 'van' and p_id = auth.uid())) then raise exception 'غير مسموح'; end if;
  return query
  with cur as (
    select p.id as pid,
      coalesce(case when p_kind = 'warehouse'
        then (select qty from public.warehouse_stock w where w.warehouse_id = p_id and w.product_id = p.id)
        else (select qty from public.van_stock v where v.rep_id = p_id and v.product_id = p.id) end, 0)::bigint as now_qty
    from public.products p
  ), m as (
    select s.product_id as pid, s.type, s.created_at,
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

-- ============================ البيع من العربية + البونص ============================
-- p_items: [{pid, qty (باكتة), bonus (ظرف هدية)}]
create or replace function public.create_invoice(p_customer uuid, p_items jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_prof  public.profiles;
  v_cust  public.customers;
  v_prod  public.products;
  v_item  record;
  v_have  int;
  v_unit  numeric;
  v_total numeric := 0;
  v_cost  numeric := 0;
  v_bonus int := 0;
  v_bval  numeric := 0;
  v_max   numeric;
  v_inv   public.invoices;
begin
  select * into v_prof from public.profiles where id = auth.uid() and active;
  if not found then raise exception 'الحساب غير نشط أو غير مسجل'; end if;
  if v_prof.role = 'rep' and public.open_shift(v_prof.id) is null then raise exception 'دوس «بدء العمل» الأول عشان تقدر تبيع'; end if;
  if v_prof.role not in ('rep', 'admin') then raise exception 'غير مسموح'; end if;

  select * into v_cust from public.customers where id = p_customer;
  if not found then raise exception 'من فضلك اختر العميل أولاً'; end if;
  if v_prof.role <> 'admin' and not (v_cust.route = any(v_prof.routes) or coalesce(v_cust.created_by = v_prof.id, false)) then
    raise exception 'هذا العميل ليس ضمن خطوط سيرك';
  end if;
  if exists (select 1 from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::int, 0) < 0 or coalesce((x->>'bonus')::int, 0) < 0) then
    raise exception 'الكمية لا يمكن أن تكون سالبة';
  end if;

  insert into public.invoices (rep_id, rep_name, customer_id, customer_name, route, comm_rate)
  values (v_prof.id, v_prof.name, v_cust.id, v_cust.shop, v_cust.route, v_prof.commission)
  returning * into v_inv;

  for v_item in
    select x->>'pid' as pid, sum(coalesce((x->>'qty')::int, 0)) as qty, sum(coalesce((x->>'bonus')::int, 0)) as bonus
      from jsonb_array_elements(p_items) x group by 1
  loop
    continue when v_item.qty + v_item.bonus <= 0;
    select * into v_prod from public.products where id = v_item.pid;
    if not found then raise exception 'صنف غير موجود'; end if;
    select qty into v_have from public.van_stock where rep_id = v_prof.id and product_id = v_prod.id for update;
    if coalesce(v_have, 0) < v_item.qty * 50 + v_item.bonus then
      raise exception 'العربية مش فيها كفاية من %: محتاج % والمتاح %. اطلب تحميل.', v_prod.short, public.fmt_qty(v_item.qty * 50 + v_item.bonus), public.fmt_qty(coalesce(v_have, 0));
    end if;
    select (coalesce(c.raw, 0) + coalesce(c.pack, 0) * 50) / 50.0 into v_unit from public.product_costs c where c.product_id = v_prod.id;
    v_unit := coalesce(v_unit, 0);

    insert into public.invoice_items (invoice_id, product_id, name, qty, price, bonus)
    values (v_inv.id, v_prod.id, v_prod.short, v_item.qty, v_prod.price, v_item.bonus);
    update public.van_stock set qty = qty - (v_item.qty * 50 + v_item.bonus) where rep_id = v_prof.id and product_id = v_prod.id;
    if v_item.qty > 0 then
      insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, invoice_id, by_user)
      values ('sale', v_prod.id, v_item.qty * 50, 'van', v_prof.id, 'customer', v_cust.id, v_inv.id, v_prof.id);
    end if;
    if v_item.bonus > 0 then
      insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, invoice_id, by_user)
      values ('bonus', v_prod.id, v_item.bonus, 'van', v_prof.id, 'customer', v_cust.id, v_inv.id, v_prof.id);
    end if;

    v_total := v_total + v_item.qty * v_prod.price;
    v_bonus := v_bonus + v_item.bonus;
    v_bval  := v_bval + v_item.bonus * v_prod.price / 50.0;
    v_cost  := v_cost + (v_item.qty * 50 + v_item.bonus) * v_unit;
  end loop;

  if v_total <= 0 then raise exception 'أدخل عدد الباكتات لصنف واحد على الأقل (البونص لازم يكون مع بيعة)'; end if;
  select max_bonus_pct into v_max from public.app_settings where id = 1;
  if v_bval > round(v_total * coalesce(v_max, 0) / 100, 2) + 0.005 then
    raise exception 'البونص أكبر من المسموح: قيمته % ج.م والحد الأقصى %%% من الفاتورة (% ج.م)', round(v_bval, 2), trim_scale(coalesce(v_max, 0)), round(v_total * coalesce(v_max, 0) / 100, 2);
  end if;

  update public.invoices
     set total = v_total, commission = round(v_total * comm_rate / 100, 2), bonus_sachets = v_bonus, bonus_value = round(v_bval, 2)
   where id = v_inv.id
  returning * into v_inv;
  insert into public.invoice_costs (invoice_id, cost) values (v_inv.id, round(v_cost, 2));

  return jsonb_build_object('id', v_inv.id, 'no', v_inv.no, 'date', v_inv.created_at,
    'customerName', v_inv.customer_name, 'route', v_inv.route,
    'total', v_inv.total, 'commission', v_inv.commission, 'bonusSachets', v_inv.bonus_sachets, 'bonusValue', v_inv.bonus_value);
end $$;

-- إلغاء فاتورة: البضاعة ترجع لعربية المندوب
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
  for it in select product_id as pid, sum(qty * 50 + bonus)::int as q from public.invoice_items where invoice_id = p_id group by 1 loop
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

-- طلب تعديل: المقارنة على الباكتات بس (البونص بيفضل زي ما هو)
create or replace function public.request_invoice_edit(p_invoice uuid, p_items jsonb, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_prof  public.profiles;
  v_inv   public.invoices;
  v_old   jsonb;
  v_new   jsonb;
  v_total numeric;
  v_id    uuid;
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
  if exists (select 1 from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::int, 0) < 0) then
    raise exception 'الكمية لا يمكن أن تكون سالبة';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('pid', product_id, 'name', name, 'qty', qty, 'price', price) order by product_id desc), '[]')
    into v_old from public.invoice_items where invoice_id = p_invoice and qty > 0;
  select coalesce(jsonb_agg(jsonb_build_object('pid', p.id, 'name', p.short, 'qty', q.qty, 'price', coalesce(oi.price, p.price)) order by p.id desc), '[]'),
         coalesce(sum(q.qty * coalesce(oi.price, p.price)), 0)
    into v_new, v_total
  from (select x->>'pid' as pid, sum((x->>'qty')::int) as qty from jsonb_array_elements(p_items) x group by 1) q
  join public.products p on p.id = q.pid
  left join public.invoice_items oi on oi.invoice_id = p_invoice and oi.product_id = q.pid
  where q.qty > 0;
  if v_new = v_old then raise exception 'مفيش أي تغيير عن الفاتورة الحالية'; end if;
  insert into public.invoice_edit_requests (invoice_id, invoice_no, rep_id, rep_name, customer_name, reason, old_items, new_items, old_total, new_total)
  values (v_inv.id, v_inv.no, v_prof.id, v_prof.name, v_inv.customer_name, btrim(p_reason), v_old, v_new, v_inv.total, v_total)
  returning id into v_id;
  return v_id;
end $$;

-- موافقة الأدمن على التعديل: الفرق بيتخصم أو يرجع لعربية المندوب
create or replace function public.decide_invoice_edit(p_request uuid, p_approve boolean, p_note text)
returns text language plpgsql security definer set search_path = public as $$
declare
  r       public.invoice_edit_requests;
  v_inv   public.invoices;
  it      record;
  v_have  int;
  v_unit  numeric;
  v_delta numeric := 0;
  v_total numeric;
  v_short text;
  v_d     int;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  select * into r from public.invoice_edit_requests where id = p_request for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  if r.status <> 'pending' then raise exception 'الطلب ده اتقرر قبل كده'; end if;
  if not p_approve then
    update public.invoice_edit_requests set status = 'rejected', admin_note = nullif(btrim(coalesce(p_note, '')), ''), decided_at = now(), decided_by = auth.uid()
     where id = p_request;
    return 'rejected';
  end if;
  select * into v_inv from public.invoices where id = r.invoice_id for update;
  if not found then raise exception 'الفاتورة دي اتلغت، مينفعش تتعدل'; end if;
  if v_inv.rep_id is null then raise exception 'المندوب بتاع الفاتورة دي اتحذف'; end if;

  -- طلب إلغاء: كل الكمية (والبونص) ترجع للعربية
  if jsonb_array_length(r.new_items) = 0 then
    for it in select product_id as pid, sum(qty * 50 + bonus)::int as q from public.invoice_items where invoice_id = v_inv.id group by 1 loop
      continue when it.q <= 0;
      insert into public.van_stock (rep_id, product_id, qty) values (v_inv.rep_id, it.pid, it.q)
      on conflict (rep_id, product_id) do update set qty = public.van_stock.qty + excluded.qty;
      insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, by_user, note)
      values ('return', it.pid, it.q, 'customer', v_inv.customer_id, 'van', v_inv.rep_id, auth.uid(), 'إلغاء فاتورة #' || v_inv.no || ' بطلب تعديل');
    end loop;
    update public.invoice_edit_requests set status = 'approved', admin_note = nullif(btrim(coalesce(p_note, '')), ''), decided_at = now(), decided_by = auth.uid()
     where id = p_request;
    delete from public.invoices where id = v_inv.id;
    return 'cancelled';
  end if;

  for it in
    select coalesce(n.pid, o.pid) as pid, coalesce(n.qty, 0) as new_qty, coalesce(o.qty, 0) as old_qty, n.price as new_price, n.name as new_name
    from (select x->>'pid' as pid, (x->>'qty')::int as qty, (x->>'price')::numeric as price, x->>'name' as name from jsonb_array_elements(r.new_items) x) n
    full join (select product_id as pid, sum(qty)::int as qty from public.invoice_items where invoice_id = v_inv.id group by 1) o on o.pid = n.pid
  loop
    v_d := it.new_qty - it.old_qty;
    if v_d <> 0 then
      select qty into v_have from public.van_stock where rep_id = v_inv.rep_id and product_id = it.pid for update;
      select short into v_short from public.products where id = it.pid;
      if v_d > 0 and coalesce(v_have, 0) < v_d * 50 then
        raise exception 'عربية المندوب مش فيها كفاية: التعديل محتاج % باكتة زيادة من % والعربية فيها %', v_d, v_short, public.fmt_qty(coalesce(v_have, 0));
      end if;
      if v_d > 0 then
        update public.van_stock set qty = qty - v_d * 50 where rep_id = v_inv.rep_id and product_id = it.pid;
      else
        insert into public.van_stock (rep_id, product_id, qty) values (v_inv.rep_id, it.pid, -v_d * 50)
        on conflict (rep_id, product_id) do update set qty = public.van_stock.qty + excluded.qty;
      end if;
      insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, invoice_id, by_user, note)
      values (case when v_d > 0 then 'sale' else 'return' end, it.pid, abs(v_d) * 50,
              case when v_d > 0 then 'van' else 'customer' end, case when v_d > 0 then v_inv.rep_id else v_inv.customer_id end,
              case when v_d > 0 then 'customer' else 'van' end, case when v_d > 0 then v_inv.customer_id else v_inv.rep_id end,
              v_inv.id, auth.uid(), 'تعديل فاتورة #' || v_inv.no);
      select (coalesce(c.raw, 0) + coalesce(c.pack, 0) * 50) into v_unit from public.product_costs c where c.product_id = it.pid;
      v_delta := v_delta + v_d * coalesce(v_unit, 0);
    end if;
    -- تحديث السطر مع الحفاظ على البونص
    if exists (select 1 from public.invoice_items where invoice_id = v_inv.id and product_id = it.pid) then
      update public.invoice_items set qty = it.new_qty, price = coalesce(it.new_price, price) where invoice_id = v_inv.id and product_id = it.pid;
    elsif it.new_qty > 0 then
      insert into public.invoice_items (invoice_id, product_id, name, qty, price) values (v_inv.id, it.pid, it.new_name, it.new_qty, it.new_price);
    end if;
  end loop;
  delete from public.invoice_items where invoice_id = v_inv.id and qty = 0 and bonus = 0;

  update public.invoice_edit_requests set status = 'approved', admin_note = nullif(btrim(coalesce(p_note, '')), ''), decided_at = now(), decided_by = auth.uid()
   where id = p_request;
  select sum(qty * price) into v_total from public.invoice_items where invoice_id = v_inv.id;
  update public.invoices set total = v_total, commission = round(v_total * comm_rate / 100, 2) where id = v_inv.id;
  insert into public.invoice_costs (invoice_id, cost) values (v_inv.id, greatest(v_delta, 0))
  on conflict (invoice_id) do update set cost = greatest(public.invoice_costs.cost + v_delta, 0);
  return 'approved';
end $$;

-- تصفير المبيعات (أدمن): يمسح الفواتير والحركة والعربيات ويرجّع المخزن الرئيسي 100 باكتة من كل صنف
create or replace function public.reset_demo()
returns void language plpgsql security definer set search_path = public as $$
declare v_wh uuid;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  delete from public.invoice_edit_requests where true;
  delete from public.invoices where true;
  delete from public.batches where true;
  delete from public.stock_moves where true;
  delete from public.load_requests where true;
  delete from public.van_stock where true;
  delete from public.warehouse_stock where true;
  update public.products set stock = 100, price = case id when 'sada' then 300 else 330 end where true;
  update public.product_costs set raw = case product_id when 'sada' then 130 else 145 end, pack = 1.9 where true;
  select id into v_wh from public.warehouses where active order by created_at limit 1;
  insert into public.warehouse_stock (warehouse_id, product_id, qty) select v_wh, id, 5000 from public.products;
  insert into public.stock_moves (type, product_id, qty, to_kind, to_id, by_user, note)
    select 'opening', id, 5000, 'warehouse', v_wh, auth.uid(), 'مخزون افتتاحي' from public.products;
  insert into public.batches (product_id, kilos, packets, tier, pack, raw_kg, cost, note, warehouse_id) values
    ('sada', 50, 100, 'شريحة 100 كجم (نوعين)', 1.9, 260, 22500, 'مخزون افتتاحي', v_wh),
    ('mahwag', 50, 100, 'شريحة 100 كجم (نوعين)', 1.9, 290, 24000, 'مخزون افتتاحي', v_wh);
  perform setval('public.invoice_no_seq', 1001, false);
end $$;

-- ============================ صلاحيات الدوال ============================
revoke execute on all functions in schema public from public, anon;
grant execute on function public.fmt_qty(bigint), public.is_admin(), public.is_active_user(), public.my_routes(), public.is_keeper(), public.my_warehouse(),
  public.can_manage_wh(uuid), public.open_shift(uuid), public.list_reps(),
  public.create_invoice(uuid, jsonb), public.cancel_invoice(uuid),
  public.add_batch(text, numeric, numeric, numeric, text, text, boolean, uuid),
  public.admin_create_user(text, text, text, text, numeric, numeric, text[], boolean, text, uuid),
  public.admin_update_user(uuid, text, text, text, text, numeric, numeric, text[], boolean, text, uuid),
  public.admin_delete_user(uuid), public.reset_demo(),
  public.request_invoice_edit(uuid, jsonb, text), public.decide_invoice_edit(uuid, boolean, text),
  public.report_location(double precision, double precision, real), public.set_customer_location(uuid, double precision, double precision),
  public.start_shift(double precision, double precision), public.end_shift(double precision, double precision),
  public.receive_stock(uuid, jsonb, text), public.request_load(uuid, jsonb, text), public.cancel_load_request(uuid),
  public.set_load_status(uuid, text, text), public.load_van(uuid, uuid, jsonb, uuid, text), public.unload_van(uuid, uuid, jsonb, text),
  public.stock_report(text, uuid, timestamptz, timestamptz)
  to authenticated;

-- ============================ صور العملاء (Storage) ============================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('customer-photos', 'customer-photos', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

-- الصور في فولدر باسم العميل: <customer_id>/<file>.jpg — بيشوفها ويرفعها اللي يقدر يشوف العميل
drop policy if exists "customer photos read" on storage.objects;
create policy "customer photos read" on storage.objects for select to authenticated
  using (bucket_id = 'customer-photos' and exists (select 1 from public.customers c where c.id::text = (storage.foldername(name))[1]));
drop policy if exists "customer photos upload" on storage.objects;
create policy "customer photos upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'customer-photos' and public.is_active_user()
              and exists (select 1 from public.customers c where c.id::text = (storage.foldername(name))[1]));
drop policy if exists "customer photos delete" on storage.objects;
create policy "customer photos delete" on storage.objects for delete to authenticated
  using (bucket_id = 'customer-photos' and public.is_admin());

-- ============================ التحديث اللحظي ============================
do $$
declare t text;
begin
  foreach t in array array['app_settings', 'warehouses', 'warehouse_stock', 'van_stock', 'load_requests', 'shifts'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null;
    end;
  end loop;
end $$;

-- =====================================================================
--  تحديث: وضع الصيانة (الأدمن يقفل التطبيق على الموظفين ويفتحه في أي وقت)
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run
--  آمن: مش بيمسح أي بيانات، وينفع يتشغل أكتر من مرة. محتاج ملف 04 يكون اتشغل قبله.
-- =====================================================================

alter table public.app_settings
  add column if not exists maintenance         boolean not null default false,
  add column if not exists maintenance_message text,
  add column if not exists maintenance_phone   text,
  add column if not exists maintenance_until   timestamptz;

-- حالة الصيانة: بتتقري حتى قبل تسجيل الدخول (عشان صفحة الدخول تعرض رسالة الصيانة)
create or replace function public.get_maintenance()
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('on', maintenance, 'message', maintenance_message, 'phone', maintenance_phone, 'until', maintenance_until)
    from public.app_settings where id = 1;
$$;
revoke all on function public.get_maintenance() from public;
grant execute on function public.get_maintenance() to anon, authenticated;

-- وقت الصيانة: أي حد غير الأدمن مايقدرش يبيع أو يبدأ شغل أو يطلب تحميل أو يضيف عميل
create or replace function public.block_in_maintenance()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce((select maintenance from public.app_settings where id = 1), false) and not public.is_admin() then
    raise exception 'التطبيق في الصيانة دلوقتي، جرّب بعد شوية';
  end if;
  return new;
end $$;

drop trigger if exists maintenance_guard on public.invoices;
create trigger maintenance_guard before insert on public.invoices for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.shifts;
create trigger maintenance_guard before insert on public.shifts for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.load_requests;
create trigger maintenance_guard before insert on public.load_requests for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.customers;
create trigger maintenance_guard before insert on public.customers for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.invoice_edit_requests;
create trigger maintenance_guard before insert on public.invoice_edit_requests for each row execute function public.block_in_maintenance();



-- ===================== (06) إعدادات الشركة والترخيص =====================
-- =====================================================================
--  تحديث: إعدادات الشركة + الفترة التجريبية (الديمو) والتفعيل
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run
--  آمن: مش بيمسح أي بيانات، وينفع يتشغل أكتر من مرة. محتاج 04 و05 يكونوا اتشغلوا قبله.
--  بعد التشغيل، نظامك إنت بيفضل "مفعّل" زي ما هو.
-- =====================================================================

-- ============================ بيانات الشركة ============================
alter table public.app_settings
  add column if not exists company_name    text not null default 'بن التلقيمة بالجملة',
  add column if not exists company_tagline text not null default 'نظام المبيعات والمخزون والعملاء',
  add column if not exists company_phone   text,
  add column if not exists company_address text,
  add column if not exists invoice_footer  text not null default 'شكراً لتعاملكم معنا',
  add column if not exists logo_url        text,
  add column if not exists pack_size       integer not null default 50,
  add column if not exists routes          jsonb not null default '[]'::jsonb;

do $$ begin
  alter table public.app_settings add constraint app_settings_pack_size_chk check (pack_size between 1 and 1000);
exception when duplicate_object then null; end $$;

-- خطوط السير الحالية (اسم + كود يبدأ بيه كود العميل + المناطق اللي جواه)
update public.app_settings set routes = '[
  {"name":"العجوزة","code":"AG","areas":["الشاذلي","النواش","أبو المحاسن","شهري","محكمة الأسرة","المهندسين","سفنكس"]},
  {"name":"الدقي","code":"DK","areas":["مساكن الجامعة","المبعوثين","التحرير","الأنصار","نادي الصيد","ميشيل باخوم","المشتل","الرسايات","جامعة القاهرة","أولاد علام","شارع الدقي"]},
  {"name":"شارع القصر العيني","code":"QE","areas":["أمام القصر","الشيخ علي يوسف","معهد الدراسات"]},
  {"name":"الطوابق","code":"TW","areas":["كعبيش","الشهيد","المنشية","نبيل طه","مريوطية","أول الطوابق"]}
]'::jsonb where id = 1 and routes = '[]'::jsonb;

-- عدد الأظرف في الباكتة (بيتقري من الإعدادات)
create or replace function public.pack_size() returns integer
language sql stable security definer set search_path = public as $$
  select coalesce((select pack_size from public.app_settings where id = 1), 50);
$$;

-- مينفعش يتغير بعد ما يبقى فيه حركة مخزون (عشان الكميات المتسجلة متبوظش)
create or replace function public.guard_pack_size() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.pack_size is distinct from old.pack_size and (
       exists (select 1 from public.stock_moves) or exists (select 1 from public.invoices)
    or exists (select 1 from public.warehouse_stock where qty <> 0) or exists (select 1 from public.van_stock where qty <> 0)) then
    raise exception 'مينفعش تغيّر عدد الأظرف في الباكتة بعد ما بدأت حركة مخزون أو فواتير. استخدم «ابدأ من جديد» الأول.';
  end if;
  return new;
end $$;
drop trigger if exists app_settings_pack_guard on public.app_settings;
create trigger app_settings_pack_guard before update on public.app_settings for each row execute function public.guard_pack_size();

-- ============================ الأصناف ============================
alter table public.products
  add column if not exists active      boolean not null default true,
  add column if not exists sort        integer not null default 0;
update public.products set sort = case id when 'sada' then 1 when 'mahwag' then 2 else sort end where sort = 0;

drop policy if exists products_admin_insert on public.products;
create policy products_admin_insert on public.products for insert to authenticated with check (public.is_admin());

-- كود العميل التلقائي من كود خط السير في الإعدادات
create or replace function public.customer_default_code() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_code text;
begin
  if new.code is null or btrim(new.code) = '' then
    select nullif(btrim(r->>'code'), '') into v_code
      from public.app_settings s, jsonb_array_elements(s.routes) r
     where s.id = 1 and r->>'name' = new.route limit 1;
    new.code := coalesce(v_code, 'CU') || '-N' || lpad(nextval('public.customer_code_seq')::text, 3, '0');
  end if;
  return new;
end $$;

-- حفظ خطوط السير (مع تغيير الاسم في العملاء والفواتير والمناديب)
create or replace function public.save_routes(p_routes jsonb, p_renames jsonb default '[]'::jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare r jsonb; v_from text; v_to text; v_n int; v_names text[];
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if jsonb_typeof(p_routes) <> 'array' or jsonb_array_length(p_routes) = 0 then raise exception 'لازم يبقى فيه خط سير واحد على الأقل'; end if;
  select array_agg(btrim(x->>'name')) into v_names from jsonb_array_elements(p_routes) x;
  if exists (select 1 from unnest(v_names) n where n is null or n = '') then raise exception 'فيه خط سير من غير اسم'; end if;
  if (select count(distinct n) from unnest(v_names) n) <> array_length(v_names, 1) then raise exception 'فيه اسمين خط سير متكررين'; end if;
  for r in select * from jsonb_array_elements(coalesce(p_renames, '[]'::jsonb)) loop
    v_from := btrim(r->>'from'); v_to := btrim(r->>'to');
    if v_from is null or v_to is null or v_from = v_to then continue; end if;
    update public.customers set route = v_to where route = v_from;
    update public.invoices set route = v_to where route = v_from;
    update public.profiles set routes = array_replace(routes, v_from, v_to) where v_from = any(routes);
  end loop;
  select count(*) into v_n from public.customers where not (route = any(v_names));
  if v_n > 0 then
    raise exception 'فيه % عميل على خط سير هتشيله (%). انقلهم لخط تاني الأول.', v_n,
      (select string_agg(distinct route, '، ') from public.customers where not (route = any(v_names)));
  end if;
  update public.profiles set routes = array(select x from unnest(routes) x where x = any(v_names)) where role = 'rep';
  update public.app_settings set routes = p_routes, updated_at = now() where id = 1;
end $$;

-- ============================ الترخيص (الفترة التجريبية والتفعيل) ============================
-- الجدول ده محدش يقدر يعدله من التطبيق، ولا حتى أدمن الشركة. بيتعدل من SQL Editor بس (يعني إنت).
create table if not exists public.license (
  id           integer primary key default 1 check (id = 1),
  plan         text not null default 'active' check (plan in ('trial', 'active', 'suspended')),
  trial_until  timestamptz,
  client_name  text,
  vendor_name  text,
  vendor_phone text,
  updated_at   timestamptz not null default now()
);
insert into public.license (id, plan) values (1, 'active') on conflict (id) do nothing;
alter table public.license enable row level security;
drop policy if exists license_read on public.license;
create policy license_read on public.license for select to authenticated using (true);

create or replace function public.license_locked() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select plan = 'suspended' or (plan = 'trial' and trial_until is not null and trial_until < now()) from public.license where id = 1), false);
$$;

-- البيانات اللي بتظهر قبل الدخول: اسم الشركة واللوجو والصيانة وحالة الاشتراك
create or replace function public.get_public_info()
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'company', s.company_name, 'tagline', s.company_tagline, 'logo', s.logo_url,
    'maintenance', jsonb_build_object('on', s.maintenance, 'message', s.maintenance_message, 'phone', s.maintenance_phone, 'until', s.maintenance_until),
    'license', (select jsonb_build_object('plan', l.plan, 'trialUntil', l.trial_until, 'locked', public.license_locked(),
                       'clientName', l.client_name, 'vendorName', l.vendor_name, 'vendorPhone', l.vendor_phone) from public.license l where l.id = 1))
  from public.app_settings s where s.id = 1;
$$;

-- أوامر ليك إنت بس (من SQL Editor): ------------------------------------
-- ابدأ فترة تجريبية:   select public.vendor_start_trial(14, 'اسم الشركة العميلة', 'اسمك', '01xxxxxxxxx');
-- مدّ الفترة:          select public.vendor_extend_trial(7);
-- فعّل بعد الدفع:      select public.vendor_activate();
-- وقّف (مثلاً متأخر في الدفع): select public.vendor_suspend();
create or replace function public.vendor_start_trial(p_days integer, p_client text default null, p_vendor text default null, p_phone text default null)
returns text language plpgsql security definer set search_path = public as $$
begin
  update public.license set plan = 'trial', trial_until = now() + make_interval(days => greatest(p_days, 1)),
    client_name = coalesce(p_client, client_name), vendor_name = coalesce(p_vendor, vendor_name),
    vendor_phone = coalesce(p_phone, vendor_phone), updated_at = now() where id = 1;
  return 'الفترة التجريبية شغالة لحد ' || to_char((select trial_until from public.license where id = 1) at time zone 'Africa/Cairo', 'YYYY-MM-DD HH24:MI');
end $$;
create or replace function public.vendor_extend_trial(p_days integer)
returns text language plpgsql security definer set search_path = public as $$
begin
  update public.license set plan = 'trial', trial_until = greatest(coalesce(trial_until, now()), now()) + make_interval(days => p_days), updated_at = now() where id = 1;
  return 'الفترة التجريبية اتمدت لحد ' || to_char((select trial_until from public.license where id = 1) at time zone 'Africa/Cairo', 'YYYY-MM-DD HH24:MI');
end $$;
create or replace function public.vendor_activate()
returns text language plpgsql security definer set search_path = public as $$
begin
  update public.license set plan = 'active', trial_until = null, updated_at = now() where id = 1;
  return 'النظام اتفعّل ✔';
end $$;
create or replace function public.vendor_suspend()
returns text language plpgsql security definer set search_path = public as $$
begin
  update public.license set plan = 'suspended', updated_at = now() where id = 1;
  return 'النظام اتوقف. البيانات محفوظة، وتقدر ترجّعه بـ vendor_activate()';
end $$;

-- الحماية في قاعدة البيانات: لو الاشتراك منتهي محدش يسجل حاجة جديدة، ولو صيانة الموظفين بس
create or replace function public.block_in_maintenance()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.license_locked() then
    raise exception 'الفترة التجريبية خلصت أو الاشتراك موقوف. تواصل مع مزوّد النظام لتفعيله.';
  end if;
  if coalesce((select maintenance from public.app_settings where id = 1), false) and not public.is_admin() then
    raise exception 'التطبيق في الصيانة دلوقتي، جرّب بعد شوية';
  end if;
  return new;
end $$;
drop trigger if exists maintenance_guard on public.stock_moves;
create trigger maintenance_guard before insert on public.stock_moves for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.batches;
create trigger maintenance_guard before insert on public.batches for each row execute function public.block_in_maintenance();

-- ============================ ابدأ من جديد (لما العميل يدفع ويبدأ ببياناته الحقيقية) ============================
create or replace function public.start_fresh(p_confirm text, p_delete_customers boolean default true, p_delete_staff boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if btrim(coalesce(p_confirm, '')) <> 'امسح' then raise exception 'اكتب كلمة «امسح» للتأكيد'; end if;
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

-- ============================ الدوال اللي بتستخدم عدد الأظرف في الباكتة ============================
create or replace function public.fmt_qty(p_sachets bigint) returns text
language sql stable as $$
  select case
    when coalesce(p_sachets, 0) = 0 then '0'
    when p_sachets % public.pack_size() = 0 then (p_sachets / public.pack_size()) || ' باكتة'
    when p_sachets < public.pack_size() then p_sachets || ' ظرف'
    else (p_sachets / public.pack_size()) || ' باكتة + ' || (p_sachets % public.pack_size()) || ' ظرف' end;
$$;

create or replace function public.receive_stock(p_warehouse uuid, p_items jsonb, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare it record; v_n int := 0;
begin
  if not public.can_manage_wh(p_warehouse) then raise exception 'غير مسموح'; end if;
  if not exists (select 1 from public.warehouses where id = p_warehouse and active) then raise exception 'المخزن غير موجود'; end if;
  for it in
    select x->>'pid' as pid, sum(coalesce((x->>'packets')::int, 0) * public.pack_size() + coalesce((x->>'sachets')::int, 0)) as q
      from jsonb_array_elements(p_items) x group by 1
  loop
    continue when it.q is null or it.q = 0;
    if it.q < 0 then raise exception 'الكمية لا يمكن أن تكون سالبة'; end if;
    if not exists (select 1 from public.products where id = it.pid) then raise exception 'صنف غير موجود'; end if;
    insert into public.warehouse_stock (warehouse_id, product_id, qty) values (p_warehouse, it.pid, it.q)
    on conflict (warehouse_id, product_id) do update set qty = public.warehouse_stock.qty + excluded.qty;
    insert into public.stock_moves (type, product_id, qty, from_kind, to_kind, to_id, by_user, note)
    values ('receipt', it.pid, it.q, 'supplier', 'warehouse', p_warehouse, auth.uid(), nullif(btrim(coalesce(p_note, '')), ''));
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'أدخل كمية لصنف واحد على الأقل'; end if;
end $$;

create or replace function public.add_batch(p_product text, p_kilos numeric, p_raw_kg numeric,
  p_pack numeric, p_tier text, p_note text, p_update_cost boolean, p_warehouse uuid default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_packets int := floor(p_kilos * 2);
  v_cost public.product_costs;
  v_wh uuid := p_warehouse;
  v_have numeric;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if v_packets <= 0 then raise exception 'أدخل كمية صحيحة بالكيلو (نص كيلو على الأقل)'; end if;
  if not exists (select 1 from public.products where id = p_product) then raise exception 'صنف غير موجود'; end if;
  if v_wh is null then select id into v_wh from public.warehouses where active order by created_at limit 1; end if;
  select * into v_cost from public.product_costs where product_id = p_product;
  -- الرصيد الحالي (كل المخازن + كل العربيات) بالباكتة، للمتوسط المرجّح
  select (coalesce((select sum(qty) from public.warehouse_stock where product_id = p_product), 0)
        + coalesce((select sum(qty) from public.van_stock where product_id = p_product), 0)) / public.pack_size()::numeric into v_have;
  if p_update_cost then
    insert into public.product_costs (product_id, raw, pack)
    values (p_product,
      round((v_have * coalesce(v_cost.raw, 0) + v_packets * p_raw_kg / 2) / (v_have + v_packets), 2),
      round((v_have * coalesce(v_cost.pack, 0) + v_packets * p_pack) / (v_have + v_packets), 3))
    on conflict (product_id) do update set raw = excluded.raw, pack = excluded.pack;
  end if;
  insert into public.warehouse_stock (warehouse_id, product_id, qty) values (v_wh, p_product, v_packets * public.pack_size())
  on conflict (warehouse_id, product_id) do update set qty = public.warehouse_stock.qty + excluded.qty;
  insert into public.stock_moves (type, product_id, qty, from_kind, to_kind, to_id, by_user, note)
  values ('receipt', p_product, v_packets * public.pack_size(), 'supplier', 'warehouse', v_wh, auth.uid(), coalesce(nullif(p_note, ''), 'دفعة إنتاج'));
  insert into public.batches (product_id, kilos, packets, tier, pack, raw_kg, cost, note, warehouse_id)
  values (p_product, p_kilos, v_packets, p_tier, p_pack, p_raw_kg,
          v_packets * (p_raw_kg / 2 + p_pack * public.pack_size()), coalesce(nullif(p_note, ''), 'دفعة إنتاج'), v_wh);
end $$;

create or replace function public.load_van(p_rep uuid, p_warehouse uuid, p_items jsonb, p_request uuid default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare it record; v_have int; v_loaded jsonb := '[]'; r public.load_requests; v_short text;
begin
  if not public.can_manage_wh(p_warehouse) then raise exception 'غير مسموح'; end if;
  if not exists (select 1 from public.profiles where id = p_rep and role = 'rep') then raise exception 'المندوب غير موجود'; end if;
  if p_request is not null then
    select * into r from public.load_requests where id = p_request for update;
    if not found or r.rep_id <> p_rep then raise exception 'طلب التحميل غير موجود'; end if;
    if r.status not in ('pending', 'preparing') then raise exception 'الطلب ده اتقفل قبل كده'; end if;
  end if;
  for it in
    select x->>'pid' as pid, sum(coalesce((x->>'packets')::int, 0) * public.pack_size() + coalesce((x->>'sachets')::int, 0)) as q
      from jsonb_array_elements(p_items) x group by 1
  loop
    continue when it.q is null or it.q <= 0;
    select qty into v_have from public.warehouse_stock where warehouse_id = p_warehouse and product_id = it.pid for update;
    select short into v_short from public.products where id = it.pid;
    if v_short is null then raise exception 'صنف غير موجود'; end if;
    if coalesce(v_have, 0) < it.q then
      raise exception 'المخزن مش فيه كفاية من %: المطلوب % والمتاح %', v_short, public.fmt_qty(it.q), public.fmt_qty(coalesce(v_have, 0));
    end if;
    update public.warehouse_stock set qty = qty - it.q where warehouse_id = p_warehouse and product_id = it.pid;
    insert into public.van_stock (rep_id, product_id, qty) values (p_rep, it.pid, it.q)
    on conflict (rep_id, product_id) do update set qty = public.van_stock.qty + excluded.qty;
    insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, request_id, by_user, note)
    values ('load', it.pid, it.q, 'warehouse', p_warehouse, 'van', p_rep, p_request, auth.uid(), nullif(btrim(coalesce(p_note, '')), ''));
    v_loaded := v_loaded || jsonb_build_object('pid', it.pid, 'name', v_short, 'sachets', it.q);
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
                else coalesce((select sum(coalesce((x->>'packets')::int, 0) * public.pack_size() + coalesce((x->>'sachets')::int, 0))
                                 from jsonb_array_elements(p_items) x where x->>'pid' = v.product_id), 0) end as q
      from public.van_stock v where v.rep_id = p_rep
  loop
    continue when it.q <= 0;
    select qty into v_have from public.van_stock where rep_id = p_rep and product_id = it.pid for update;
    select short into v_short from public.products where id = it.pid;
    if v_have < it.q then raise exception 'العربية فيها % بس من %', public.fmt_qty(v_have), v_short; end if;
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

create or replace function public.create_invoice(p_customer uuid, p_items jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_prof  public.profiles;
  v_cust  public.customers;
  v_prod  public.products;
  v_item  record;
  v_have  int;
  v_unit  numeric;
  v_total numeric := 0;
  v_cost  numeric := 0;
  v_bonus int := 0;
  v_bval  numeric := 0;
  v_max   numeric;
  v_inv   public.invoices;
begin
  select * into v_prof from public.profiles where id = auth.uid() and active;
  if not found then raise exception 'الحساب غير نشط أو غير مسجل'; end if;
  if v_prof.role = 'rep' and public.open_shift(v_prof.id) is null then raise exception 'دوس «بدء العمل» الأول عشان تقدر تبيع'; end if;
  if v_prof.role not in ('rep', 'admin') then raise exception 'غير مسموح'; end if;

  select * into v_cust from public.customers where id = p_customer;
  if not found then raise exception 'من فضلك اختر العميل أولاً'; end if;
  if v_prof.role <> 'admin' and not (v_cust.route = any(v_prof.routes) or coalesce(v_cust.created_by = v_prof.id, false)) then
    raise exception 'هذا العميل ليس ضمن خطوط سيرك';
  end if;
  if exists (select 1 from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::int, 0) < 0 or coalesce((x->>'bonus')::int, 0) < 0) then
    raise exception 'الكمية لا يمكن أن تكون سالبة';
  end if;

  insert into public.invoices (rep_id, rep_name, customer_id, customer_name, route, comm_rate)
  values (v_prof.id, v_prof.name, v_cust.id, v_cust.shop, v_cust.route, v_prof.commission)
  returning * into v_inv;

  for v_item in
    select x->>'pid' as pid, sum(coalesce((x->>'qty')::int, 0)) as qty, sum(coalesce((x->>'bonus')::int, 0)) as bonus
      from jsonb_array_elements(p_items) x group by 1
  loop
    continue when v_item.qty + v_item.bonus <= 0;
    select * into v_prod from public.products where id = v_item.pid;
    if not found then raise exception 'صنف غير موجود'; end if;
    select qty into v_have from public.van_stock where rep_id = v_prof.id and product_id = v_prod.id for update;
    if coalesce(v_have, 0) < v_item.qty * public.pack_size() + v_item.bonus then
      raise exception 'العربية مش فيها كفاية من %: محتاج % والمتاح %. اطلب تحميل.', v_prod.short, public.fmt_qty(v_item.qty * public.pack_size() + v_item.bonus), public.fmt_qty(coalesce(v_have, 0));
    end if;
    select (coalesce(c.raw, 0) + coalesce(c.pack, 0) * public.pack_size()) / public.pack_size()::numeric into v_unit from public.product_costs c where c.product_id = v_prod.id;
    v_unit := coalesce(v_unit, 0);

    insert into public.invoice_items (invoice_id, product_id, name, qty, price, bonus)
    values (v_inv.id, v_prod.id, v_prod.short, v_item.qty, v_prod.price, v_item.bonus);
    update public.van_stock set qty = qty - (v_item.qty * public.pack_size() + v_item.bonus) where rep_id = v_prof.id and product_id = v_prod.id;
    if v_item.qty > 0 then
      insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, invoice_id, by_user)
      values ('sale', v_prod.id, v_item.qty * public.pack_size(), 'van', v_prof.id, 'customer', v_cust.id, v_inv.id, v_prof.id);
    end if;
    if v_item.bonus > 0 then
      insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, invoice_id, by_user)
      values ('bonus', v_prod.id, v_item.bonus, 'van', v_prof.id, 'customer', v_cust.id, v_inv.id, v_prof.id);
    end if;

    v_total := v_total + v_item.qty * v_prod.price;
    v_bonus := v_bonus + v_item.bonus;
    v_bval  := v_bval + v_item.bonus * v_prod.price / public.pack_size()::numeric;
    v_cost  := v_cost + (v_item.qty * public.pack_size() + v_item.bonus) * v_unit;
  end loop;

  if v_total <= 0 then raise exception 'أدخل عدد الباكتات لصنف واحد على الأقل (البونص لازم يكون مع بيعة)'; end if;
  select max_bonus_pct into v_max from public.app_settings where id = 1;
  if v_bval > round(v_total * coalesce(v_max, 0) / 100, 2) + 0.005 then
    raise exception 'البونص أكبر من المسموح: قيمته % ج.م والحد الأقصى %%% من الفاتورة (% ج.م)', round(v_bval, 2), trim_scale(coalesce(v_max, 0)), round(v_total * coalesce(v_max, 0) / 100, 2);
  end if;

  update public.invoices
     set total = v_total, commission = round(v_total * comm_rate / 100, 2), bonus_sachets = v_bonus, bonus_value = round(v_bval, 2)
   where id = v_inv.id
  returning * into v_inv;
  insert into public.invoice_costs (invoice_id, cost) values (v_inv.id, round(v_cost, 2));

  return jsonb_build_object('id', v_inv.id, 'no', v_inv.no, 'date', v_inv.created_at,
    'customerName', v_inv.customer_name, 'route', v_inv.route,
    'total', v_inv.total, 'commission', v_inv.commission, 'bonusSachets', v_inv.bonus_sachets, 'bonusValue', v_inv.bonus_value);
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
  for it in select product_id as pid, sum(qty * public.pack_size() + bonus)::int as q from public.invoice_items where invoice_id = p_id group by 1 loop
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

create or replace function public.decide_invoice_edit(p_request uuid, p_approve boolean, p_note text)
returns text language plpgsql security definer set search_path = public as $$
declare
  r       public.invoice_edit_requests;
  v_inv   public.invoices;
  it      record;
  v_have  int;
  v_unit  numeric;
  v_delta numeric := 0;
  v_total numeric;
  v_short text;
  v_d     int;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  select * into r from public.invoice_edit_requests where id = p_request for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  if r.status <> 'pending' then raise exception 'الطلب ده اتقرر قبل كده'; end if;
  if not p_approve then
    update public.invoice_edit_requests set status = 'rejected', admin_note = nullif(btrim(coalesce(p_note, '')), ''), decided_at = now(), decided_by = auth.uid()
     where id = p_request;
    return 'rejected';
  end if;
  select * into v_inv from public.invoices where id = r.invoice_id for update;
  if not found then raise exception 'الفاتورة دي اتلغت، مينفعش تتعدل'; end if;
  if v_inv.rep_id is null then raise exception 'المندوب بتاع الفاتورة دي اتحذف'; end if;

  -- طلب إلغاء: كل الكمية (والبونص) ترجع للعربية
  if jsonb_array_length(r.new_items) = 0 then
    for it in select product_id as pid, sum(qty * public.pack_size() + bonus)::int as q from public.invoice_items where invoice_id = v_inv.id group by 1 loop
      continue when it.q <= 0;
      insert into public.van_stock (rep_id, product_id, qty) values (v_inv.rep_id, it.pid, it.q)
      on conflict (rep_id, product_id) do update set qty = public.van_stock.qty + excluded.qty;
      insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, by_user, note)
      values ('return', it.pid, it.q, 'customer', v_inv.customer_id, 'van', v_inv.rep_id, auth.uid(), 'إلغاء فاتورة #' || v_inv.no || ' بطلب تعديل');
    end loop;
    update public.invoice_edit_requests set status = 'approved', admin_note = nullif(btrim(coalesce(p_note, '')), ''), decided_at = now(), decided_by = auth.uid()
     where id = p_request;
    delete from public.invoices where id = v_inv.id;
    return 'cancelled';
  end if;

  for it in
    select coalesce(n.pid, o.pid) as pid, coalesce(n.qty, 0) as new_qty, coalesce(o.qty, 0) as old_qty, n.price as new_price, n.name as new_name
    from (select x->>'pid' as pid, (x->>'qty')::int as qty, (x->>'price')::numeric as price, x->>'name' as name from jsonb_array_elements(r.new_items) x) n
    full join (select product_id as pid, sum(qty)::int as qty from public.invoice_items where invoice_id = v_inv.id group by 1) o on o.pid = n.pid
  loop
    v_d := it.new_qty - it.old_qty;
    if v_d <> 0 then
      select qty into v_have from public.van_stock where rep_id = v_inv.rep_id and product_id = it.pid for update;
      select short into v_short from public.products where id = it.pid;
      if v_d > 0 and coalesce(v_have, 0) < v_d * public.pack_size() then
        raise exception 'عربية المندوب مش فيها كفاية: التعديل محتاج % باكتة زيادة من % والعربية فيها %', v_d, v_short, public.fmt_qty(coalesce(v_have, 0));
      end if;
      if v_d > 0 then
        update public.van_stock set qty = qty - v_d * public.pack_size() where rep_id = v_inv.rep_id and product_id = it.pid;
      else
        insert into public.van_stock (rep_id, product_id, qty) values (v_inv.rep_id, it.pid, -v_d * public.pack_size())
        on conflict (rep_id, product_id) do update set qty = public.van_stock.qty + excluded.qty;
      end if;
      insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, invoice_id, by_user, note)
      values (case when v_d > 0 then 'sale' else 'return' end, it.pid, abs(v_d) * public.pack_size(),
              case when v_d > 0 then 'van' else 'customer' end, case when v_d > 0 then v_inv.rep_id else v_inv.customer_id end,
              case when v_d > 0 then 'customer' else 'van' end, case when v_d > 0 then v_inv.customer_id else v_inv.rep_id end,
              v_inv.id, auth.uid(), 'تعديل فاتورة #' || v_inv.no);
      select (coalesce(c.raw, 0) + coalesce(c.pack, 0) * public.pack_size()) into v_unit from public.product_costs c where c.product_id = it.pid;
      v_delta := v_delta + v_d * coalesce(v_unit, 0);
    end if;
    -- تحديث السطر مع الحفاظ على البونص
    if exists (select 1 from public.invoice_items where invoice_id = v_inv.id and product_id = it.pid) then
      update public.invoice_items set qty = it.new_qty, price = coalesce(it.new_price, price) where invoice_id = v_inv.id and product_id = it.pid;
    elsif it.new_qty > 0 then
      insert into public.invoice_items (invoice_id, product_id, name, qty, price) values (v_inv.id, it.pid, it.new_name, it.new_qty, it.new_price);
    end if;
  end loop;
  delete from public.invoice_items where invoice_id = v_inv.id and qty = 0 and bonus = 0;

  update public.invoice_edit_requests set status = 'approved', admin_note = nullif(btrim(coalesce(p_note, '')), ''), decided_at = now(), decided_by = auth.uid()
   where id = p_request;
  select sum(qty * price) into v_total from public.invoice_items where invoice_id = v_inv.id;
  update public.invoices set total = v_total, commission = round(v_total * comm_rate / 100, 2) where id = v_inv.id;
  insert into public.invoice_costs (invoice_id, cost) values (v_inv.id, greatest(v_delta, 0))
  on conflict (invoice_id) do update set cost = greatest(public.invoice_costs.cost + v_delta, 0);
  return 'approved';
end $$;

create or replace function public.reset_demo()
returns void language plpgsql security definer set search_path = public as $$
declare v_wh uuid; v_ps int := public.pack_size();
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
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
end $$;

-- ============================ التكاليف (عامة لأي شركة) ============================
-- كل صنف ليه بنود تكلفة بيحددها الأدمن: اسم البند + المبلغ + هل هو على الباكتة ولا على الظرف.
-- مثال قهوة: بن خام 130 / باكتة + تغليف 1.9 / ظرف. مثال تاجر: سعر شراء 250 / باكتة + نقل 5 / باكتة.
alter table public.product_costs add column if not exists items jsonb not null default '[]'::jsonb;
update public.product_costs set items = jsonb_build_array(
    jsonb_build_object('name', 'بن خام', 'amount', raw, 'per', 'pack'),
    jsonb_build_object('name', 'تغليف وطباعة', 'amount', pack, 'per', 'unit'))
  where items = '[]'::jsonb and product_id in ('sada', 'mahwag');
update public.product_costs set items = jsonb_build_array(jsonb_build_object('name', 'تكلفة الباكتة', 'amount', raw + pack * public.pack_size(), 'per', 'pack'))
  where items = '[]'::jsonb;

-- raw = مجموع البنود على الباكتة، pack = مجموع البنود على الظرف (الفواتير بتحسب التكلفة منهم)
create or replace function public.sync_cost_items() returns trigger
language plpgsql as $$
begin
  if jsonb_typeof(new.items) = 'array' and jsonb_array_length(new.items) > 0 then
    new.raw  := round(coalesce((select sum((x->>'amount')::numeric) from jsonb_array_elements(new.items) x where coalesce(x->>'per', 'pack') = 'pack'), 0), 2);
    new.pack := round(coalesce((select sum((x->>'amount')::numeric) from jsonb_array_elements(new.items) x where x->>'per' = 'unit'), 0), 3);
  end if;
  return new;
end $$;
drop trigger if exists product_costs_sync on public.product_costs;
create trigger product_costs_sync before insert or update on public.product_costs for each row execute function public.sync_cost_items();

alter table public.batches
  alter column kilos set default 0, alter column pack set default 0, alter column raw_kg set default 0,
  add column if not exists items jsonb,
  add column if not exists unit_cost numeric(12,3);

-- دفعة شراء / إنتاج: كمية بالباكتة + بنود تكلفة الدفعة، ولو عايز تتحدث تكلفة الصنف بالمتوسط المرجّح
create or replace function public.add_purchase(p_product text, p_packets integer, p_items jsonb, p_note text default null,
  p_update_cost boolean default true, p_warehouse uuid default null)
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

  insert into public.warehouse_stock (warehouse_id, product_id, qty) values (v_wh, p_product, p_packets * v_ps)
  on conflict (warehouse_id, product_id) do update set qty = public.warehouse_stock.qty + excluded.qty;
  insert into public.stock_moves (type, product_id, qty, from_kind, to_kind, to_id, by_user, note)
  values ('receipt', p_product, p_packets * v_ps, 'supplier', 'warehouse', v_wh, auth.uid(), coalesce(nullif(p_note, ''), 'دفعة شراء / إنتاج'));
  insert into public.batches (product_id, kilos, packets, tier, pack, raw_kg, cost, note, warehouse_id, items, unit_cost)
  values (p_product, 0, p_packets, null, v_per_unit, v_per_pack, round(p_packets * v_unit, 2),
          coalesce(nullif(p_note, ''), 'دفعة شراء / إنتاج'), v_wh, p_items, round(v_unit, 3));
end $$;
revoke all on function public.add_purchase(text, integer, jsonb, text, boolean, uuid) from public, anon;
grant execute on function public.add_purchase(text, integer, jsonb, text, boolean, uuid) to authenticated;

-- ============================ اللوجو (Storage) ============================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('branding', 'branding', true, 2097152, array['image/png', 'image/jpeg', 'image/webp', 'image/svg+xml'])
on conflict (id) do nothing;
drop policy if exists "branding admin write" on storage.objects;
create policy "branding admin write" on storage.objects for insert to authenticated with check (bucket_id = 'branding' and public.is_admin());
drop policy if exists "branding admin update" on storage.objects;
create policy "branding admin update" on storage.objects for update to authenticated using (bucket_id = 'branding' and public.is_admin());
drop policy if exists "branding admin delete" on storage.objects;
create policy "branding admin delete" on storage.objects for delete to authenticated using (bucket_id = 'branding' and public.is_admin());

-- اللوجو: الرفع محتاج صلاحية «قراءة» على ملفات اللوجو كمان (Supabase بيطلبها)
do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'branding read') then
    create policy "branding read" on storage.objects for select to authenticated using (bucket_id = 'branding');
  end if;
end $$;

-- ============================ الصلاحيات ============================
revoke all on function public.vendor_start_trial(integer, text, text, text), public.vendor_extend_trial(integer),
  public.vendor_activate(), public.vendor_suspend() from public, anon, authenticated;
revoke all on function public.get_public_info(), public.pack_size(), public.license_locked(),
  public.save_routes(jsonb, jsonb), public.start_fresh(text, boolean, boolean) from public, anon;
grant execute on function public.get_public_info() to anon, authenticated;
grant execute on function public.pack_size(), public.license_locked(), public.save_routes(jsonb, jsonb),
  public.start_fresh(text, boolean, boolean) to authenticated;

do $$ begin
  alter publication supabase_realtime add table public.license;
exception when duplicate_object then null; end $$;



-- ===================== (07) الحسابات =====================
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



-- ===================== (08) الأصناف والبيع والجرد =====================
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



-- ===================== (09) الكول سنتر =====================
-- =====================================================================
--  تحديث: الكول سنتر (موظف اتصال + سجل المكالمات + إعادة الاتصال + الزيارات المطلوبة + حالة العميل)
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run
--  آمن: مش بيمسح أي بيانات، وينفع يتشغل أكتر من مرة. محتاج 08 يكون اتشغل قبله.
-- =====================================================================

alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('admin', 'rep', 'keeper', 'accountant', 'callcenter'));

create or replace function public.is_callcenter() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'callcenter' and active);
$$;

-- موظف الاتصال بيشوف كل العملاء وأسماء المناديب (من غير فلوس ولا فواتير)
drop policy if exists customers_select on public.customers;
create policy customers_select on public.customers for select to authenticated
  using (public.is_admin() or public.is_accountant() or public.is_callcenter() or (public.is_active_user()
         and (route = any(public.my_routes()) or created_by = auth.uid())));
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_admin() or public.is_accountant() or (public.is_callcenter() and role = 'rep'));

-- ============================ بيانات العميل للاتصال ============================
alter table public.customers
  add column if not exists phone2        text,
  add column if not exists phone3        text,
  add column if not exists shop_type     text,
  add column if not exists area          text,
  add column if not exists status        text check (status in ('active', 'intermittent', 'stopped')),
  add column if not exists status_at     timestamptz;

-- ============================ المكالمات ============================
create table if not exists public.calls (
  id           uuid primary key default gen_random_uuid(),
  created_at   timestamptz not null default now(),
  by_user      uuid references public.profiles(id) on delete set null,
  by_name      text,
  customer_id  uuid not null references public.customers(id) on delete cascade,
  phone        text,
  result       text not null check (result in ('answered', 'no_answer', 'busy', 'closed', 'wrong_number', 'missing_number')),
  buy_status   text check (buy_status in ('active', 'intermittent', 'stopped')),
  needs_visit  boolean not null default false,
  rep_id       uuid references public.profiles(id) on delete set null,
  next_follow  date,
  notes        text,
  fixes        jsonb,                       -- البيانات اللي اتصححت في المكالمة
  visit_status text check (visit_status in ('pending', 'done', 'sold', 'cancelled')),
  visit_at     timestamptz,
  visit_note   text,
  invoice_id   uuid references public.invoices(id) on delete set null
);
create index if not exists calls_customer on public.calls(customer_id, created_at desc);
create index if not exists calls_created on public.calls(created_at desc);
create index if not exists calls_visits on public.calls(rep_id, visit_status);

alter table public.calls enable row level security;
drop policy if exists calls_select on public.calls;
create policy calls_select on public.calls for select to authenticated
  using (public.is_admin() or public.is_callcenter() or public.is_accountant() or (rep_id = auth.uid() and needs_visit));
grant select on public.calls to authenticated;

-- تسجيل مكالمة (+ تصحيح بيانات العميل + طلب زيارة من مندوب)
create or replace function public.log_call(p_customer uuid, p_phone text, p_result text, p_buy_status text default null,
  p_needs_visit boolean default false, p_rep uuid default null, p_next date default null, p_notes text default null, p_fix jsonb default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_prof public.profiles; v_id uuid; v_rep uuid := p_rep; c public.customers;
begin
  select * into v_prof from public.profiles where id = auth.uid() and active and role in ('admin', 'callcenter');
  if not found then raise exception 'غير مسموح'; end if;
  select * into c from public.customers where id = p_customer;
  if not found then raise exception 'العميل غير موجود'; end if;
  if p_result not in ('answered', 'no_answer', 'busy', 'closed', 'wrong_number', 'missing_number') then raise exception 'اختار نتيجة المكالمة'; end if;
  if p_needs_visit and v_rep is null then
    select id into v_rep from public.profiles where role = 'rep' and active and c.route = any(routes) order by created_at limit 1;
  end if;
  if p_needs_visit and v_rep is null then raise exception 'اختار المندوب اللي هيزوره'; end if;
  -- تصحيح البيانات
  if p_fix is not null and jsonb_typeof(p_fix) = 'object' then
    update public.customers set
      shop    = coalesce(nullif(btrim(p_fix->>'shop'), ''), shop),
      address = coalesce(nullif(btrim(p_fix->>'address'), ''), address),
      contact = case when p_fix ? 'contact' then nullif(btrim(p_fix->>'contact'), '') else contact end,
      phone   = case when p_fix ? 'phone' then nullif(btrim(p_fix->>'phone'), '') else phone end,
      phone2  = case when p_fix ? 'phone2' then nullif(btrim(p_fix->>'phone2'), '') else phone2 end,
      phone3  = case when p_fix ? 'phone3' then nullif(btrim(p_fix->>'phone3'), '') else phone3 end,
      shop_type = case when p_fix ? 'shop_type' then nullif(btrim(p_fix->>'shop_type'), '') else shop_type end,
      area    = case when p_fix ? 'area' then nullif(btrim(p_fix->>'area'), '') else area end
    where id = p_customer;
  end if;
  if p_buy_status is not null then
    update public.customers set status = p_buy_status, status_at = now() where id = p_customer;
  end if;
  insert into public.calls (by_user, by_name, customer_id, phone, result, buy_status, needs_visit, rep_id, next_follow, notes, fixes, visit_status)
  values (v_prof.id, v_prof.name, p_customer, nullif(btrim(coalesce(p_phone, '')), ''), p_result, p_buy_status, coalesce(p_needs_visit, false),
          case when p_needs_visit then v_rep else null end, p_next, nullif(btrim(coalesce(p_notes, '')), ''),
          case when p_fix is null or p_fix = '{}'::jsonb then null else p_fix end, case when p_needs_visit then 'pending' else null end)
  returning id into v_id;
  return v_id;
end $$;

-- المندوب بيقفل الزيارة المطلوبة (لو باع بتتقفل لوحدها)
create or replace function public.close_visit(p_call uuid, p_status text, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare r public.calls;
begin
  select * into r from public.calls where id = p_call for update;
  if not found or not r.needs_visit then raise exception 'الزيارة غير موجودة'; end if;
  if not (public.is_admin() or public.is_callcenter() or r.rep_id = auth.uid()) then raise exception 'غير مسموح'; end if;
  if p_status not in ('done', 'cancelled', 'pending') then raise exception 'حالة غير صحيحة'; end if;
  update public.calls set visit_status = p_status, visit_at = case when p_status = 'pending' then null else now() end,
    visit_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_call;
end $$;

create or replace function public.trg_invoice_closes_visit() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.calls set visit_status = 'sold', visit_at = now(), invoice_id = new.id
   where customer_id = new.customer_id and needs_visit and visit_status = 'pending';
  if exists (select 1 from public.customers where id = new.customer_id and status is distinct from 'active') then
    update public.customers set status = 'active', status_at = now() where id = new.customer_id;
  end if;
  return new;
end $$;
drop trigger if exists invoices_close_visit on public.invoices;
create trigger invoices_close_visit after insert on public.invoices for each row execute function public.trg_invoice_closes_visit();

-- نشاط العميل من غير مبالغ (لموظف الاتصال): آخر فاتورة وعدد الفواتير
create or replace function public.customer_activity()
returns table (customer_id uuid, last_invoice timestamptz, n30 integer, n90 integer)
language sql stable security definer set search_path = public as $$
  select i.customer_id, max(i.created_at),
         count(*) filter (where i.created_at > now() - interval '30 days')::int,
         count(*) filter (where i.created_at > now() - interval '90 days')::int
    from public.invoices i
   where i.customer_id is not null and (public.is_admin() or public.is_callcenter() or public.is_accountant())
   group by i.customer_id;
$$;

-- المستخدمين: إضافة دور موظف الاتصال
create or replace function public.admin_create_user(p_username text, p_password text, p_name text,
  p_phone text, p_target numeric, p_commission numeric, p_routes text[], p_active boolean,
  p_role text default 'rep', p_warehouse uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_user text := lower(btrim(p_username));
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if coalesce(p_role, 'rep') not in ('rep', 'keeper', 'accountant', 'callcenter') then raise exception 'نوع الموظف غير صحيح'; end if;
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
  if p_role is not null and p_role not in ('rep', 'keeper', 'accountant', 'callcenter', 'admin') then raise exception 'نوع الموظف غير صحيح'; end if;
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

drop trigger if exists maintenance_guard on public.calls;
create trigger maintenance_guard before insert on public.calls for each row execute function public.block_in_maintenance();

revoke all on function public.is_callcenter(), public.log_call(uuid, text, text, text, boolean, uuid, date, text, jsonb),
  public.close_visit(uuid, text, text), public.customer_activity() from public, anon;
grant execute on function public.is_callcenter(), public.log_call(uuid, text, text, text, boolean, uuid, date, text, jsonb),
  public.close_visit(uuid, text, text), public.customer_activity() to authenticated;

do $$ begin
  alter publication supabase_realtime add table public.calls;
exception when duplicate_object then null; when undefined_object then null; end $$;

-- ===================== (10) الخزنة والمرتبات والفروع =====================
-- =====================================================================
--  تحديث: الخزنة والمصروفات • فودافون كاش وإنستاباي • الموظفين والسلف والمرتبات • الفروع
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run
--  آمن: مش بيمسح أي بيانات، وينفع يتشغل أكتر من مرة. محتاج 07 و 08 و 09 يكونوا اتشغلوا قبله.
-- =====================================================================

-- ============================ الفروع ============================
create table if not exists public.branches (
  id         uuid primary key default gen_random_uuid(),
  name       text not null unique,
  active     boolean not null default true,
  sort       int not null default 0,
  created_at timestamptz not null default now()
);
insert into public.branches (name) select 'الفرع الرئيسي' where not exists (select 1 from public.branches);

create or replace function public.main_branch() returns uuid
language sql stable security definer set search_path = public as $$
  select id from public.branches order by active desc, sort, created_at limit 1;
$$;

alter table public.profiles   add column if not exists branch_id uuid references public.branches(id) on delete set null;
alter table public.warehouses add column if not exists branch_id uuid references public.branches(id) on delete set null;
alter table public.accounts   add column if not exists branch_id uuid references public.branches(id) on delete set null;
alter table public.journal_entries add column if not exists branch_id uuid references public.branches(id) on delete set null;
create index if not exists journal_entries_branch on public.journal_entries(branch_id);
create or replace function public.my_branch() returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select branch_id from public.profiles where id = auth.uid()), public.main_branch());
$$;

update public.profiles   set branch_id = public.main_branch() where branch_id is null and role <> 'admin';
update public.warehouses set branch_id = public.main_branch() where branch_id is null;
update public.accounts   set branch_id = public.main_branch() where branch_id is null and kind is not null;

-- أي موظف أو مخزن أو خزنة جديدة بتروح للفرع الرئيسي لو مختارتلهاش فرع
create or replace function public.trg_default_branch() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.branch_id is null then
    if tg_table_name = 'profiles' then
      if (to_jsonb(new)->>'role') = 'admin' then return new; end if;
    elsif tg_table_name = 'accounts' then
      if (to_jsonb(new)->>'kind') is null then return new; end if;
    end if;
    new.branch_id := public.main_branch();
  end if;
  return new;
end $$;
drop trigger if exists default_branch on public.profiles;
create trigger default_branch before insert on public.profiles for each row execute function public.trg_default_branch();
drop trigger if exists default_branch on public.warehouses;
create trigger default_branch before insert on public.warehouses for each row execute function public.trg_default_branch();
drop trigger if exists default_branch on public.accounts;
create trigger default_branch before insert or update of kind on public.accounts for each row execute function public.trg_default_branch();

-- كل قيد بيتسجل على فرع: الفاتورة والتحصيل والتوريد على فرع المندوب، والباقي على فرع اللي سجّله
create or replace function public.trg_entry_branch() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_rep uuid;
begin
  if new.branch_id is not null then return new; end if;
  if new.source = 'invoice' then select rep_id into v_rep from public.invoices where id = new.source_id;
  elsif new.source = 'payment' then select rep_id into v_rep from public.customer_payments where id = new.source_id;
  elsif new.source = 'handover' then select rep_id into v_rep from public.cash_handovers where id = new.source_id;
  elsif new.source = 'reversal' and new.reverses is not null then
    select branch_id into new.branch_id from public.journal_entries where id = new.reverses;
    if new.branch_id is not null then return new; end if;
  end if;
  if v_rep is not null then select branch_id into new.branch_id from public.profiles where id = v_rep; end if;
  if new.branch_id is null then new.branch_id := public.my_branch(); end if;
  return new;
end $$;
drop trigger if exists entry_branch on public.journal_entries;
create trigger entry_branch before insert on public.journal_entries for each row execute function public.trg_entry_branch();

-- القيود القديمة: على فرع المندوب لو ليها مندوب، وإلا الفرع الرئيسي
update public.journal_entries e set branch_id = coalesce(
  (select p.branch_id from public.invoices i join public.profiles p on p.id = i.rep_id where e.source = 'invoice' and i.id = e.source_id),
  (select p.branch_id from public.customer_payments x join public.profiles p on p.id = x.rep_id where e.source = 'payment' and x.id = e.source_id),
  (select p.branch_id from public.cash_handovers x join public.profiles p on p.id = x.rep_id where e.source = 'handover' and x.id = e.source_id),
  public.main_branch())
 where e.branch_id is null;

-- ============================ توسيع الحسابات ============================
alter table public.accounts drop constraint if exists accounts_kind_check;
alter table public.accounts add constraint accounts_kind_check check (kind in ('cash', 'bank', 'wallet'));
alter table public.accounts drop constraint if exists accounts_party_check;
alter table public.accounts add constraint accounts_party_check check (party in ('customer', 'supplier', 'rep', 'employee'));
alter table public.journal_lines drop constraint if exists journal_lines_party_type_check;
alter table public.journal_lines add constraint journal_lines_party_type_check check (party_type in ('customer', 'supplier', 'rep', 'employee'));
alter table public.journal_entries drop constraint if exists journal_entries_source_check;
alter table public.journal_entries add constraint journal_entries_source_check check (source in (
  'manual', 'invoice', 'payment', 'handover', 'purchase', 'stock', 'opening', 'receipt', 'disbursement', 'bill', 'adjust', 'reversal',
  'treasury', 'transfer', 'advance', 'payroll'));

-- كود جديد تحت مجموعة (أكبر كود + 1)
create or replace function public.next_account_code(p_parent uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare v_pcode text; v_max bigint;
begin
  select code into v_pcode from public.accounts where id = p_parent;
  select max(code::bigint) into v_max from public.accounts where parent_id = p_parent and code ~ '^[0-9]+$';
  if v_max is null then return v_pcode || '01'; end if;
  loop
    v_max := v_max + 1;
    exit when not exists (select 1 from public.accounts where code = v_max::text);
  end loop;
  return v_max::text;
end $$;

-- حسابات جديدة: فودافون كاش، إنستاباي، سلف العاملين، المرتبات، إيرادات أخرى، مصروفات إدارية وبيع، عمولات تحويل
do $$
declare g_cur uuid; g_exp uuid; g_rev uuid; v uuid;
begin
  select parent_id into g_cur from public.accounts where sys = 'cash_main';
  select parent_id into g_exp from public.accounts where sys = 'comm_exp';
  select parent_id into g_rev from public.accounts where sys = 'sales';
  if not exists (select 1 from public.accounts where sys = 'vodafone') then
    insert into public.accounts (code, name, type, parent_id, kind, sys) values (public.next_account_code(g_cur), 'فودافون كاش', 'asset', g_cur, 'wallet', 'vodafone');
  end if;
  if not exists (select 1 from public.accounts where sys = 'instapay') then
    insert into public.accounts (code, name, type, parent_id, kind, sys) values (public.next_account_code(g_cur), 'إنستاباي', 'asset', g_cur, 'wallet', 'instapay');
  end if;
  if not exists (select 1 from public.accounts where sys = 'emp_adv') then
    insert into public.accounts (code, name, type, parent_id, party, sys) values (public.next_account_code(g_cur), 'سلف العاملين', 'asset', g_cur, 'employee', 'emp_adv');
  end if;
  if not exists (select 1 from public.accounts where sys = 'salaries') then
    select id into v from public.accounts where code = '6102' and sys is null and not is_group and type = 'expense';
    if v is not null then update public.accounts set sys = 'salaries' where id = v;
    else insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_exp), 'مرتبات وأجور', 'expense', g_exp, 'salaries'); end if;
  end if;
  if not exists (select 1 from public.accounts where sys = 'other_income') then
    select id into v from public.accounts where code = '4102' and sys is null and not is_group and type = 'revenue';
    if v is not null then update public.accounts set sys = 'other_income' where id = v;
    else insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_rev), 'إيرادات أخرى', 'revenue', g_rev, 'other_income'); end if;
  end if;
  if not exists (select 1 from public.accounts where sys = 'admin_exp') then
    insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_exp), 'مصروفات إدارية', 'expense', g_exp, 'admin_exp');
  end if;
  if not exists (select 1 from public.accounts where sys = 'selling_exp') then
    insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_exp), 'مصروفات بيع وتسويق', 'expense', g_exp, 'selling_exp');
  end if;
  if not exists (select 1 from public.accounts where sys = 'transfer_fee') then
    insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_exp), 'عمولات تحويل وبنوك', 'expense', g_exp, 'transfer_fee');
  end if;
end $$;

-- ============================ أبواب الخزنة (بنود الصرف والإيراد) ============================
create table if not exists public.cash_categories (
  id         uuid primary key default gen_random_uuid(),
  kind       text not null check (kind in ('in', 'out')),
  grp        text not null,
  name       text not null,
  account_id uuid not null references public.accounts(id) on delete restrict,
  needs_rep  boolean not null default false,      -- مصروفات العربيات: تختار العربية (المندوب)
  sort       int not null default 0,
  active     boolean not null default true,
  created_at timestamptz not null default now(),
  unique (kind, grp, name)
);

do $$
declare a_car uuid; a_rent uuid; a_util uuid; a_admin uuid; a_sell uuid; a_misc uuid; a_draw uuid; a_oi uuid; r record; i int := 0;
begin
  if exists (select 1 from public.cash_categories) then return; end if;
  select id into a_admin from public.accounts where sys = 'admin_exp';
  select id into a_sell from public.accounts where sys = 'selling_exp';
  select id into a_draw from public.accounts where sys = 'drawings';
  select id into a_oi from public.accounts where sys = 'other_income';
  select id into a_misc from public.accounts where code = '6108' and not is_group and type = 'expense';
  a_misc := coalesce(a_misc, a_admin);
  select id into a_car from public.accounts where code = '6103' and not is_group and type = 'expense';
  select id into a_rent from public.accounts where code = '6104' and not is_group and type = 'expense';
  select id into a_util from public.accounts where code = '6105' and not is_group and type = 'expense';
  a_car := coalesce(a_car, a_misc); a_rent := coalesce(a_rent, a_admin); a_util := coalesce(a_util, a_admin);
  for r in select * from (values
    ('out', 'مصروفات سيارات', 'بنزين', a_car, true), ('out', 'مصروفات سيارات', 'زيت', a_car, true),
    ('out', 'مصروفات سيارات', 'صيانة', a_car, true), ('out', 'مصروفات سيارات', 'كاوتش', a_car, true),
    ('out', 'مصروفات سيارات', 'غسيل', a_car, true), ('out', 'مصروفات سيارات', 'مرور ورخص', a_car, true),
    ('out', 'إيجارات', 'المكتب', a_rent, false), ('out', 'إيجارات', 'الجراج', a_rent, false),
    ('out', 'مرافق', 'كهرباء', a_util, false), ('out', 'مرافق', 'مياه', a_util, false), ('out', 'مرافق', 'تليفونات وإنترنت', a_util, false),
    ('out', 'مصروفات إدارية', 'صيانة', a_admin, false), ('out', 'مصروفات إدارية', 'أثاث ومعدات مكتب', a_admin, false),
    ('out', 'مصروفات إدارية', 'أدوات مكتبية', a_admin, false),
    ('out', 'مصروفات بيع', 'نثريات', a_sell, false), ('out', 'مصروفات بيع', 'ضيافة', a_sell, false),
    ('out', 'مصروفات بيع', 'سمسرة', a_sell, false), ('out', 'مصروفات بيع', 'هدايا', a_sell, false),
    ('out', 'مصروفات بيع', 'تبرعات', a_sell, false), ('out', 'مصروفات بيع', 'دعاية وإعلان', a_sell, false),
    ('out', 'مسحوبات', 'مسحوبات شخصية', a_draw, false),
    ('in', 'إيرادات', 'إيرادات أخرى', a_oi, false), ('in', 'تمويل', 'إيداع من المالك', a_draw, false),
    ('in', 'تمويل', 'رصيد أول المدة', (select id from public.accounts where sys = 'opening'), false)
  ) as t(kind, grp, name, acc, needs_rep) loop
    i := i + 1;
    insert into public.cash_categories (kind, grp, name, account_id, needs_rep, sort) values (r.kind, r.grp, r.name, r.acc, r.needs_rep, i);
  end loop;
end $$;

insert into public.cash_categories (kind, grp, name, account_id, sort)
  select 'in', 'تمويل', 'رصيد أول المدة', (select id from public.accounts where sys = 'opening'), 0
   where not exists (select 1 from public.cash_categories where kind = 'in' and name = 'رصيد أول المدة');

-- ============================ حركات الخزنة ============================
create sequence if not exists public.treasury_no_seq start 1;
create table if not exists public.treasury_tx (
  id          uuid primary key default gen_random_uuid(),
  no          bigint not null unique default nextval('public.treasury_no_seq'),
  date        date not null default public.cairo_today(),
  kind        text not null check (kind in ('in', 'out', 'transfer')),
  box_id      uuid not null references public.accounts(id) on delete restrict,
  box_to      uuid references public.accounts(id) on delete restrict,
  category_id uuid references public.cash_categories(id) on delete restrict,
  account_id  uuid references public.accounts(id) on delete restrict,
  amount      numeric(14,2) not null check (amount > 0),
  fee         numeric(14,2) not null default 0 check (fee >= 0),
  payee       text,
  note        text,
  rep_id      uuid references public.profiles(id) on delete set null,
  branch_id   uuid references public.branches(id) on delete set null,
  entry_id    uuid references public.journal_entries(id) on delete set null,
  voided      boolean not null default false,
  void_reason text,
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now()
);
create index if not exists treasury_tx_date on public.treasury_tx(date);

create or replace function public.box_branch(p_box uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select branch_id from public.accounts where id = p_box), public.main_branch());
$$;
create or replace function public.check_box(p_box uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from public.accounts where id = p_box and kind is not null and active and not is_group) then
    raise exception 'اختار الخزنة'; end if;
end $$;

-- رصيد الخزنة، والخزنة النقدية أو المحفظة مينفعش تصرف منها أكتر من اللي فيها (البنك عادي)
create or replace function public.box_balance(p_box uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(debit - credit), 0)::numeric from public.journal_lines where account_id = p_box;
$$;
create or replace function public.check_funds(p_box uuid, p_amount numeric) returns void
language plpgsql stable security definer set search_path = public as $$
declare v_bal numeric;
begin
  if (select kind from public.accounts where id = p_box) = 'bank' then return; end if;
  v_bal := public.box_balance(p_box);
  if p_amount > v_bal + 0.004 then
    raise exception 'رصيد «%» مش كفاية: فيها % بس. لو الخزنة ليها رصيد قديم سجّله الأول «رصيد أول المدة»',
      (select name from public.accounts where id = p_box), round(v_bal, 2);
  end if;
end $$;

-- وارد / منصرف على باب من أبواب الخزنة
create or replace function public.record_cash(p_kind text, p_date date, p_box uuid, p_category uuid, p_amount numeric,
  p_payee text default null, p_note text default null, p_rep uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare c public.cash_categories; v_amt numeric := round(coalesce(p_amount, 0), 2); v_id uuid; v_e uuid; v_memo text; v_b uuid;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if p_kind not in ('in', 'out') then raise exception 'نوع الحركة غير صحيح'; end if;
  if v_amt <= 0 then raise exception 'اكتب مبلغ صحيح'; end if;
  perform public.check_box(p_box);
  select * into c from public.cash_categories where id = p_category;
  if c.id is null or not c.active or c.kind <> p_kind then raise exception 'اختار البند'; end if;
  if exists (select 1 from public.accounts where id = c.account_id and party is not null) then
    raise exception 'البند ده محتاج طرف (عميل/مورد). استعمل سندات القبض والصرف'; end if;
  if c.needs_rep and p_rep is null then raise exception 'اختار العربية (المندوب)'; end if;
  if p_kind = 'out' then perform public.check_funds(p_box, v_amt); end if;
  v_b := public.box_branch(p_box);
  v_memo := c.grp || ' — ' || c.name || coalesce(' • ' || nullif(btrim(p_payee), ''), '') || coalesce(' • ' || nullif(btrim(p_note), ''), '');
  insert into public.treasury_tx (date, kind, box_id, category_id, account_id, amount, payee, note, rep_id, branch_id, created_by)
  values (coalesce(p_date, public.cairo_today()), p_kind, p_box, c.id, c.account_id, v_amt, nullif(btrim(coalesce(p_payee, '')), ''),
          nullif(btrim(coalesce(p_note, '')), ''), p_rep, v_b, auth.uid())
  returning id into v_id;
  if p_kind = 'out' then
    v_e := public.post_entry(p_date, v_memo, 'treasury', v_id, jsonb_build_array(
      jsonb_build_object('acc', c.account_id, 'dr', v_amt), jsonb_build_object('acc', p_box, 'cr', v_amt)));
  else
    v_e := public.post_entry(p_date, v_memo, 'treasury', v_id, jsonb_build_array(
      jsonb_build_object('acc', p_box, 'dr', v_amt), jsonb_build_object('acc', c.account_id, 'cr', v_amt)));
  end if;
  update public.journal_entries set branch_id = v_b where id = v_e;
  update public.treasury_tx set entry_id = v_e where id = v_id;
  return v_id;
end $$;

-- تحويل بين خزنتين (مثلاً من فودافون كاش للخزنة، أو تسليم نقدية الفرع للإدارة) ومعاه عمولة التحويل لو فيه
create or replace function public.transfer_cash(p_date date, p_from uuid, p_to uuid, p_amount numeric, p_fee numeric default 0, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_amt numeric := round(coalesce(p_amount, 0), 2); v_fee numeric := round(coalesce(p_fee, 0), 2); v_id uuid; v_e uuid; v_memo text;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  perform public.check_box(p_from); perform public.check_box(p_to);
  if p_from = p_to then raise exception 'اختار خزنتين مختلفين'; end if;
  if v_amt <= 0 then raise exception 'اكتب مبلغ صحيح'; end if;
  if v_fee < 0 then raise exception 'العمولة غلط'; end if;
  perform public.check_funds(p_from, v_amt + v_fee);
  v_memo := 'تحويل من ' || (select name from public.accounts where id = p_from) || ' إلى ' || (select name from public.accounts where id = p_to)
            || coalesce(' • ' || nullif(btrim(p_note), ''), '');
  insert into public.treasury_tx (date, kind, box_id, box_to, amount, fee, note, branch_id, created_by)
  values (coalesce(p_date, public.cairo_today()), 'transfer', p_from, p_to, v_amt, v_fee, nullif(btrim(coalesce(p_note, '')), ''), public.box_branch(p_from), auth.uid())
  returning id into v_id;
  v_e := public.post_entry(p_date, v_memo, 'transfer', v_id, jsonb_build_array(
    jsonb_build_object('acc', p_to, 'dr', v_amt),
    jsonb_build_object('sys', 'transfer_fee', 'dr', v_fee),
    jsonb_build_object('acc', p_from, 'cr', v_amt + v_fee)));
  update public.journal_entries set branch_id = public.box_branch(p_from) where id = v_e;
  update public.treasury_tx set entry_id = v_e where id = v_id;
  return v_id;
end $$;

create or replace function public.void_cash(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare t public.treasury_tx; v_lock date;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'اكتب سبب الإلغاء'; end if;
  select * into t from public.treasury_tx where id = p_id for update;
  if t.id is null or t.voided then raise exception 'الحركة مش موجودة أو اتلغت قبل كده'; end if;
  select books_locked_until into v_lock from public.app_settings where id = 1;
  if v_lock is not null and t.date <= v_lock then raise exception 'الدفاتر مقفولة لحد %', to_char(v_lock, 'YYYY-MM-DD'); end if;
  if t.entry_id is not null then perform public.reverse_entry(t.entry_id, 'إلغاء حركة خزنة #' || t.no || ' — ' || btrim(p_reason)); end if;
  update public.treasury_tx set voided = true, void_reason = btrim(p_reason) where id = p_id;
end $$;

-- خزنة جديدة (نقدي / بنك / محفظة) على فرع
create or replace function public.add_box(p_name text, p_kind text, p_branch uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare g uuid; v uuid;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_name, '')), '') is null then raise exception 'اكتب اسم الخزنة'; end if;
  if p_kind not in ('cash', 'bank', 'wallet') then raise exception 'اختار نوع الخزنة'; end if;
  select parent_id into g from public.accounts where sys = 'cash_main';
  insert into public.accounts (code, name, type, parent_id, kind, branch_id)
  values (public.next_account_code(g), btrim(p_name), 'asset', g, p_kind, coalesce(p_branch, public.main_branch()))
  returning id into v;
  return v;
end $$;

-- ============================ الموظفين والسلف والمرتبات ============================
create table if not exists public.employees (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  job        text,
  phone      text,
  branch_id  uuid references public.branches(id) on delete set null,
  profile_id uuid unique references public.profiles(id) on delete set null,
  salary     numeric(12,2) not null default 0 check (salary >= 0),
  active     boolean not null default true,
  notes      text,
  created_at timestamptz not null default now()
);

-- كل حساب موظف (مندوب / مخزن / محاسب / اتصال) ليه سجل موظف تلقائي
create or replace function public.trg_profile_employee() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role = 'admin' then return new; end if;
  if tg_op = 'INSERT' then
    insert into public.employees (name, job, phone, branch_id, profile_id)
    values (new.name, case new.role when 'rep' then 'مندوب مبيعات' when 'keeper' then 'مسؤول مخزن' when 'accountant' then 'محاسب' when 'callcenter' then 'موظف اتصال' end,
            new.phone, new.branch_id, new.id)
    on conflict (profile_id) do nothing;
  else
    update public.employees set name = new.name, phone = coalesce(new.phone, phone),
           branch_id = coalesce(new.branch_id, branch_id), active = new.active
     where profile_id = new.id;
  end if;
  return new;
end $$;
drop trigger if exists profile_employee on public.profiles;
create trigger profile_employee after insert or update of name, phone, branch_id, active on public.profiles for each row execute function public.trg_profile_employee();
insert into public.employees (name, job, phone, branch_id, profile_id, active)
  select p.name, case p.role when 'rep' then 'مندوب مبيعات' when 'keeper' then 'مسؤول مخزن' when 'accountant' then 'محاسب' when 'callcenter' then 'موظف اتصال' end,
         p.phone, p.branch_id, p.id, p.active
    from public.profiles p where p.role <> 'admin' and not exists (select 1 from public.employees e where e.profile_id = p.id);

create sequence if not exists public.advance_no_seq start 1;
create table if not exists public.emp_advances (
  id          uuid primary key default gen_random_uuid(),
  no          bigint not null unique default nextval('public.advance_no_seq'),
  date        date not null default public.cairo_today(),
  employee_id uuid not null references public.employees(id) on delete restrict,
  amount      numeric(12,2) not null check (amount > 0),
  kind        text not null check (kind in ('cash', 'vodafone', 'in_kind', 'shortage', 'other')),
  box_id      uuid references public.accounts(id) on delete restrict,   -- فاضي = من عهدة المندوب
  entry_id    uuid references public.journal_entries(id) on delete set null,
  note        text,
  voided      boolean not null default false,
  void_reason text,
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now()
);

create table if not exists public.payroll (
  id          uuid primary key default gen_random_uuid(),
  month       date not null,                     -- أول يوم في الشهر
  date        date not null default public.cairo_today(),
  employee_id uuid not null references public.employees(id) on delete restrict,
  gross       numeric(12,2) not null default 0,
  bonus       numeric(12,2) not null default 0,
  commission  numeric(12,2) not null default 0,
  adv_deduct  numeric(12,2) not null default 0,
  penalty     numeric(12,2) not null default 0,
  net         numeric(12,2) not null default 0,
  box_id      uuid references public.accounts(id) on delete restrict,
  entry_id    uuid references public.journal_entries(id) on delete set null,
  note        text,
  voided      boolean not null default false,
  void_reason text,
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now()
);
create unique index if not exists payroll_one_per_month on public.payroll(employee_id, month) where not voided;

create or replace function public.save_employee(p_id uuid, p_name text, p_job text, p_phone text, p_branch uuid,
  p_salary numeric, p_active boolean, p_notes text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; v_prof uuid;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_name, '')), '') is null then raise exception 'اكتب اسم الموظف'; end if;
  if coalesce(p_salary, 0) < 0 then raise exception 'المرتب غلط'; end if;
  if v is null then
    insert into public.employees (name, job, phone, branch_id, salary, active, notes)
    values (btrim(p_name), nullif(btrim(coalesce(p_job, '')), ''), nullif(btrim(coalesce(p_phone, '')), ''), coalesce(p_branch, public.main_branch()),
            coalesce(p_salary, 0), coalesce(p_active, true), nullif(btrim(coalesce(p_notes, '')), ''))
    returning id into v;
  else
    select profile_id into v_prof from public.employees where id = v;
    update public.employees set
      name = case when v_prof is null then btrim(p_name) else name end,   -- اسم صاحب الحساب بيتغير من شاشة الموظفين
      job = nullif(btrim(coalesce(p_job, '')), ''), phone = nullif(btrim(coalesce(p_phone, '')), ''),
      branch_id = coalesce(p_branch, branch_id), salary = coalesce(p_salary, 0),
      active = case when v_prof is null then coalesce(p_active, true) else active end,
      notes = nullif(btrim(coalesce(p_notes, '')), '')
     where id = v;
    if not found then raise exception 'الموظف غير موجود'; end if;
    if v_prof is not null and p_branch is not null and public.is_admin() then update public.profiles set branch_id = p_branch where id = v_prof; end if;
  end if;
  return v;
end $$;

create or replace function public.employee_adv_balance(p_emp uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(debit - credit), 0)::numeric from public.journal_lines where account_id = public.acc_id('emp_adv') and party_id = p_emp;
$$;

-- سلفة: من خزنة (نقدي / فودافون) أو من عهدة المندوب (سلفة عينية أو تسوية عجز)
create or replace function public.give_advance(p_emp uuid, p_amount numeric, p_kind text, p_box uuid, p_date date default null, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare e public.employees; v_amt numeric := round(coalesce(p_amount, 0), 2); v_id uuid; v_e uuid; v_memo text; v_role text;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  select * into e from public.employees where id = p_emp;
  if e.id is null then raise exception 'اختار الموظف'; end if;
  if v_amt <= 0 then raise exception 'اكتب مبلغ صحيح'; end if;
  if p_kind not in ('cash', 'vodafone', 'in_kind', 'shortage', 'other') then raise exception 'نوع السلفة غير صحيح'; end if;
  if p_box is not null then perform public.check_box(p_box); perform public.check_funds(p_box, v_amt);
  else
    select role into v_role from public.profiles where id = e.profile_id;
    if v_role is distinct from 'rep' then raise exception 'اختار الخزنة اللي هتصرف منها'; end if;
    if v_amt > public.rep_custody(e.profile_id) + 0.004 then raise exception 'عهدة المندوب فيها % بس', public.rep_custody(e.profile_id); end if;
  end if;
  v_memo := (case p_kind when 'cash' then 'سلفة نقدية' when 'vodafone' then 'سلفة فودافون كاش' when 'in_kind' then 'سلفة عينية'
                         when 'shortage' then 'تسوية عجز' else 'سلفة' end) || ' — ' || e.name || coalesce(' • ' || nullif(btrim(p_note), ''), '');
  insert into public.emp_advances (date, employee_id, amount, kind, box_id, note, created_by)
  values (coalesce(p_date, public.cairo_today()), e.id, v_amt, p_kind, p_box, nullif(btrim(coalesce(p_note, '')), ''), auth.uid())
  returning id into v_id;
  v_e := public.post_entry(p_date, v_memo, 'advance', v_id, jsonb_build_array(
    jsonb_build_object('sys', 'emp_adv', 'dr', v_amt, 'party', e.id),
    case when p_box is not null then jsonb_build_object('acc', p_box, 'cr', v_amt)
         else jsonb_build_object('sys', 'rep_custody', 'cr', v_amt, 'party', e.profile_id) end));
  update public.journal_entries set branch_id = coalesce(e.branch_id, public.main_branch()) where id = v_e;
  update public.emp_advances set entry_id = v_e where id = v_id;
  return v_id;
end $$;

create or replace function public.void_advance(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare a public.emp_advances;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'اكتب سبب الإلغاء'; end if;
  select * into a from public.emp_advances where id = p_id for update;
  if a.id is null or a.voided then raise exception 'السلفة مش موجودة أو اتلغت قبل كده'; end if;
  if a.entry_id is not null then perform public.reverse_entry(a.entry_id, 'إلغاء سلفة #' || a.no || ' — ' || btrim(p_reason)); end if;
  update public.emp_advances set voided = true, void_reason = btrim(p_reason) where id = p_id;
end $$;

-- صرف مرتب شهر: المرتب + مكافأة + عمولة المندوب − خصم السلف − جزاءات = الصافي اللي بيتصرف من الخزنة
create or replace function public.pay_salary(p_emp uuid, p_month date, p_gross numeric, p_bonus numeric, p_commission numeric,
  p_adv_deduct numeric, p_penalty numeric, p_box uuid, p_date date default null, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare e public.employees; g numeric := round(coalesce(p_gross, 0), 2); b numeric := round(coalesce(p_bonus, 0), 2);
  cm numeric := round(coalesce(p_commission, 0), 2); ad numeric := round(coalesce(p_adv_deduct, 0), 2); pn numeric := round(coalesce(p_penalty, 0), 2);
  v_net numeric; v_m date := date_trunc('month', coalesce(p_month, public.cairo_today()))::date; v_id uuid; v_e uuid; v_due numeric;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  select * into e from public.employees where id = p_emp;
  if e.id is null then raise exception 'اختار الموظف'; end if;
  if least(g, b, cm, ad, pn) < 0 then raise exception 'مينفعش أرقام بالسالب'; end if;
  if exists (select 1 from public.payroll where employee_id = e.id and month = v_m and not voided) then
    raise exception 'مرتب % لشهر % اتصرف قبل كده', e.name, to_char(v_m, 'YYYY-MM'); end if;
  if ad > public.employee_adv_balance(e.id) + 0.004 then raise exception 'خصم السلف أكبر من السلف اللي عليه (%)', public.employee_adv_balance(e.id); end if;
  if cm > 0 then
    if e.profile_id is null then raise exception 'الموظف ده مش مندوب وملوش عمولة'; end if;
    select coalesce(sum(credit - debit), 0) into v_due from public.journal_lines where account_id = public.acc_id('comm_payable') and party_id = e.profile_id;
    if cm > v_due + 0.004 then raise exception 'العمولة أكبر من المستحق له (%)', v_due; end if;
  end if;
  v_net := g + b + cm - ad - pn;
  if v_net < 0 then raise exception 'الصافي بالسالب: قلّل خصم السلف أو الجزاءات'; end if;
  if g + b + cm = 0 then raise exception 'اكتب المرتب'; end if;
  if v_net > 0 then perform public.check_box(p_box); perform public.check_funds(p_box, v_net); end if;
  insert into public.payroll (month, date, employee_id, gross, bonus, commission, adv_deduct, penalty, net, box_id, note, created_by)
  values (v_m, coalesce(p_date, public.cairo_today()), e.id, g, b, cm, ad, pn, v_net, case when v_net > 0 then p_box end,
          nullif(btrim(coalesce(p_note, '')), ''), auth.uid())
  returning id into v_id;
  v_e := public.post_entry(p_date, 'مرتب ' || to_char(v_m, 'YYYY-MM') || ' — ' || e.name, 'payroll', v_id, jsonb_build_array(
    jsonb_build_object('sys', 'salaries', 'dr', g + b),
    jsonb_build_object('sys', 'comm_payable', 'dr', cm, 'party', e.profile_id),
    jsonb_build_object('sys', 'emp_adv', 'cr', ad, 'party', e.id),
    jsonb_build_object('sys', 'other_income', 'cr', pn, 'memo', 'جزاءات'),
    case when v_net > 0 then jsonb_build_object('acc', p_box, 'cr', v_net) else jsonb_build_object('sys', 'salaries', 'cr', 0) end));
  update public.journal_entries set branch_id = coalesce(e.branch_id, public.main_branch()) where id = v_e;
  update public.payroll set entry_id = v_e where id = v_id;
  return v_id;
end $$;

create or replace function public.void_salary(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare s public.payroll;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'اكتب سبب الإلغاء'; end if;
  select * into s from public.payroll where id = p_id for update;
  if s.id is null or s.voided then raise exception 'المرتب مش موجود أو اتلغى قبل كده'; end if;
  if s.entry_id is not null then perform public.reverse_entry(s.entry_id, 'إلغاء مرتب ' || to_char(s.month, 'YYYY-MM') || ' — ' || btrim(p_reason)); end if;
  update public.payroll set voided = true, void_reason = btrim(p_reason) where id = p_id;
end $$;

-- أرصدة الموظفين: السلف اللي عليهم + العمولة المستحقة للمناديب
create or replace function public.employee_balances()
returns table (employee_id uuid, advances numeric, commission_due numeric)
language sql stable security definer set search_path = public as $$
  select e.id, public.employee_adv_balance(e.id),
         case when e.profile_id is null then 0 else coalesce((select sum(l.credit - l.debit) from public.journal_lines l
           where l.account_id = public.acc_id('comm_payable') and l.party_id = e.profile_id), 0) end::numeric
    from public.employees e
   where public.can_account() or e.profile_id = auth.uid();
$$;

-- ============================ الفروع: إدارة وتقارير ============================
create or replace function public.save_branch(p_id uuid, p_name text, p_active boolean default true)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := p_id;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_name, '')), '') is null then raise exception 'اكتب اسم الفرع'; end if;
  if exists (select 1 from public.branches where name = btrim(p_name) and id is distinct from p_id) then raise exception 'في فرع بنفس الاسم'; end if;
  if v is null then
    insert into public.branches (name, sort) values (btrim(p_name), coalesce((select max(sort) + 1 from public.branches), 0)) returning id into v;
  else
    if not coalesce(p_active, true) and v = public.main_branch() and (select count(*) from public.branches where active) = 1 then
      raise exception 'لازم يفضل فرع واحد شغال على الأقل'; end if;
    update public.branches set name = btrim(p_name), active = coalesce(p_active, true) where id = v;
  end if;
  return v;
end $$;

-- نقل موظف / مخزن / خزنة لفرع
create or replace function public.set_branch(p_kind text, p_id uuid, p_branch uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if not exists (select 1 from public.branches where id = p_branch) then raise exception 'اختار الفرع'; end if;
  if p_kind = 'user' then update public.profiles set branch_id = p_branch where id = p_id and role <> 'admin';
  elsif p_kind = 'warehouse' then update public.warehouses set branch_id = p_branch where id = p_id;
  elsif p_kind = 'box' then update public.accounts set branch_id = p_branch where id = p_id and kind is not null;
  elsif p_kind = 'employee' then
    update public.employees set branch_id = p_branch where id = p_id;
    update public.profiles set branch_id = p_branch where id = (select profile_id from public.employees where id = p_id);
  else raise exception 'نوع غير صحيح'; end if;
end $$;

-- أرصدة الحسابات لفرع واحد (لقائمة الدخل بتاعة الفرع)
create or replace function public.branch_account_balances(p_from date, p_to date, p_branch uuid)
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
   where e.date <= p_to and e.branch_id = p_branch
   group by l.account_id;
end $$;

-- ملخص كل فرع: مبيعات وتحصيل ومصروفات وصافي ونقدية
create or replace function public.branch_summary(p_from date, p_to date)
returns table (branch_id uuid, sales numeric, collected numeric, cogs numeric, expenses numeric, other_income numeric, cash numeric, invoices bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  return query
  select b.id,
    coalesce((select sum(l.credit - l.debit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              where e.branch_id = b.id and e.date between p_from and p_to and l.account_id in (select id from public.accounts where sys in ('sales', 'sales_disc'))), 0)::numeric,
    coalesce((select sum(x.amount) from public.customer_payments x join public.profiles p on p.id = x.rep_id
              where p.branch_id = b.id and not x.voided and x.date between p_from and p_to), 0)::numeric,
    coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              where e.branch_id = b.id and e.date between p_from and p_to and l.account_id = public.acc_id('cogs')), 0)::numeric,
    coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              join public.accounts a on a.id = l.account_id
              where e.branch_id = b.id and e.date between p_from and p_to and a.type = 'expense' and a.sys is distinct from 'cogs'), 0)::numeric,
    coalesce((select sum(l.credit - l.debit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              join public.accounts a on a.id = l.account_id
              where e.branch_id = b.id and e.date between p_from and p_to and a.type = 'revenue' and a.sys is distinct from 'sales' and a.sys is distinct from 'sales_disc'), 0)::numeric,
    coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              join public.accounts a on a.id = l.account_id
              where a.kind is not null and a.branch_id = b.id and e.date <= p_to), 0)::numeric,
    (select count(*) from public.invoices i join public.profiles p on p.id = i.rep_id
      where p.branch_id = b.id and (i.created_at at time zone 'Africa/Cairo')::date between p_from and p_to)
  from public.branches b;
end $$;

-- ============================ الصلاحيات (RLS) ============================
alter table public.branches enable row level security;
alter table public.cash_categories enable row level security;
alter table public.treasury_tx enable row level security;
alter table public.employees enable row level security;
alter table public.emp_advances enable row level security;
alter table public.payroll enable row level security;

drop policy if exists branches_select on public.branches;
create policy branches_select on public.branches for select to authenticated using (public.is_active_user());
drop policy if exists cash_categories_select on public.cash_categories;
create policy cash_categories_select on public.cash_categories for select to authenticated using (public.can_account());
drop policy if exists cash_categories_insert on public.cash_categories;
create policy cash_categories_insert on public.cash_categories for insert to authenticated with check (public.can_account());
drop policy if exists cash_categories_update on public.cash_categories;
create policy cash_categories_update on public.cash_categories for update to authenticated using (public.can_account()) with check (public.can_account());
drop policy if exists cash_categories_delete on public.cash_categories;
create policy cash_categories_delete on public.cash_categories for delete to authenticated using (public.can_account());
drop policy if exists treasury_select on public.treasury_tx;
create policy treasury_select on public.treasury_tx for select to authenticated using (public.can_account());
drop policy if exists employees_select on public.employees;
create policy employees_select on public.employees for select to authenticated using (public.can_account() or profile_id = auth.uid());
drop policy if exists advances_select on public.emp_advances;
create policy advances_select on public.emp_advances for select to authenticated
  using (public.can_account() or employee_id in (select id from public.employees where profile_id = auth.uid()));
drop policy if exists payroll_select on public.payroll;
create policy payroll_select on public.payroll for select to authenticated
  using (public.can_account() or employee_id in (select id from public.employees where profile_id = auth.uid()));

revoke all on public.branches, public.cash_categories, public.treasury_tx, public.employees, public.emp_advances, public.payroll from anon;
grant select on public.branches, public.treasury_tx, public.employees, public.emp_advances, public.payroll to authenticated;
grant select, insert, update, delete on public.cash_categories to authenticated;

-- ============================ التصفير ============================
create or replace function public.reset_demo()
returns void language plpgsql security definer set search_path = public as $$
declare v_wh uuid;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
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

-- ============================ الحماية والصلاحيات ============================
drop trigger if exists maintenance_guard on public.treasury_tx;
create trigger maintenance_guard before insert on public.treasury_tx for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.emp_advances;
create trigger maintenance_guard before insert on public.emp_advances for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.payroll;
create trigger maintenance_guard before insert on public.payroll for each row execute function public.block_in_maintenance();

revoke all on function public.trg_default_branch(), public.trg_entry_branch(), public.trg_profile_employee() from public, anon, authenticated;
revoke all on function public.main_branch(), public.my_branch(), public.next_account_code(uuid), public.box_branch(uuid), public.check_box(uuid), public.box_balance(uuid), public.check_funds(uuid, numeric),
  public.record_cash(text, date, uuid, uuid, numeric, text, text, uuid), public.transfer_cash(date, uuid, uuid, numeric, numeric, text),
  public.void_cash(uuid, text), public.add_box(text, text, uuid),
  public.save_employee(uuid, text, text, text, uuid, numeric, boolean, text), public.employee_adv_balance(uuid),
  public.give_advance(uuid, numeric, text, uuid, date, text), public.void_advance(uuid, text),
  public.pay_salary(uuid, date, numeric, numeric, numeric, numeric, numeric, uuid, date, text), public.void_salary(uuid, text),
  public.employee_balances(), public.save_branch(uuid, text, boolean), public.set_branch(text, uuid, uuid),
  public.branch_account_balances(date, date, uuid), public.branch_summary(date, date) from public, anon;
grant execute on function public.main_branch(), public.my_branch(), public.next_account_code(uuid), public.box_branch(uuid), public.check_box(uuid), public.box_balance(uuid), public.check_funds(uuid, numeric),
  public.record_cash(text, date, uuid, uuid, numeric, text, text, uuid), public.transfer_cash(date, uuid, uuid, numeric, numeric, text),
  public.void_cash(uuid, text), public.add_box(text, text, uuid),
  public.save_employee(uuid, text, text, text, uuid, numeric, boolean, text), public.employee_adv_balance(uuid),
  public.give_advance(uuid, numeric, text, uuid, date, text), public.void_advance(uuid, text),
  public.pay_salary(uuid, date, numeric, numeric, numeric, numeric, numeric, uuid, date, text), public.void_salary(uuid, text),
  public.employee_balances(), public.save_branch(uuid, text, boolean), public.set_branch(text, uuid, uuid),
  public.branch_account_balances(date, date, uuid), public.branch_summary(date, date) to authenticated;

do $$ begin
  alter publication supabase_realtime add table public.treasury_tx;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.emp_advances;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.payroll;
exception when duplicate_object then null; when undefined_object then null; end $$;

-- ===================== (11) مرتجعات المبيعات =====================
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

-- ===================== (12) لوحة المزوّد =====================
-- =====================================================================
--  تحديث: لوحة تحكم المزوّد (إنت) في نسخة كل شركة
--  • حد أقصى لعدد المستخدمين حسب الباقة
--  • إيقاف الموقع برسالة، أو إيقاف تلقائي لو الاشتراك خلص (مع أيام سماح)
--  • رسالة تظهر لكل مستخدمين الشركة (تذكير بالدفع، تحديث جديد...)
--  • تشغيل/قفل أجزاء من السيستم حسب الباقة (الكول سنتر، الخزنة والمرتبات)
--  • إحصائيات الاستخدام (المستخدمين، المبيعات، آخر نشاط، حجم قاعدة البيانات)
--  كل ده من صفحة «لوحة المزوّد» بكلمة سر خاصة بيك، من غير ما تفتح Supabase.
--
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run (آمن ويتشغل أكتر من مرة، محتاج 06 قبله)
--  بعد كده حط كلمة سر المزوّد (مرة واحدة لكل شركة، واحتفظ بيها عندك):
--     select public.vendor_set_secret('اكتب-هنا-كلمة-سر-طويلة-صعبة');
-- =====================================================================

alter table public.license
  add column if not exists max_users      integer check (max_users is null or max_users > 0),  -- فاضي = من غير حد
  add column if not exists paid_until     timestamptz,             -- الاشتراك مدفوع لحد التاريخ ده
  add column if not exists grace_days     integer not null default 3 check (grace_days >= 0),
  add column if not exists plan_name      text,                    -- اسم الباقة (للعرض)
  add column if not exists price          numeric(12,2),           -- سعر الباقة الشهري (للعرض عندك بس)
  add column if not exists suspend_message text,                   -- رسالة بتظهر لما الموقع يقف
  add column if not exists notice         text,                    -- رسالة بتظهر لكل المستخدمين فوق
  add column if not exists features       jsonb not null default '{}'::jsonb;  -- {"callcenter": false, "treasury": false}

-- كلمة سر المزوّد في جدول لوحده محدش من الشركة يقدر يقراه
create table if not exists public.vendor_auth (
  id         integer primary key default 1 check (id = 1),
  hash       text,
  fails      integer not null default 0,
  lock_until timestamptz
);
insert into public.vendor_auth (id) values (1) on conflict (id) do nothing;
alter table public.vendor_auth enable row level security;
revoke all on public.vendor_auth from anon, authenticated;

-- النظام بيقف لو: موقوف، أو التجربة خلصت، أو الاشتراك المدفوع خلص وعدّت أيام السماح
create or replace function public.license_locked() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select plan = 'suspended'
                       or (plan = 'trial' and trial_until is not null and trial_until < now())
                       or (plan = 'active' and paid_until is not null and paid_until + make_interval(days => grace_days) < now())
                     from public.license where id = 1), false);
$$;

create or replace function public.get_public_info()
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'company', s.company_name, 'tagline', s.company_tagline, 'logo', s.logo_url,
    'maintenance', jsonb_build_object('on', s.maintenance, 'message', s.maintenance_message, 'phone', s.maintenance_phone, 'until', s.maintenance_until),
    'license', (select jsonb_build_object('plan', l.plan, 'trialUntil', l.trial_until, 'locked', public.license_locked(),
                       'clientName', l.client_name, 'vendorName', l.vendor_name, 'vendorPhone', l.vendor_phone,
                       'paidUntil', l.paid_until, 'graceDays', l.grace_days, 'suspendMessage', l.suspend_message, 'notice', l.notice)
                  from public.license l where l.id = 1))
  from public.app_settings s where s.id = 1;
$$;

-- ============================ حد المستخدمين ============================
create or replace function public.active_users() returns integer
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.profiles where active;
$$;
create or replace function public.guard_user_limit() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_max int; v_n int;
begin
  if not new.active then return new; end if;
  if tg_op = 'UPDATE' and old.active then return new; end if;
  select max_users into v_max from public.license where id = 1;
  if v_max is null then return new; end if;
  select count(*) into v_n from public.profiles where active and id <> new.id;
  if v_n >= v_max then
    raise exception 'وصلت للحد الأقصى للمستخدمين في باقتك (% مستخدم). وقّف مستخدم مش محتاجه، أو كلّم مزوّد النظام عشان تزوّد العدد', v_max;
  end if;
  return new;
end $$;
drop trigger if exists profiles_user_limit on public.profiles;
create trigger profiles_user_limit before insert or update of active on public.profiles for each row execute function public.guard_user_limit();

-- ============================ دخول المزوّد بكلمة السر ============================
create or replace function public.vendor_set_secret(p_secret text)
returns text language plpgsql security definer set search_path = public as $$
begin
  if length(coalesce(p_secret, '')) < 12 then raise exception 'كلمة السر لازم تبقى 12 حرف على الأقل'; end if;
  update public.vendor_auth set hash = extensions.crypt(p_secret, extensions.gen_salt('bf')), fails = 0, lock_until = null where id = 1;
  return 'اتحفظت كلمة سر المزوّد ✔';
end $$;

-- بتتأكد من كلمة السر، وبتقفل 15 دقيقة بعد 5 محاولات غلط.
-- بترجّع رسالة الخطأ بدل ما ترمي exception، عشان عداد المحاولات الغلط يتحفظ.
create or replace function public.vendor_check(p_secret text) returns text
language plpgsql security definer set search_path = public as $$
declare a public.vendor_auth;
begin
  select * into a from public.vendor_auth where id = 1 for update;
  if a.hash is null then return 'لوحة المزوّد مش متفعّلة في النسخة دي. شغّل vendor_set_secret من SQL Editor'; end if;
  if a.lock_until is not null and a.lock_until > now() then return 'محاولات غلط كتير. جرّب بعد ربع ساعة'; end if;
  if extensions.crypt(coalesce(p_secret, ''), a.hash) <> a.hash then
    update public.vendor_auth set fails = case when fails + 1 >= 5 then 0 else fails + 1 end,
      lock_until = case when fails + 1 >= 5 then now() + interval '15 minutes' end where id = 1;
    return 'كلمة سر المزوّد غلط';
  end if;
  if a.fails > 0 then update public.vendor_auth set fails = 0 where id = 1; end if;
  return null;
end $$;

-- كل حاجة عن النسخة في طلب واحد
create or replace function public.vendor_status(p_secret text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.license; v jsonb; v_err text;
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then return jsonb_build_object('error', v_err); end if;
  select * into l from public.license where id = 1;
  select jsonb_build_object(
    'license', jsonb_build_object('plan', l.plan, 'trialUntil', l.trial_until, 'paidUntil', l.paid_until, 'graceDays', l.grace_days,
      'maxUsers', l.max_users, 'planName', l.plan_name, 'price', l.price, 'clientName', l.client_name, 'vendorName', l.vendor_name,
      'vendorPhone', l.vendor_phone, 'suspendMessage', l.suspend_message, 'notice', l.notice, 'features', l.features,
      'locked', public.license_locked(), 'updatedAt', l.updated_at),
    'company', (select company_name from public.app_settings where id = 1),
    'users', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'username', p.username, 'role', p.role, 'active', p.active,
                'lastSignIn', u.last_sign_in_at) order by p.active desc, p.role, p.name), '[]'::jsonb)
                from public.profiles p left join auth.users u on u.id = p.id),
    'activeUsers', public.active_users(),
    'customers', (select count(*) from public.customers),
    'invoices30', (select count(*) from public.invoices where created_at > now() - interval '30 days'),
    'sales30', (select coalesce(sum(total), 0) from public.invoices where created_at > now() - interval '30 days'),
    'invoicesAll', (select count(*) from public.invoices),
    'lastInvoice', (select max(created_at) from public.invoices),
    'lastSignIn', (select max(u.last_sign_in_at) from auth.users u join public.profiles p on p.id = u.id),
    'dbBytes', pg_database_size(current_database()),
    'now', now()) into v;
  return v;
end $$;

-- تعديل الترخيص: p_patch فيها اللي عايز تغيّره بس
-- {"plan":"active","paidUntil":"2026-12-31","maxUsers":8,"suspendMessage":"...","notice":"...","features":{"callcenter":true}}
create or replace function public.vendor_update(p_secret text, p_patch jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare p jsonb := coalesce(p_patch, '{}'::jsonb); v_err text;
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then return jsonb_build_object('error', v_err); end if;
  if p ? 'plan' and p->>'plan' not in ('trial', 'active', 'suspended') then raise exception 'حالة غير صحيحة'; end if;
  if p ? 'maxUsers' and nullif(p->>'maxUsers', '') is not null and (p->>'maxUsers')::int < 1 then raise exception 'عدد المستخدمين غلط'; end if;
  update public.license set
    plan            = case when p ? 'plan' then p->>'plan' else plan end,
    trial_until     = case when p ? 'trialUntil' then nullif(p->>'trialUntil', '')::timestamptz else trial_until end,
    paid_until      = case when p ? 'paidUntil' then nullif(p->>'paidUntil', '')::timestamptz else paid_until end,
    grace_days      = case when p ? 'graceDays' then coalesce(nullif(p->>'graceDays', '')::int, 0) else grace_days end,
    max_users       = case when p ? 'maxUsers' then nullif(p->>'maxUsers', '')::int else max_users end,
    plan_name       = case when p ? 'planName' then nullif(btrim(p->>'planName'), '') else plan_name end,
    price           = case when p ? 'price' then nullif(p->>'price', '')::numeric else price end,
    client_name     = case when p ? 'clientName' then nullif(btrim(p->>'clientName'), '') else client_name end,
    vendor_name     = case when p ? 'vendorName' then nullif(btrim(p->>'vendorName'), '') else vendor_name end,
    vendor_phone    = case when p ? 'vendorPhone' then nullif(btrim(p->>'vendorPhone'), '') else vendor_phone end,
    suspend_message = case when p ? 'suspendMessage' then nullif(btrim(p->>'suspendMessage'), '') else suspend_message end,
    notice          = case when p ? 'notice' then nullif(btrim(p->>'notice'), '') else notice end,
    features        = case when p ? 'features' then features || (p->'features') else features end,
    updated_at      = now()
   where id = 1;
  return public.vendor_status(p_secret);
end $$;

-- تشغيل/إيقاف مستخدم (لو الشركة عدّت الحد مثلاً). الحد بيتطبق هنا كمان.
create or replace function public.vendor_set_user_active(p_secret text, p_user uuid, p_active boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_err text;
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then return jsonb_build_object('error', v_err); end if;
  update public.profiles set active = p_active where id = p_user;
  return public.vendor_status(p_secret);
end $$;

create or replace function public.vendor_change_secret(p_secret text, p_new text)
returns text language plpgsql security definer set search_path = public as $$
declare v_err text;
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then raise exception '%', v_err; end if;
  return public.vendor_set_secret(p_new);
end $$;

-- ============================ الصلاحيات ============================
revoke all on function public.vendor_set_secret(text), public.guard_user_limit() from public, anon, authenticated;
revoke all on function public.vendor_check(text) from public, anon, authenticated;
revoke all on function public.vendor_status(text), public.vendor_update(text, jsonb), public.vendor_set_user_active(text, uuid, boolean),
  public.vendor_change_secret(text, text), public.active_users() from public;
-- لوحة المزوّد بتنادي الدوال دي من غير تسجيل دخول، والحماية بكلمة السر
grant execute on function public.vendor_status(text), public.vendor_update(text, jsonb), public.vendor_set_user_active(text, uuid, boolean),
  public.vendor_change_secret(text, text) to anon, authenticated;
grant execute on function public.active_users() to authenticated;
grant select on public.license to authenticated;
revoke all on function public.get_public_info() from public;
grant execute on function public.get_public_info() to anon, authenticated;

-- ===================== (13) الاستيراد من Excel =====================
-- =====================================================================
--  تحديث: استيراد العملاء والأصناف من Excel
--  شغّله مرة واحدة في Supabase → SQL Editor → Run (آمن ويتشغل أكتر من مرة، محتاج 12 قبله)
-- =====================================================================

-- أرقام التليفون للمقارنة (أرقام بس، والـ 2+ بتتشال)
create or replace function public.norm_phone(p text) returns text
language sql immutable as $$
  select nullif(regexp_replace(regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g'), '^(002|20)(?=1)', '0'), '');
$$;

-- p_rows: [{"code","shop","contact","phone","phone2","address","area","route","shop_type","notes","lat","lng","balance"}]
-- p_mode: 'skip' = العميل الموجود (نفس الكود أو التليفون) يتساب • 'update' = بياناته تتحدث
-- الرصيد (balance): موجب = عليه فلوس، سالب = ليه. بيتسجل رصيد افتتاحي بس لو العميل ملوش حركات قبل كده.
create or replace function public.import_customers(p_rows jsonb, p_mode text default 'skip')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  r jsonb; i int := 0; v_id uuid; v_routes text[]; v_route text; v_ins int := 0; v_upd int := 0; v_skip int := 0; v_bal int := 0;
  v_errs jsonb := '[]'::jsonb; v_shop text; v_code text; v_phone text; v_amt numeric; v_e uuid; v_acc boolean;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if jsonb_typeof(p_rows) <> 'array' then raise exception 'البيانات غلط'; end if;
  if jsonb_array_length(p_rows) > 1000 then raise exception 'ابعت 1000 صف بالكتير في المرة'; end if;
  select array_agg(x->>'name') into v_routes from public.app_settings s, jsonb_array_elements(coalesce(s.routes, '[]'::jsonb)) x where s.id = 1;
  v_acc := exists (select 1 from public.accounts where sys = 'opening') and exists (select 1 from public.accounts where sys = 'ar');

  for r in select * from jsonb_array_elements(p_rows) loop
    i := i + 1;
    begin
      v_shop := nullif(btrim(r->>'shop'), '');
      v_code := nullif(btrim(r->>'code'), '');
      v_phone := public.norm_phone(r->>'phone');
      v_route := nullif(btrim(r->>'route'), '');
      if v_shop is null then raise exception 'اسم المحل فاضي'; end if;
      if v_route is null then raise exception 'خط السير فاضي'; end if;
      if v_routes is not null and not (v_route = any(v_routes)) then raise exception 'خط السير «%» مش موجود في إعدادات الشركة', v_route; end if;

      v_id := null;
      if v_code is not null then select id into v_id from public.customers where code = v_code limit 1; end if;
      if v_id is null and v_phone is not null then
        select id into v_id from public.customers where public.norm_phone(phone) = v_phone or public.norm_phone(phone2) = v_phone limit 1;
      end if;

      if v_id is not null and p_mode <> 'update' then
        v_skip := v_skip + 1;
      elsif v_id is not null then
        update public.customers set
          shop = v_shop,
          contact = coalesce(nullif(btrim(r->>'contact'), ''), contact),
          phone = coalesce(nullif(btrim(r->>'phone'), ''), phone),
          phone2 = coalesce(nullif(btrim(r->>'phone2'), ''), phone2),
          address = coalesce(nullif(btrim(r->>'address'), ''), address),
          area = coalesce(nullif(btrim(r->>'area'), ''), area),
          route = v_route,
          shop_type = coalesce(nullif(btrim(r->>'shop_type'), ''), shop_type),
          notes = coalesce(nullif(btrim(r->>'notes'), ''), notes),
          lat = coalesce(nullif(r->>'lat', '')::double precision, lat),
          lng = coalesce(nullif(r->>'lng', '')::double precision, lng)
        where id = v_id;
        v_upd := v_upd + 1;
      else
        insert into public.customers (code, shop, contact, phone, phone2, address, area, route, shop_type, notes, lat, lng)
        values (v_code, v_shop, nullif(btrim(r->>'contact'), ''), nullif(btrim(r->>'phone'), ''), nullif(btrim(r->>'phone2'), ''),
                nullif(btrim(r->>'address'), ''), nullif(btrim(r->>'area'), ''), v_route, nullif(btrim(r->>'shop_type'), ''),
                nullif(btrim(r->>'notes'), ''), nullif(r->>'lat', '')::double precision, nullif(r->>'lng', '')::double precision)
        returning id into v_id;
        v_ins := v_ins + 1;
      end if;

      -- الرصيد الافتتاحي
      v_amt := round(coalesce(nullif(regexp_replace(coalesce(r->>'balance', ''), '[^0-9.\-]', '', 'g'), '')::numeric, 0), 2);
      if v_amt <> 0 and v_acc and v_id is not null
         and not exists (select 1 from public.journal_lines where account_id = public.acc_id('ar') and party_id = v_id) then
        v_e := public.post_entry(public.cairo_today(), 'رصيد افتتاحي — ' || v_shop, 'opening', v_id, jsonb_build_array(
          jsonb_build_object('sys', 'ar', 'dr', greatest(v_amt, 0), 'cr', greatest(-v_amt, 0), 'party', v_id),
          jsonb_build_object('sys', 'opening', 'dr', greatest(-v_amt, 0), 'cr', greatest(v_amt, 0))));
        v_bal := v_bal + 1;
      end if;
    exception when others then
      v_errs := v_errs || jsonb_build_object('row', coalesce((r->>'_row')::int, i), 'shop', r->>'shop', 'error', sqlerrm);
    end;
  end loop;
  return jsonb_build_object('inserted', v_ins, 'updated', v_upd, 'skipped', v_skip, 'balances', v_bal, 'errors', v_errs);
end $$;

-- p_rows: [{"code","name","short","category","unit","piece","pieces","price","cost"}]
-- الصنف بيتعرف بالكود، ولو مفيش كود بالاسم. السعر والتكلفة للوحدة (الكرتونة/الباكتة)
create or replace function public.import_products(p_rows jsonb, p_mode text default 'skip')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  r jsonb; i int := 0; v_id text; v_ins int := 0; v_upd int := 0; v_skip int := 0; v_errs jsonb := '[]'::jsonb;
  v_name text; v_code text; v_pieces int; v_price numeric; v_cost numeric;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if jsonb_typeof(p_rows) <> 'array' then raise exception 'البيانات غلط'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    i := i + 1;
    begin
      v_name := nullif(btrim(r->>'name'), '');
      v_code := nullif(btrim(r->>'code'), '');
      if v_name is null then raise exception 'اسم الصنف فاضي'; end if;
      v_pieces := greatest(1, coalesce(nullif(regexp_replace(coalesce(r->>'pieces', ''), '[^0-9]', '', 'g'), '')::int, 1));
      v_price := nullif(regexp_replace(coalesce(r->>'price', ''), '[^0-9.]', '', 'g'), '')::numeric;
      v_cost := nullif(regexp_replace(coalesce(r->>'cost', ''), '[^0-9.]', '', 'g'), '')::numeric;
      v_id := null;
      if v_code is not null then select id into v_id from public.products where code = v_code limit 1; end if;
      if v_id is null then select id into v_id from public.products where btrim(name) = v_name limit 1; end if;

      if v_id is not null and p_mode <> 'update' then
        v_skip := v_skip + 1;
      elsif v_id is not null then
        update public.products set
          name = v_name, short = coalesce(nullif(btrim(r->>'short'), ''), short),
          code = coalesce(v_code, code), category = coalesce(nullif(btrim(r->>'category'), ''), category),
          unit_name = coalesce(nullif(btrim(r->>'unit'), ''), unit_name), piece_name = coalesce(nullif(btrim(r->>'piece'), ''), piece_name),
          pieces = case when nullif(r->>'pieces', '') is null then pieces else v_pieces end,
          price = coalesce(v_price, price), active = true
        where id = v_id;
        v_upd := v_upd + 1;
      else
        if v_price is null then raise exception 'سعر البيع فاضي'; end if;
        v_id := 'p_' || substr(md5(random()::text || clock_timestamp()::text), 1, 10);
        insert into public.products (id, name, short, price, code, category, unit_name, piece_name, pieces, active, sort)
        values (v_id, v_name, coalesce(nullif(btrim(r->>'short'), ''), left(v_name, 20)), v_price, v_code,
                coalesce(nullif(btrim(r->>'category'), ''), ''), coalesce(nullif(btrim(r->>'unit'), ''), 'كرتونة'),
                coalesce(nullif(btrim(r->>'piece'), ''), 'قطعة'), v_pieces, true,
                coalesce((select max(sort) + 1 from public.products), 0));
        v_ins := v_ins + 1;
      end if;
      if v_cost is not null then
        insert into public.product_costs (product_id, raw, pack, items)
        values (v_id, v_cost, 0, jsonb_build_array(jsonb_build_object('name', 'تكلفة الوحدة', 'amount', v_cost, 'per', 'pack')))
        on conflict (product_id) do update set raw = excluded.raw, pack = 0, items = excluded.items;
      end if;
    exception when others then
      v_errs := v_errs || jsonb_build_object('row', coalesce((r->>'_row')::int, i), 'shop', r->>'name', 'error', sqlerrm);
    end;
  end loop;
  return jsonb_build_object('inserted', v_ins, 'updated', v_upd, 'skipped', v_skip, 'errors', v_errs);
end $$;

revoke all on function public.import_customers(jsonb, text), public.import_products(jsonb, text) from public, anon;
grant execute on function public.import_customers(jsonb, text), public.import_products(jsonb, text), public.norm_phone(text) to authenticated;

-- ===================== (14) شغل المندوب من غير نت =====================
-- =====================================================================
--  تحديث: شغل المندوب من غير نت
--  الفاتورة اللي اتعملت والنت فاصل بتتحفظ على الموبايل برقم مرجعي، وأول ما النت يرجع بتتبعت هنا.
--  الرقم المرجعي بيمنع إن نفس الفاتورة تتسجل مرتين لو اتبعتت أكتر من مرة.
--  شغّله مرة واحدة في Supabase → SQL Editor → Run (آمن ويتشغل أكتر من مرة، محتاج 13 قبله)
-- =====================================================================
alter table public.invoices add column if not exists client_ref text;
alter table public.invoices add column if not exists offline_at timestamptz;
create unique index if not exists invoices_client_ref on public.invoices(client_ref) where client_ref is not null;

create or replace function public.sell_ref(p_ref text, p_customer uuid, p_items jsonb, p_paid numeric default null,
  p_discounts jsonb default '[]'::jsonb, p_at timestamptz default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v jsonb; i public.invoices;
begin
  if nullif(btrim(coalesce(p_ref, '')), '') is null then raise exception 'رقم مرجعي ناقص'; end if;
  -- لو اتبعتت قبل كده رجّع نفس الفاتورة
  select * into i from public.invoices where client_ref = p_ref;
  if i.id is not null then
    return jsonb_build_object('id', i.id, 'no', i.no, 'date', i.created_at, 'total', i.total, 'duplicate', true);
  end if;
  perform pg_advisory_xact_lock(hashtext('sell_ref:' || p_ref));
  select * into i from public.invoices where client_ref = p_ref;
  if i.id is not null then
    return jsonb_build_object('id', i.id, 'no', i.no, 'date', i.created_at, 'total', i.total, 'duplicate', true);
  end if;
  v := public.sell(p_customer, p_items, p_paid, p_discounts);
  update public.invoices set client_ref = p_ref, offline_at = case when p_at is not null and p_at < now() - interval '1 minute' then p_at end
   where id = (v->>'id')::uuid;
  return v;
end $$;

revoke all on function public.sell_ref(text, uuid, jsonb, numeric, jsonb, timestamptz) from public, anon;
grant execute on function public.sell_ref(text, uuid, jsonb, numeric, jsonb, timestamptz) to authenticated;

-- =====================================================================
-- ===================== (15) الحضور والتقفيل وسجل التعديلات =====================
-- =====================================================================
--  تحديث: الحضور والانصراف • التقفيل اليومي للمندوب • أعمار الديون • سجل التعديلات • النسخة الاحتياطية • وضع «قراءة بس»
--  شغّله مرة واحدة في Supabase → SQL Editor → Run (آمن ويتشغل أكتر من مرة، محتاج 14 قبله)
-- =====================================================================

-- ============================ إعدادات الحضور ============================
alter table public.app_settings
  add column if not exists work_start   time not null default '09:00',
  add column if not exists late_grace   integer not null default 15 check (late_grace >= 0),       -- دقايق سماح
  add column if not exists late_penalty numeric(10,2) not null default 0 check (late_penalty >= 0), -- خصم يوم التأخير
  add column if not exists work_days_month integer not null default 26 check (work_days_month between 20 and 31); -- المرتب ÷ كده = يومية

create table if not exists public.attendance (
  id          uuid primary key default gen_random_uuid(),
  employee_id uuid not null references public.employees(id) on delete cascade,
  day         date not null,
  check_in    timestamptz,
  check_out   timestamptz,
  status      text not null default 'present' check (status in ('present', 'late', 'absent', 'leave', 'off')),
  late_min    integer not null default 0,
  source      text not null default 'manual' check (source in ('shift', 'manual')),
  note        text,
  updated_by  uuid references public.profiles(id) on delete set null,
  updated_at  timestamptz not null default now(),
  unique (employee_id, day)
);

create or replace function public.late_minutes(p_at timestamptz) returns integer
language sql stable security definer set search_path = public as $$
  select greatest(0, floor(extract(epoch from ((p_at at time zone 'Africa/Cairo')::time - s.work_start)) / 60)::int - s.late_grace)
    from public.app_settings s where s.id = 1;
$$;

-- «بدء العمل» = حضور، و«إنهاء العمل» = انصراف (أول بداية في اليوم وآخر نهاية)
create or replace function public.trg_shift_attendance() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_emp uuid; v_day date; v_late int;
begin
  select id into v_emp from public.employees where profile_id = new.rep_id;
  if v_emp is null then return new; end if;
  v_day := (new.started_at at time zone 'Africa/Cairo')::date;
  if tg_op = 'INSERT' then
    v_late := public.late_minutes(new.started_at);
    insert into public.attendance (employee_id, day, check_in, status, late_min, source)
    values (v_emp, v_day, new.started_at, case when v_late > 0 then 'late' else 'present' end, v_late, 'shift')
    on conflict (employee_id, day) do update set
      check_in = least(coalesce(public.attendance.check_in, excluded.check_in), excluded.check_in),
      status = case when public.attendance.source = 'manual' and public.attendance.status in ('leave', 'off') then public.attendance.status
                    when public.attendance.check_in is not null and public.attendance.check_in <= excluded.check_in then public.attendance.status
                    else excluded.status end,
      late_min = case when public.attendance.check_in is not null and public.attendance.check_in <= excluded.check_in then public.attendance.late_min else excluded.late_min end,
      updated_at = now();
  elsif new.ended_at is not null and old.ended_at is null then
    update public.attendance set check_out = greatest(coalesce(check_out, new.ended_at), new.ended_at), updated_at = now()
     where employee_id = v_emp and day = v_day;
  end if;
  return new;
end $$;
drop trigger if exists shift_attendance on public.shifts;
create trigger shift_attendance after insert or update of ended_at on public.shifts for each row execute function public.trg_shift_attendance();

-- تسجيل يدوي (للسواق والموظفين اللي مالهمش «بدء العمل»، أو إجازة/غياب)
create or replace function public.set_attendance(p_emp uuid, p_day date, p_status text, p_in timestamptz default null, p_out timestamptz default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_late int := 0;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if p_status not in ('present', 'late', 'absent', 'leave', 'off', 'clear') then raise exception 'حالة غير صحيحة'; end if;
  if p_status = 'clear' then delete from public.attendance where employee_id = p_emp and day = p_day; return; end if;
  if p_in is not null and p_status in ('present', 'late') then v_late := public.late_minutes(p_in); end if;
  insert into public.attendance (employee_id, day, check_in, check_out, status, late_min, source, note, updated_by)
  values (p_emp, p_day, p_in, p_out, case when p_status in ('present', 'late') then (case when v_late > 0 then 'late' else 'present' end) else p_status end,
          v_late, 'manual', nullif(btrim(coalesce(p_note, '')), ''), auth.uid())
  on conflict (employee_id, day) do update set check_in = coalesce(excluded.check_in, public.attendance.check_in),
    check_out = coalesce(excluded.check_out, public.attendance.check_out), status = excluded.status, late_min = excluded.late_min,
    source = 'manual', note = excluded.note, updated_by = auth.uid(), updated_at = now();
end $$;

-- ملخص الشهر لكل موظف + الخصم المقترح (غياب × اليومية + أيام التأخير × خصم التأخير)
create or replace function public.attendance_summary(p_month date)
returns table (employee_id uuid, work_days int, present int, late_days int, late_min int, absent int, leave_days int, deduction numeric)
language plpgsql stable security definer set search_path = public as $$
declare s public.app_settings; m0 date := date_trunc('month', p_month)::date; m1 date; v_to date;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  select * into s from public.app_settings where id = 1;
  m1 := (m0 + interval '1 month - 1 day')::date;
  v_to := least(m1, public.cairo_today());
  return query
  with days as (
    select d::date as day from generate_series(m0, v_to, interval '1 day') d
     where not (extract(dow from d)::int = any(coalesce(s.weekly_off, '{5}')))
  ), e as (
    -- الغياب التلقائي (يوم شغل من غير «بدء العمل») للمناديب بس؛ الباقي الغياب بيتسجل يدوي
    select x.id, x.salary, x.created_at, exists (select 1 from public.profiles p where p.id = x.profile_id and p.role = 'rep') auto
      from public.employees x where x.active
  ), grid as (
    select e.id, e.salary, e.auto, d.day, a.status, coalesce(a.late_min, 0) lm
      from e cross join days d
      left join public.attendance a on a.employee_id = e.id and a.day = d.day
     where d.day >= (e.created_at at time zone 'Africa/Cairo')::date
  )
  select g.id,
    count(*)::int,
    count(*) filter (where g.status in ('present', 'late'))::int,
    count(*) filter (where g.status = 'late')::int,
    coalesce(sum(g.lm) filter (where g.status = 'late'), 0)::int,
    count(*) filter (where g.status = 'absent' or (g.status is null and g.auto and g.day < public.cairo_today()))::int,
    count(*) filter (where g.status in ('leave', 'off'))::int,
    round(count(*) filter (where g.status = 'absent' or (g.status is null and g.auto and g.day < public.cairo_today())) * max(g.salary) / s.work_days_month
          + count(*) filter (where g.status = 'late') * s.late_penalty, 2)
  from grid g group by g.id;
end $$;

-- ============================ التقفيل اليومي للمندوب ============================
create table if not exists public.day_closings (
  id          uuid primary key default gen_random_uuid(),
  rep_id      uuid not null references public.profiles(id) on delete cascade,
  day         date not null,
  summary     jsonb not null default '{}'::jsonb,
  note        text,
  status      text not null default 'submitted' check (status in ('submitted', 'approved', 'rejected')),
  reviewed_by uuid references public.profiles(id) on delete set null,
  reviewed_at timestamptz,
  review_note text,
  created_at  timestamptz not null default now(),
  unique (rep_id, day)
);

create or replace function public.rep_day_summary(p_rep uuid, p_day date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := coalesce(p_day, public.cairo_today()); v jsonb;
begin
  if not (public.can_account() or public.is_admin() or p_rep = auth.uid()) then raise exception 'غير مسموح'; end if;
  with inv as (
    select i.* from public.invoices i where i.rep_id = p_rep and (i.created_at at time zone 'Africa/Cairo')::date = d
  ), pay as (
    select p.* from public.customer_payments p where p.rep_id = p_rep and p.date = d and not p.voided
  ), ret as (
    select r.* from public.sales_returns r where r.rep_id = p_rep and (r.created_at at time zone 'Africa/Cairo')::date = d and not r.voided
  )
  select jsonb_build_object(
    'day', d,
    'invoices', (select count(*) from inv),
    'customers', (select count(distinct customer_id) from inv),
    'sales', (select coalesce(sum(total), 0) from inv),
    'cashAtSale', (select coalesce(sum(amount), 0) from pay where at_sale),
    'credit', (select coalesce(sum(total), 0) from inv) - (select coalesce(sum(amount), 0) from pay where at_sale),
    'collections', (select coalesce(sum(amount), 0) from pay where not at_sale),
    'cashIn', (select coalesce(sum(amount), 0) from pay),
    'returns', (select coalesce(sum(total), 0) from ret),
    'refunds', (select coalesce(sum(refund), 0) from ret),
    'handedOver', (select coalesce(sum(coalesce(received, amount)), 0) from public.cash_handovers h where h.rep_id = p_rep
                     and (h.created_at at time zone 'Africa/Cairo')::date = d and h.status <> 'rejected'),
    'custody', public.rep_custody(p_rep),
    'van', (select coalesce(jsonb_agg(jsonb_build_object('pid', vs.product_id, 'name', pr.short, 'pieces', vs.qty, 'text', public.fmt_pq(vs.product_id, vs.qty)) order by pr.sort), '[]'::jsonb)
              from public.van_stock vs join public.products pr on pr.id = vs.product_id where vs.rep_id = p_rep and vs.qty > 0),
    'shiftStart', (select min(started_at) from public.shifts where rep_id = p_rep and (started_at at time zone 'Africa/Cairo')::date = d),
    'shiftEnd', (select max(ended_at) from public.shifts where rep_id = p_rep and (started_at at time zone 'Africa/Cairo')::date = d)
  ) into v;
  return v;
end $$;

create or replace function public.submit_closing(p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_sum jsonb; d date := public.cairo_today(); c public.day_closings;
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and role = 'rep' and active) then raise exception 'التقفيل للمندوب بس'; end if;
  select * into c from public.day_closings where rep_id = auth.uid() and day = d;
  if c.status = 'approved' then raise exception 'تقفيل النهارده اتوافق عليه خلاص'; end if;
  v_sum := public.rep_day_summary(auth.uid(), d);
  insert into public.day_closings (rep_id, day, summary, note, status)
  values (auth.uid(), d, v_sum, nullif(btrim(coalesce(p_note, '')), ''), 'submitted')
  on conflict (rep_id, day) do update set summary = excluded.summary, note = excluded.note, status = 'submitted',
    reviewed_by = null, reviewed_at = null, review_note = null, created_at = now();
  return v_sum;
end $$;

create or replace function public.review_closing(p_id uuid, p_approve boolean, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not (public.is_admin() or public.is_accountant()) then raise exception 'غير مسموح'; end if;
  if not p_approve and nullif(btrim(coalesce(p_note, '')), '') is null then raise exception 'اكتب سبب الرفض عشان المندوب يعرف يصلّح إيه'; end if;
  update public.day_closings set status = case when p_approve then 'approved' else 'rejected' end, reviewed_by = auth.uid(), reviewed_at = now(),
    review_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  if not found then raise exception 'التقفيل مش موجود'; end if;
end $$;

-- ============================ أعمار الديون ============================
-- اللي على العميل بيتوزع على آخر فواتيره (الدفع بيقفل الأقدم الأول)، وكل جزء بيتحسب عمره من تاريخ فاتورته
create or replace function public.customer_aging()
returns table (customer_id uuid, balance numeric, d0_30 numeric, d31_60 numeric, d61_90 numeric, d90p numeric, oldest_days int)
language sql stable security definer set search_path = public as $$
  with bal as (
    select l.party_id cid, sum(l.debit - l.credit) b
      from public.journal_lines l where l.account_id = public.acc_id('ar') and l.party_id is not null
     group by l.party_id having sum(l.debit - l.credit) > 0.005
  ), deb as (
    select l.party_id cid, e.date, l.debit,
           sum(l.debit) over (partition by l.party_id order by e.date desc, e.no desc, l.id rows unbounded preceding) run
      from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
     where l.account_id = public.acc_id('ar') and l.debit > 0 and l.party_id in (select cid from bal)
  ), part as (
    select d.cid, (public.cairo_today() - d.date) age, greatest(0, least(d.debit, b.b - (d.run - d.debit))) amt
      from deb d join bal b on b.cid = d.cid
  )
  select b.cid, round(b.b, 2),
    round(coalesce(sum(p.amt) filter (where p.age <= 30), 0), 2),
    round(coalesce(sum(p.amt) filter (where p.age between 31 and 60), 0), 2),
    round(coalesce(sum(p.amt) filter (where p.age between 61 and 90), 0), 2),
    round(coalesce(sum(p.amt) filter (where p.age > 90), 0), 2),
    coalesce(max(p.age) filter (where p.amt > 0), 0)::int
  from bal b left join part p on p.cid = b.cid
  where public.can_account() or public.can_see_customer(b.cid)
  group by b.cid, b.b;
$$;

-- ============================ سجل التعديلات ============================
create table if not exists public.audit_log (
  id         bigint generated always as identity primary key,
  at         timestamptz not null default now(),
  user_id    uuid,
  user_name  text,
  action     text not null,
  table_name text not null,
  row_id     text,
  label      text,
  changes    jsonb
);
create index if not exists audit_log_at on public.audit_log(at desc);

create or replace function public.trg_audit() returns trigger
language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb; ch jsonb := '{}'::jsonb; k text; v_skip text[] := array['updated_at', 'status_at', 'stock', 'last_visit'];
  v_label text; v_row jsonb;
begin
  if auth.uid() is null then return coalesce(new, old); end if;   -- تغييرات السيستم نفسه
  o := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  n := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  -- تعديل الصف في نفس الدقيقة اللي اتعمل فيها = جزء من إنشاءه، مش تعديل
  if tg_op = 'UPDATE' and o ? 'created_at' and (o->>'created_at')::timestamptz > now() - interval '1 minute' then return new; end if;
  if tg_op = 'UPDATE' then
    for k in select jsonb_object_keys(n) loop
      continue when k = any(v_skip);
      if (o->k) is distinct from (n->k) then ch := ch || jsonb_build_object(k, jsonb_build_array(o->k, n->k)); end if;
    end loop;
    if ch = '{}'::jsonb then return new; end if;
  elsif tg_op = 'DELETE' then ch := o;
  else ch := n;
  end if;
  v_row := coalesce(n, o);
  v_label := coalesce(v_row->>'shop', v_row->>'name', v_row->>'customer_name', case when v_row ? 'no' then '#' || (v_row->>'no') end, v_row->>'memo');
  insert into public.audit_log (user_id, user_name, action, table_name, row_id, label, changes)
  values (auth.uid(), (select name from public.profiles where id = auth.uid()), lower(tg_op), tg_table_name, v_row->>'id', v_label, ch);
  return coalesce(new, old);
end $$;

do $$
declare t text;
begin
  foreach t in array array['customers', 'products', 'product_costs', 'invoices', 'customer_payments', 'treasury_tx', 'emp_advances', 'payroll',
                           'profiles', 'app_settings', 'offers', 'sales_returns', 'employees', 'accounts', 'cash_categories'] loop
    if to_regclass('public.' || t) is not null then
      execute format('drop trigger if exists audit_trg on public.%I', t);
      execute format('create trigger audit_trg after update or delete on public.%I for each row execute function public.trg_audit()', t);
    end if;
  end loop;
  drop trigger if exists audit_trg on public.attendance;
  drop trigger if exists audit_trg on public.day_closings;
  -- القيود اليدوية والعروض والأصناف الجديدة بتتسجل وقت إنشاءها كمان
  drop trigger if exists audit_ins on public.journal_entries;
  create trigger audit_ins after insert on public.journal_entries for each row when (new.source = 'manual') execute function public.trg_audit();
  drop trigger if exists audit_ins on public.products;
  create trigger audit_ins after insert on public.products for each row execute function public.trg_audit();
  drop trigger if exists audit_ins on public.offers;
  create trigger audit_ins after insert on public.offers for each row execute function public.trg_audit();
end $$;

-- ============================ النسخة الاحتياطية ============================
create or replace function public.backup_data() returns jsonb
language plpgsql security definer set search_path = public as $$
declare t text; v jsonb := jsonb_build_object('version', 15, 'at', now(), 'company', (select company_name from public.app_settings where id = 1)); r jsonb;
begin
  foreach t in array array['app_settings', 'license', 'branches', 'profiles', 'employees', 'products', 'product_costs', 'offers', 'customers',
    'warehouses', 'warehouse_stock', 'van_stock', 'load_requests', 'stock_moves', 'batches', 'stock_counts', 'suppliers',
    'invoices', 'invoice_items', 'invoice_edit_requests', 'customer_payments', 'cash_handovers', 'sales_returns',
    'accounts', 'journal_entries', 'journal_lines', 'cash_categories', 'treasury_tx', 'emp_advances', 'payroll',
    'calls', 'shifts', 'attendance', 'day_closings'] loop
    if to_regclass('public.' || t) is not null then
      execute format('select coalesce(jsonb_agg(x), ''[]''::jsonb) from public.%I x', t) into r;
      v := v || jsonb_build_object(t, r);
    end if;
  end loop;
  return v;
end $$;
create or replace function public.admin_backup() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  return public.backup_data();
end $$;
create or replace function public.vendor_backup(p_secret text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_err text;
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then return jsonb_build_object('error', v_err); end if;
  return public.backup_data();
end $$;

-- ============================ وضع «قراءة بس» ============================
-- plan = 'readonly' أو الاشتراك متأخر وعدّى أيام السماح و overdue_action = 'readonly'
alter table public.license drop constraint if exists license_plan_check;
alter table public.license add constraint license_plan_check check (plan in ('trial', 'active', 'suspended', 'readonly'));
alter table public.license add column if not exists overdue_action text not null default 'lock' check (overdue_action in ('lock', 'readonly'));

create or replace function public.license_locked() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select plan = 'suspended'
                       or (plan = 'trial' and trial_until is not null and trial_until < now())
                       or (plan = 'active' and overdue_action = 'lock' and paid_until is not null and paid_until + make_interval(days => grace_days) < now())
                     from public.license where id = 1), false);
$$;
create or replace function public.license_readonly() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select plan = 'readonly'
                       or (plan = 'active' and overdue_action = 'readonly' and paid_until is not null and paid_until + make_interval(days => grace_days) < now())
                     from public.license where id = 1), false);
$$;
create or replace function public.block_in_maintenance()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.license_locked() then
    raise exception 'الفترة التجريبية خلصت أو الاشتراك موقوف. تواصل مع مزوّد النظام لتفعيله.';
  end if;
  if public.license_readonly() then
    raise exception 'النظام في وضع «قراءة بس» لحد تجديد الاشتراك. تقدر تشوف بياناتك بس مش هينفع تسجّل حاجة جديدة. تواصل مع مزوّد النظام';
  end if;
  if coalesce((select maintenance from public.app_settings where id = 1), false) and not public.is_admin() then
    raise exception 'التطبيق في الصيانة دلوقتي، جرّب بعد شوية';
  end if;
  return new;
end $$;
-- الحماية على الجداول اللي بيتسجل فيها شغل جديد
do $$
declare t text;
begin
  foreach t in array array['invoices', 'customer_payments', 'customers', 'cash_handovers', 'calls', 'attendance', 'day_closings', 'journal_entries'] loop
    if to_regclass('public.' || t) is not null then
      execute format('drop trigger if exists maintenance_guard on public.%I', t);
      execute format('create trigger maintenance_guard before insert on public.%I for each row execute function public.block_in_maintenance()', t);
    end if;
  end loop;
end $$;

create or replace function public.get_public_info()
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'company', s.company_name, 'tagline', s.company_tagline, 'logo', s.logo_url,
    'maintenance', jsonb_build_object('on', s.maintenance, 'message', s.maintenance_message, 'phone', s.maintenance_phone, 'until', s.maintenance_until),
    'license', (select jsonb_build_object('plan', l.plan, 'trialUntil', l.trial_until, 'locked', public.license_locked(), 'readOnly', public.license_readonly(),
                       'clientName', l.client_name, 'vendorName', l.vendor_name, 'vendorPhone', l.vendor_phone,
                       'paidUntil', l.paid_until, 'graceDays', l.grace_days, 'suspendMessage', l.suspend_message, 'notice', l.notice)
                  from public.license l where l.id = 1))
  from public.app_settings s where s.id = 1;
$$;

-- لوحة المزوّد: حالة القراءة بس + نوع الإيقاف التلقائي
create or replace function public.vendor_status(p_secret text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.license; v jsonb; v_err text;
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then return jsonb_build_object('error', v_err); end if;
  select * into l from public.license where id = 1;
  select jsonb_build_object(
    'license', jsonb_build_object('plan', l.plan, 'trialUntil', l.trial_until, 'paidUntil', l.paid_until, 'graceDays', l.grace_days,
      'maxUsers', l.max_users, 'planName', l.plan_name, 'price', l.price, 'clientName', l.client_name, 'vendorName', l.vendor_name,
      'vendorPhone', l.vendor_phone, 'suspendMessage', l.suspend_message, 'notice', l.notice, 'features', l.features,
      'overdueAction', l.overdue_action, 'locked', public.license_locked(), 'readOnly', public.license_readonly(), 'updatedAt', l.updated_at),
    'company', (select company_name from public.app_settings where id = 1),
    'users', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'username', p.username, 'role', p.role, 'active', p.active,
                'lastSignIn', u.last_sign_in_at) order by p.active desc, p.role, p.name), '[]'::jsonb)
                from public.profiles p left join auth.users u on u.id = p.id),
    'activeUsers', public.active_users(),
    'customers', (select count(*) from public.customers),
    'invoices30', (select count(*) from public.invoices where created_at > now() - interval '30 days'),
    'sales30', (select coalesce(sum(total), 0) from public.invoices where created_at > now() - interval '30 days'),
    'invoicesAll', (select count(*) from public.invoices),
    'lastInvoice', (select max(created_at) from public.invoices),
    'lastSignIn', (select max(u.last_sign_in_at) from auth.users u join public.profiles p on p.id = u.id),
    'dbBytes', pg_database_size(current_database()),
    'schema', 15,
    'now', now()) into v;
  return v;
end $$;

create or replace function public.vendor_update(p_secret text, p_patch jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare p jsonb := coalesce(p_patch, '{}'::jsonb); v_err text;
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then return jsonb_build_object('error', v_err); end if;
  if p ? 'plan' and p->>'plan' not in ('trial', 'active', 'suspended', 'readonly') then raise exception 'حالة غير صحيحة'; end if;
  if p ? 'overdueAction' and p->>'overdueAction' not in ('lock', 'readonly') then raise exception 'نوع الإيقاف غير صحيح'; end if;
  if p ? 'maxUsers' and nullif(p->>'maxUsers', '') is not null and (p->>'maxUsers')::int < 1 then raise exception 'عدد المستخدمين غلط'; end if;
  update public.license set
    plan            = case when p ? 'plan' then p->>'plan' else plan end,
    trial_until     = case when p ? 'trialUntil' then nullif(p->>'trialUntil', '')::timestamptz else trial_until end,
    paid_until      = case when p ? 'paidUntil' then nullif(p->>'paidUntil', '')::timestamptz else paid_until end,
    grace_days      = case when p ? 'graceDays' then coalesce(nullif(p->>'graceDays', '')::int, 0) else grace_days end,
    max_users       = case when p ? 'maxUsers' then nullif(p->>'maxUsers', '')::int else max_users end,
    plan_name       = case when p ? 'planName' then nullif(btrim(p->>'planName'), '') else plan_name end,
    price           = case when p ? 'price' then nullif(p->>'price', '')::numeric else price end,
    client_name     = case when p ? 'clientName' then nullif(btrim(p->>'clientName'), '') else client_name end,
    vendor_name     = case when p ? 'vendorName' then nullif(btrim(p->>'vendorName'), '') else vendor_name end,
    vendor_phone    = case when p ? 'vendorPhone' then nullif(btrim(p->>'vendorPhone'), '') else vendor_phone end,
    suspend_message = case when p ? 'suspendMessage' then nullif(btrim(p->>'suspendMessage'), '') else suspend_message end,
    notice          = case when p ? 'notice' then nullif(btrim(p->>'notice'), '') else notice end,
    features        = case when p ? 'features' then features || (p->'features') else features end,
    overdue_action  = case when p ? 'overdueAction' then p->>'overdueAction' else overdue_action end,
    updated_at      = now()
   where id = 1;
  return public.vendor_status(p_secret);
end $$;

-- ============================ الصلاحيات ============================
alter table public.attendance enable row level security;
alter table public.day_closings enable row level security;
alter table public.audit_log enable row level security;
drop policy if exists attendance_select on public.attendance;
create policy attendance_select on public.attendance for select to authenticated
  using (public.can_account() or employee_id in (select id from public.employees where profile_id = auth.uid()));
drop policy if exists day_closings_select on public.day_closings;
create policy day_closings_select on public.day_closings for select to authenticated
  using (public.is_admin() or public.is_accountant() or rep_id = auth.uid());
drop policy if exists audit_log_select on public.audit_log;
create policy audit_log_select on public.audit_log for select to authenticated using (public.is_admin());
revoke all on public.attendance, public.day_closings, public.audit_log from anon;
grant select on public.attendance, public.day_closings, public.audit_log to authenticated;

revoke all on function public.trg_shift_attendance(), public.trg_audit(), public.backup_data() from public, anon, authenticated;
revoke all on function public.late_minutes(timestamptz), public.set_attendance(uuid, date, text, timestamptz, timestamptz, text), public.attendance_summary(date),
  public.rep_day_summary(uuid, date), public.submit_closing(text), public.review_closing(uuid, boolean, text), public.customer_aging(),
  public.admin_backup(), public.license_readonly() from public, anon;
grant execute on function public.late_minutes(timestamptz), public.set_attendance(uuid, date, text, timestamptz, timestamptz, text), public.attendance_summary(date),
  public.rep_day_summary(uuid, date), public.submit_closing(text), public.review_closing(uuid, boolean, text), public.customer_aging(),
  public.admin_backup(), public.license_readonly() to authenticated;
revoke all on function public.vendor_backup(text) from public;
grant execute on function public.vendor_backup(text) to anon, authenticated;
grant execute on function public.license_readonly() to anon;

do $$ begin
  alter publication supabase_realtime add table public.day_closings;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.attendance;
exception when duplicate_object then null; when undefined_object then null; end $$;

-- تم ✔

-- =====================================================================
-- ===================== (16) المخزن الرئيسي والفرعي والتحويلات =====================
-- =====================================================================
--  تحديث: مخزن رئيسي ومخازن فرعية • كل مندوب على مخزن واحد بس • طلبات تحويل من الفرعي للرئيسي
--  شغّله مرة واحدة في Supabase → SQL Editor → Run (آمن ويتشغل أكتر من مرة، محتاج 15 قبله)
-- =====================================================================

-- المخزن الفرعي ليه «مخزن بيمونه» (parent_id). المخزن اللي من غير parent_id = رئيسي وبيستلم من المورد/المحمصة مباشرة
alter table public.warehouses add column if not exists parent_id uuid references public.warehouses(id) on delete set null;
alter table public.warehouses drop constraint if exists warehouses_parent_self;
alter table public.warehouses add constraint warehouses_parent_self check (parent_id is null or parent_id <> id);

-- المخزن الفرعي مايمونش مخزن تاني (مستوى واحد بس) والرئيسي مايبقاش فرعي لفرعي
create or replace function public.trg_wh_parent() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.parent_id is not null then
    if exists (select 1 from public.warehouses where id = new.parent_id and parent_id is not null) then
      raise exception 'المخزن اللي بيمون لازم يكون مخزن رئيسي';
    end if;
    if exists (select 1 from public.warehouses where parent_id = new.id) then
      raise exception 'المخزن ده بيمون مخازن تانية، فمينفعش يبقى فرعي';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists wh_parent on public.warehouses;
create trigger wh_parent before insert or update of parent_id on public.warehouses for each row execute function public.trg_wh_parent();

-- نوع حركة جديد: تحويل بين مخزنين
alter table public.stock_moves drop constraint if exists stock_moves_type_check;
alter table public.stock_moves add constraint stock_moves_type_check
  check (type in ('opening', 'receipt', 'load', 'unload', 'sale', 'bonus', 'tasting', 'gift', 'offer', 'return', 'count', 'purchase_return', 'transfer'));

-- قواعد الحركة:
--  • البضاعة من المورد بتدخل المخزن الرئيسي بس
--  • المندوب بيحمّل وبينزّل من مخزنه هو بس
create or replace function public.trg_stock_rules() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_parent uuid; v_rep_wh uuid; v_name text;
begin
  if new.type = 'receipt' and new.from_kind = 'supplier' and new.to_kind = 'warehouse' then
    select parent_id into v_parent from public.warehouses where id = new.to_id;
    if v_parent is not null then
      select name into v_name from public.warehouses where id = v_parent;
      raise exception 'المخزن ده فرعي وبياخد بضاعته من «%» بطلب تحويل. البضاعة الجديدة بتدخل المخزن الرئيسي.', v_name;
    end if;
  elsif new.type = 'load' and new.from_kind = 'warehouse' and new.to_kind = 'van' then
    select warehouse_id into v_rep_wh from public.profiles where id = new.to_id;
    if v_rep_wh is not null and v_rep_wh <> new.from_id then
      select name into v_name from public.warehouses where id = v_rep_wh;
      raise exception 'المندوب ده بيحمّل من «%» بس', v_name;
    end if;
  elsif new.type = 'unload' and new.from_kind = 'van' and new.to_kind = 'warehouse' then
    select warehouse_id into v_rep_wh from public.profiles where id = new.from_id;
    if v_rep_wh is not null and v_rep_wh <> new.to_id then
      select name into v_name from public.warehouses where id = v_rep_wh;
      raise exception 'بضاعة المندوب ده بترجع «%» بس', v_name;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists stock_rules on public.stock_moves;
create trigger stock_rules before insert on public.stock_moves for each row execute function public.trg_stock_rules();

-- طلب التحميل بيروح لمخزن المندوب نفسه (مهما اختار)
create or replace function public.request_load(p_warehouse uuid, p_items jsonb, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_prof public.profiles; v_items jsonb; v_id uuid; v_wh uuid;
begin
  select * into v_prof from public.profiles where id = auth.uid() and active and role = 'rep';
  if not found then raise exception 'طلب التحميل للمناديب بس'; end if;
  v_wh := coalesce(v_prof.warehouse_id, p_warehouse);
  if v_prof.warehouse_id is null and (select count(*) from public.warehouses where active) > 1 then
    raise exception 'الإدارة لسه ماحددتلكش مخزن. كلّمهم يحددوه من شاشة الموظفين.';
  end if;
  if not exists (select 1 from public.warehouses where id = v_wh and active) then raise exception 'مخزنك موقوف أو مش موجود. كلّم الإدارة.'; end if;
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
  values (v_prof.id, v_prof.name, v_wh, v_items, nullif(btrim(coalesce(p_note, '')), ''))
  returning id into v_id;
  return v_id;
end $$;

-- ============================ طلبات التحويل بين المخازن ============================
create table if not exists public.wh_transfers (
  id           uuid primary key default gen_random_uuid(),
  no           bigint generated always as identity,
  created_at   timestamptz not null default now(),
  from_wh      uuid not null references public.warehouses(id) on delete cascade,
  to_wh        uuid not null references public.warehouses(id) on delete cascade,
  items        jsonb not null default '[]'::jsonb,   -- المطلوب [{pid, name, packets, unit}]
  sent_items   jsonb,                                -- اللي اتبعت فعلاً [{pid, name, pieces}]
  note         text,
  keeper_note  text,
  status       text not null default 'pending' check (status in ('pending', 'sent', 'rejected', 'cancelled')),
  requested_by uuid references public.profiles(id) on delete set null,
  handled_by   uuid references public.profiles(id) on delete set null,
  updated_at   timestamptz not null default now(),
  check (from_wh <> to_wh)
);
create index if not exists wh_transfers_status on public.wh_transfers(status, created_at desc);

-- المخزن الفرعي يطلب من المخزن اللي بيمونه
create or replace function public.request_transfer(p_items jsonb, p_note text default null, p_to uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_to uuid := coalesce(p_to, public.my_warehouse()); v_from uuid; v_items jsonb; v_id uuid;
begin
  if not (public.is_admin() or public.is_keeper()) then raise exception 'غير مسموح'; end if;
  if v_to is null then raise exception 'اختار المخزن اللي محتاج البضاعة'; end if;
  if not public.can_manage_wh(v_to) then raise exception 'غير مسموح'; end if;
  select parent_id into v_from from public.warehouses where id = v_to and active;
  if v_from is null then raise exception 'المخزن ده رئيسي، البضاعة بتدخله من «إضافة بضاعة» مش بطلب'; end if;
  if exists (select 1 from public.wh_transfers where to_wh = v_to and status = 'pending') then
    raise exception 'فيه طلب لسه متنفذش للمخزن ده. استنى أو الغيه.';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('pid', q.pid, 'name', p.short, 'packets', trim_scale(q.packets), 'unit', p.unit_name) order by p.sort, p.id), '[]')
    into v_items
  from (select x->>'pid' as pid, sum((x->>'packets')::numeric) as packets from jsonb_array_elements(p_items) x group by 1) q
  join public.products p on p.id = q.pid where q.packets > 0;
  if jsonb_array_length(v_items) = 0 then raise exception 'اكتب الكمية لصنف واحد على الأقل'; end if;
  perform public.to_pieces(x->>'pid', (x->>'packets')::numeric) from jsonb_array_elements(v_items) x;
  insert into public.wh_transfers (from_wh, to_wh, items, note, requested_by)
  values (v_from, v_to, v_items, nullif(btrim(coalesce(p_note, '')), ''), auth.uid()) returning id into v_id;
  return v_id;
end $$;

-- المخزن الرئيسي يبعت (بطلب أو من غير طلب): البضاعة بتتخصم منه وتدخل الفرعي على طول
create or replace function public.send_transfer(p_from uuid, p_to uuid, p_items jsonb, p_request uuid default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare it record; v_have int; v_q int; v_short text; v_sent jsonb := '[]'; r public.wh_transfers; v_ok boolean;
begin
  if p_request is not null then
    select * into r from public.wh_transfers where id = p_request for update;
    if not found then raise exception 'الطلب مش موجود'; end if;
    if r.status <> 'pending' then raise exception 'الطلب ده اتقفل قبل كده'; end if;
    p_from := r.from_wh; p_to := r.to_wh;
  end if;
  if not public.can_manage_wh(p_from) then raise exception 'غير مسموح'; end if;
  -- التحويل بين المخزن الرئيسي والفرعي بتاعه بس (في الاتجاهين)
  select exists (select 1 from public.warehouses a join public.warehouses b on b.id = p_to
                  where a.id = p_from and a.active and b.active and (b.parent_id = a.id or a.parent_id = b.id)) into v_ok;
  if not v_ok then raise exception 'التحويل بيكون بين المخزن الرئيسي والفرعي اللي بيمونه بس'; end if;
  for it in select x->>'pid' as pid, sum(coalesce((x->>'packets')::numeric, 0)) as u, sum(coalesce((x->>'sachets')::numeric, 0)) as s
              from jsonb_array_elements(p_items) x group by 1 loop
    select short into v_short from public.products where id = it.pid;
    if v_short is null then raise exception 'صنف غير موجود'; end if;
    v_q := public.to_pieces(it.pid, it.u, it.s);
    continue when v_q <= 0;
    select qty into v_have from public.warehouse_stock where warehouse_id = p_from and product_id = it.pid for update;
    if coalesce(v_have, 0) < v_q then
      raise exception 'المخزن مش فيه كفاية من %: المطلوب % والمتاح %', v_short, public.fmt_pq(it.pid, v_q), public.fmt_pq(it.pid, coalesce(v_have, 0));
    end if;
    update public.warehouse_stock set qty = qty - v_q where warehouse_id = p_from and product_id = it.pid;
    insert into public.warehouse_stock (warehouse_id, product_id, qty) values (p_to, it.pid, v_q)
    on conflict (warehouse_id, product_id) do update set qty = public.warehouse_stock.qty + excluded.qty;
    insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, request_id, by_user, note)
    values ('transfer', it.pid, v_q, 'warehouse', p_from, 'warehouse', p_to, p_request, auth.uid(), nullif(btrim(coalesce(p_note, '')), ''));
    v_sent := v_sent || jsonb_build_object('pid', it.pid, 'name', v_short, 'pieces', v_q);
  end loop;
  if jsonb_array_length(v_sent) = 0 then raise exception 'اكتب الكمية اللي هتتبعت'; end if;
  if p_request is not null then
    update public.wh_transfers set status = 'sent', sent_items = v_sent, keeper_note = nullif(btrim(coalesce(p_note, '')), ''),
      handled_by = auth.uid(), updated_at = now() where id = p_request;
  else
    insert into public.wh_transfers (from_wh, to_wh, items, sent_items, status, keeper_note, requested_by, handled_by)
    values (p_from, p_to, '[]'::jsonb, v_sent, 'sent', nullif(btrim(coalesce(p_note, '')), ''), auth.uid(), auth.uid());
  end if;
end $$;

-- رفض (من المخزن الرئيسي) أو إلغاء (من اللي طلب)
create or replace function public.close_transfer(p_id uuid, p_status text, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare r public.wh_transfers;
begin
  select * into r from public.wh_transfers where id = p_id for update;
  if not found then raise exception 'الطلب مش موجود'; end if;
  if r.status <> 'pending' then raise exception 'الطلب ده اتقفل قبل كده'; end if;
  if p_status = 'rejected' then
    if not public.can_manage_wh(r.from_wh) then raise exception 'غير مسموح'; end if;
    if nullif(btrim(coalesce(p_note, '')), '') is null then raise exception 'اكتب سبب الرفض'; end if;
  elsif p_status = 'cancelled' then
    if not public.can_manage_wh(r.to_wh) then raise exception 'غير مسموح'; end if;
  else raise exception 'حالة غير صحيحة';
  end if;
  update public.wh_transfers set status = p_status, keeper_note = nullif(btrim(coalesce(p_note, '')), ''), handled_by = auth.uid(), updated_at = now()
   where id = p_id;
end $$;

-- ============================ الصلاحيات ============================
alter table public.wh_transfers enable row level security;
drop policy if exists wh_transfers_select on public.wh_transfers;
create policy wh_transfers_select on public.wh_transfers for select to authenticated
  using (public.is_admin() or public.is_accountant() or public.can_manage_wh(from_wh) or public.can_manage_wh(to_wh));
revoke all on public.wh_transfers from anon;
grant select on public.wh_transfers to authenticated;

revoke all on function public.trg_wh_parent(), public.trg_stock_rules() from public, anon, authenticated;
revoke all on function public.request_transfer(jsonb, text, uuid), public.send_transfer(uuid, uuid, jsonb, uuid, text),
  public.close_transfer(uuid, text, text), public.request_load(uuid, jsonb, text) from public, anon;
grant execute on function public.request_transfer(jsonb, text, uuid), public.send_transfer(uuid, uuid, jsonb, uuid, text),
  public.close_transfer(uuid, text, text), public.request_load(uuid, jsonb, text) to authenticated;

do $$ begin
  alter publication supabase_realtime add table public.wh_transfers;
exception when duplicate_object then null; when undefined_object then null; end $$;

-- تم ✔

-- =====================================================================
-- ===================== (17) دخول الدعم الفني =====================
-- =====================================================================
--  تحديث 17: دخول الدعم الفني (مزوّد النظام) كأدمن من لوحة المزوّد من غير كلمة سر
--  الشركة بتوافق على ده في العقد. كل اللي بيعمله الدعم بيتسجل في «سجل التعديلات» باسم «الدعم الفني».
--  آمن يتشغل أكتر من مرة، ومحتاج 12 (لوحة المزوّد) قبله
-- =====================================================================

-- رابط الدخول بيشتغل مرة واحدة وفي خلال 3 دقايق بس
create table if not exists public.support_access (
  id         int primary key default 1 check (id = 1),
  expires_at timestamptz,
  used       boolean not null default true,
  last_login timestamptz,
  logins     integer not null default 0
);
insert into public.support_access (id) values (1) on conflict (id) do nothing;
alter table public.support_access enable row level security;
revoke all on public.support_access from public, anon, authenticated;

-- حساب الدعم مايتحسبش من عدد المستخدمين في الباقة
create or replace function public.active_users() returns integer
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.profiles where active and username <> 'support';
$$;
create or replace function public.guard_user_limit() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_max int; v_n int;
begin
  if not new.active or new.username = 'support' then return new; end if;
  if tg_op = 'UPDATE' and old.active then return new; end if;
  select max_users into v_max from public.license where id = 1;
  if v_max is null then return new; end if;
  select count(*) into v_n from public.profiles where active and id <> new.id and username <> 'support';
  if v_n >= v_max then
    raise exception 'وصلت للحد الأقصى للمستخدمين في باقتك (% مستخدم). وقّف مستخدم مش محتاجه، أو كلّم مزوّد النظام عشان تزوّد العدد', v_max;
  end if;
  return new;
end $$;

-- المزوّد يطلب رابط دخول (محمي بكلمة سر المزوّد)
create or replace function public.vendor_support_login(p_secret text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_err text; v_tok text := encode(extensions.gen_random_bytes(24), 'hex'); v_id uuid;
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then return jsonb_build_object('error', v_err); end if;
  select id into v_id from public.profiles where username = 'support';
  if v_id is null then
    v_id := public._create_login('support', v_tok);
    insert into public.profiles (id, role, name, username, active) values (v_id, 'admin', 'الدعم الفني (مزوّد النظام)', 'support', true);
  else
    update auth.users set encrypted_password = extensions.crypt(v_tok, extensions.gen_salt('bf')), banned_until = null, updated_at = now() where id = v_id;
    update public.profiles set role = 'admin', active = true where id = v_id;
  end if;
  update public.support_access set expires_at = now() + interval '3 minutes', used = false where id = 1;
  return jsonb_build_object('token', v_tok, 'username', 'support');
end $$;

-- أول ما الدعم يدخل: كلمة السر بتتغير لحاجة عشوائية محدش يعرفها (الرابط مايشتغلش تاني)
create or replace function public.support_burn()
returns text language plpgsql security definer set search_path = public, extensions as $$
declare a public.support_access; v_ok boolean;
begin
  if coalesce((select username from public.profiles where id = auth.uid()), '') <> 'support' then return 'not_support'; end if;
  select * into a from public.support_access where id = 1 for update;
  v_ok := not a.used and a.expires_at > now();
  update auth.users set encrypted_password = extensions.crypt(encode(extensions.gen_random_bytes(24), 'hex'), extensions.gen_salt('bf')), updated_at = now()
   where id = auth.uid();
  update public.support_access set used = true, last_login = case when v_ok then now() else last_login end,
    logins = logins + case when v_ok then 1 else 0 end where id = 1;
  return case when v_ok then 'ok' else 'expired' end;
end $$;

revoke all on function public.vendor_support_login(text), public.support_burn() from public, anon, authenticated;
grant execute on function public.vendor_support_login(text) to anon, authenticated;
grant execute on function public.support_burn() to authenticated;
revoke all on function public.guard_user_limit() from public, anon, authenticated;
revoke all on function public.active_users() from public, anon;
grant execute on function public.active_users() to authenticated;

-- تم ✔


-- تم ✔ — ادخل التطبيق بـ admin / admin123


-- ===== 18_security.sql =====
-- 18_security.sql — تقوية الأمان (آمن تشغّله أكتر من مرة)
-- 1) الزائر (anon) مايلمسش أي جدول خالص — بيستعمل الدوال العامة بس
-- 2) الزائر مايشغّلش غير الدوال العامة المقصودة
-- 3) تكلفة البضاعة (stock_value / unit_cost_piece) مش متاحة للمندوب
-- 4) شعار الشركة: صور بس (من غير SVG)

-- 1) الجداول
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on sequences from anon;

-- 2) الدوال: نشيل التشغيل من anon و public، ونرجّعه للمستخدم المسجّل لو كان عنده
do $$
declare f record; v_auth boolean;
  v_public text[] := array['get_public_info','get_maintenance','get_landing','submit_lead',
    'vendor_status','vendor_update','vendor_backup','vendor_change_secret','vendor_set_user_active','vendor_support_login'];
begin
  for f in select p.oid, p.oid::regprocedure::text sig, p.proname from pg_proc p
           where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' loop
    v_auth := has_function_privilege('authenticated', f.oid, 'execute');
    if f.proname = any (v_public) then
      execute format('grant execute on function %s to anon, authenticated', f.sig);
    else
      execute format('revoke all on function %s from public, anon', f.sig);
      if v_auth then execute format('grant execute on function %s to authenticated', f.sig); end if;
    end if;
  end loop;
end $$;
alter default privileges in schema public revoke execute on functions from public, anon;

-- 3) التكلفة: بتتحسب جوه الدوال بس، مش من الموبايل
do $$ begin
  if to_regprocedure('public.stock_value()') is not null then
    revoke all on function public.stock_value() from public, anon, authenticated; end if;
  if to_regprocedure('public.unit_cost_piece(text)') is not null then
    revoke all on function public.unit_cost_piece(text) from public, anon, authenticated; end if;
end $$;

-- 4) الشعار
update storage.buckets set allowed_mime_types = array['image/png','image/jpeg','image/webp'] where id = 'branding';


-- ===== 19_speed.sql =====
-- 19_speed.sql — فهارس (Index) عشان البحث مايلفّش على الجدول كله
-- آمن تشغّله أكتر من مرة، ومابيغيّرش أي بيانات

-- البيانات اللي بتتحمّل بالتاريخ (آخر 400 يوم) + اللي المندوب بيشوفه بتاعه بس
create index if not exists customer_payments_rep_created on public.customer_payments (rep_id, created_at desc);
create index if not exists customer_payments_created     on public.customer_payments (created_at desc);
create index if not exists cash_handovers_rep_created    on public.cash_handovers (rep_id, created_at desc);
create index if not exists cash_handovers_created        on public.cash_handovers (created_at desc);
create index if not exists sales_returns_rep_created     on public.sales_returns (rep_id, created_at desc);
create index if not exists sales_returns_created         on public.sales_returns (created_at desc);
create index if not exists invoice_edit_req_rep_created  on public.invoice_edit_requests (rep_id, created_at desc);
create index if not exists invoice_edit_req_created      on public.invoice_edit_requests (created_at desc);
create index if not exists load_requests_rep_created     on public.load_requests (rep_id, created_at desc);
create index if not exists load_requests_created         on public.load_requests (created_at desc);
create index if not exists shifts_started                on public.shifts (started_at desc);
create index if not exists wh_transfers_created          on public.wh_transfers (created_at desc);
create index if not exists day_closings_day              on public.day_closings (day desc);
create index if not exists emp_advances_emp_date         on public.emp_advances (employee_id, date desc);
create index if not exists emp_advances_date             on public.emp_advances (date desc);
create index if not exists payroll_month                 on public.payroll (month desc);
create index if not exists stock_moves_created           on public.stock_moves (created_at desc);
create index if not exists stock_moves_product           on public.stock_moves (product_id, created_at desc);

-- الربط بين الجداول (التقارير والأرصدة والصلاحيات)
create index if not exists invoice_items_product         on public.invoice_items (product_id);
create index if not exists customers_created_by          on public.customers (created_by);
create index if not exists treasury_tx_box               on public.treasury_tx (box_id, date desc);
create index if not exists treasury_tx_box_to            on public.treasury_tx (box_to) where box_to is not null;
create index if not exists treasury_tx_category          on public.treasury_tx (category_id);
create index if not exists treasury_tx_rep               on public.treasury_tx (rep_id) where rep_id is not null;
create index if not exists customer_payments_account     on public.customer_payments (account_id);
create index if not exists cash_handovers_account        on public.cash_handovers (account_id);
create index if not exists calls_invoice                 on public.calls (invoice_id) where invoice_id is not null;
create index if not exists profiles_warehouse            on public.profiles (warehouse_id);
create index if not exists batches_product               on public.batches (product_id);

-- تحديث إحصائيات الجداول عشان Postgres يختار الفهرس الصح
analyze;


-- ===== 20_vendor_users.sql =====
-- =====================================================================
--  20 — إدارة يوزرات الشركة من لوحة hacket + حسابات الديمو
--  يتشغّل في مشروع كل شركة (مرة واحدة، وآمن تشغّله تاني)
--  كل الدوال محمية بكلمة سر المزوّد (vendor_check) زي باقي دوال لوحة المزوّد
-- =====================================================================

-- حسابات الديمو: يوزر أدمن مؤقت بتاريخ انتهاء
create table if not exists public.demo_accounts (
  user_id    uuid primary key references public.profiles(id) on delete cascade,
  label      text,
  phone      text,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
alter table public.demo_accounts enable row level security;
revoke all on public.demo_accounts from anon, authenticated;

-- الديمو اللي خلص ميعاده يتقفل فوراً (حتى قبل ما حد يقفله)
create or replace function public.is_active_user() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p where p.id = auth.uid() and p.active)
     and not exists (select 1 from public.demo_accounts d where d.user_id = auth.uid() and d.expires_at < now());
$$;
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin' and active)
     and not exists (select 1 from public.demo_accounts d where d.user_id = auth.uid() and d.expires_at < now());
$$;

-- يقفل حسابات الديمو المنتهية (بتتنادى من لوحة المزوّد، ومن الجدولة لو متاحة)
create or replace function public.demo_expire() returns integer
language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  update public.profiles p set active = false
   where p.active and exists (select 1 from public.demo_accounts d where d.user_id = p.id and d.expires_at < now());
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.demo_expire() from public, anon, authenticated;

-- عدد الأدمن الشغالين (من غير الدعم الفني والديمو المنتهي)
create or replace function public._active_admins(p_except uuid default null) returns integer
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.profiles p
   where p.role = 'admin' and p.active and p.username <> 'support' and p.id is distinct from p_except
     and not exists (select 1 from public.demo_accounts d where d.user_id = p.id and d.expires_at < now());
$$;
revoke all on function public._active_admins(uuid) from public, anon, authenticated;

-- يطرد اليوزر من كل الأجهزة (بعد تغيير كلمة السر أو الإيقاف)
create or replace function public._kick_sessions(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  begin delete from auth.refresh_tokens where user_id = p_user::text; exception when others then null; end;
  begin delete from auth.sessions where user_id = p_user; exception when others then null; end;
end $$;
revoke all on function public._kick_sessions(uuid) from public, anon, authenticated;

-- حالة الشركة للوحة المزوّد: نفس اللي قبل + المخازن والديمو وبيانات اليوزر الكاملة
create or replace function public.vendor_status(p_secret text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.license; v jsonb; v_err text;
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then return jsonb_build_object('error', v_err); end if;
  perform public.demo_expire();
  select * into l from public.license where id = 1;
  select jsonb_build_object(
    'license', jsonb_build_object('plan', l.plan, 'trialUntil', l.trial_until, 'paidUntil', l.paid_until, 'graceDays', l.grace_days,
      'maxUsers', l.max_users, 'planName', l.plan_name, 'price', l.price, 'clientName', l.client_name, 'vendorName', l.vendor_name,
      'vendorPhone', l.vendor_phone, 'suspendMessage', l.suspend_message, 'notice', l.notice, 'features', l.features,
      'overdueAction', l.overdue_action, 'locked', public.license_locked(), 'readOnly', public.license_readonly(), 'updatedAt', l.updated_at),
    'company', (select company_name from public.app_settings where id = 1),
    'users', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'username', p.username, 'role', p.role, 'active', p.active,
                'phone', p.phone, 'warehouseId', p.warehouse_id, 'lastSignIn', u.last_sign_in_at,
                'demoUntil', d.expires_at, 'demoLabel', d.label, 'demoPhone', d.phone)
                order by p.active desc, p.role, p.name), '[]'::jsonb)
                from public.profiles p left join auth.users u on u.id = p.id left join public.demo_accounts d on d.user_id = p.id
               where p.username <> 'support'),
    'warehouses', (select coalesce(jsonb_agg(jsonb_build_object('id', w.id, 'name', w.name) order by w.created_at), '[]'::jsonb)
                     from public.warehouses w where w.active),
    'activeUsers', public.active_users(),
    'activeAdmins', public._active_admins(null),
    'customers', (select count(*) from public.customers),
    'invoices30', (select count(*) from public.invoices where created_at > now() - interval '30 days'),
    'sales30', (select coalesce(sum(total), 0) from public.invoices where created_at > now() - interval '30 days'),
    'invoicesAll', (select count(*) from public.invoices),
    'lastInvoice', (select max(created_at) from public.invoices),
    'lastSignIn', (select max(u.last_sign_in_at) from auth.users u join public.profiles p on p.id = u.id),
    'dbBytes', pg_database_size(current_database()),
    'schema', 20,
    'now', now()) into v;
  return v;
end $$;

-- إضافة أو تعديل يوزر من لوحة المزوّد
-- p: {"id": null للجديد, "username", "name", "phone", "role", "warehouseId", "active", "password"}
create or replace function public.vendor_user_save(p_secret text, p jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_err text; v_id uuid := nullif(p->>'id', '')::uuid; v_old public.profiles;
  v_user text := lower(btrim(coalesce(p->>'username', '')));
  v_role text := nullif(p->>'role', '');
  v_pass text := nullif(p->>'password', '');
  v_wh uuid := nullif(p->>'warehouseId', '')::uuid;
  v_active boolean := coalesce((p->>'active')::boolean, true);
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then return jsonb_build_object('error', v_err); end if;
  if v_role is not null and v_role not in ('admin', 'rep', 'keeper', 'accountant', 'callcenter') then raise exception 'نوع الحساب غير صحيح'; end if;
  if v_pass is not null and length(v_pass) < 6 then raise exception 'كلمة السر لازم تكون 6 حروف أو أرقام على الأقل'; end if;
  if v_wh is not null and not exists (select 1 from public.warehouses where id = v_wh) then raise exception 'المخزن غير موجود'; end if;

  if v_id is null then
    if v_user !~ '^[a-z0-9._-]{3,30}$' then raise exception 'اسم المستخدم: حروف إنجليزي صغيرة وأرقام فقط (3 حروف على الأقل)'; end if;
    if v_user = 'support' then raise exception 'الاسم ده محجوز'; end if;
    if exists (select 1 from public.profiles where username = v_user) then raise exception 'اسم المستخدم مستخدم بالفعل'; end if;
    if v_pass is null then raise exception 'اكتب كلمة سر'; end if;
    if nullif(btrim(p->>'name'), '') is null then raise exception 'اكتب الاسم'; end if;
    v_role := coalesce(v_role, 'rep');
    if v_role = 'rep' and v_wh is null and (select count(*) from public.warehouses where active) > 1 then
      raise exception 'اختار مخزن المندوب';
    end if;
    v_id := public._create_login(v_user, v_pass);
    insert into public.profiles (id, role, name, username, phone, active, warehouse_id)
    values (v_id, v_role, btrim(p->>'name'), v_user, nullif(btrim(p->>'phone'), ''), v_active,
            case when v_role = 'rep' then coalesce(v_wh, (select id from public.warehouses where active order by created_at limit 1)) else v_wh end);
  else
    select * into v_old from public.profiles where id = v_id;
    if not found then raise exception 'اليوزر غير موجود'; end if;
    if v_old.username = 'support' then raise exception 'حساب الدعم الفني مايتعدّلش من هنا'; end if;
    if p ? 'username' then
      if v_user !~ '^[a-z0-9._-]{3,30}$' then raise exception 'اسم المستخدم: حروف إنجليزي صغيرة وأرقام فقط (3 حروف على الأقل)'; end if;
      if v_user = 'support' then raise exception 'الاسم ده محجوز'; end if;
      if exists (select 1 from public.profiles where username = v_user and id <> v_id) then raise exception 'اسم المستخدم مستخدم بالفعل'; end if;
    else
      v_user := v_old.username;
    end if;
    -- لازم يفضل أدمن واحد شغال على الأقل
    if v_old.role = 'admin' and v_old.active
       and (coalesce(v_role, v_old.role) <> 'admin' or not coalesce((p->>'active')::boolean, v_old.active))
       and public._active_admins(v_id) < 1 then
      raise exception 'لازم يفضل أدمن واحد شغال على الأقل في الشركة';
    end if;
    update public.profiles set
      username     = v_user,
      name         = coalesce(nullif(btrim(p->>'name'), ''), name),
      phone        = case when p ? 'phone' then nullif(btrim(p->>'phone'), '') else phone end,
      role         = coalesce(v_role, role),
      warehouse_id = case when p ? 'warehouseId' then v_wh else warehouse_id end,
      active       = case when p ? 'active' then v_active else active end
    where id = v_id;
    if v_user <> v_old.username then
      update auth.users set email = v_user || '@coffee.local', updated_at = now() where id = v_id;
      update auth.identities set identity_data = identity_data || jsonb_build_object('email', v_user || '@coffee.local')
       where user_id = v_id and provider = 'email';
    end if;
    if v_pass is not null then
      update auth.users set encrypted_password = extensions.crypt(v_pass, extensions.gen_salt('bf')), updated_at = now() where id = v_id;
    end if;
    if v_pass is not null or (p ? 'active' and not v_active) then perform public._kick_sessions(v_id); end if;
  end if;
  return public.vendor_status(p_secret) || jsonb_build_object('savedId', v_id);
end $$;

-- إيقاف/تشغيل أي يوزر (حتى الأدمن، بشرط يفضل أدمن شغال)
create or replace function public.vendor_set_user_active(p_secret text, p_user uuid, p_active boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  return public.vendor_user_save(p_secret, jsonb_build_object('id', p_user, 'active', p_active));
end $$;

-- ديمو جديد: يوزر أدمن مؤقت، وبيرجع اسم الدخول وكلمة السر مرة واحدة
create or replace function public.vendor_demo_create(p_secret text, p_label text, p_phone text, p_days integer, p_password text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_err text; v_user text; v_id uuid; v_until timestamptz; i int := 0;
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then return jsonb_build_object('error', v_err); end if;
  if nullif(btrim(p_label), '') is null then raise exception 'اكتب اسم العميل أو الشركة'; end if;
  if p_days is null or p_days < 1 or p_days > 60 then raise exception 'مدة الديمو من 1 لـ 60 يوم'; end if;
  if length(coalesce(p_password, '')) < 8 then raise exception 'كلمة السر قصيرة'; end if;
  perform public.demo_expire();
  loop
    v_user := 'demo' || lpad((floor(random() * 10000))::int::text, 4, '0');
    exit when not exists (select 1 from public.profiles where username = v_user);
    i := i + 1; if i > 50 then raise exception 'جرّب تاني'; end if;
  end loop;
  v_until := now() + make_interval(days => p_days);
  v_id := public._create_login(v_user, p_password);
  insert into public.profiles (id, role, name, username, phone, active)
  values (v_id, 'admin', 'ديمو — ' || btrim(p_label), v_user, nullif(btrim(p_phone), ''), true);
  insert into public.demo_accounts (user_id, label, phone, expires_at) values (v_id, btrim(p_label), nullif(btrim(p_phone), ''), v_until);
  return jsonb_build_object('username', v_user, 'expiresAt', v_until, 'status', public.vendor_status(p_secret));
end $$;

-- تمديد ديمو أو إنهاؤه (p_days = 0 ينهيه دلوقتي)
create or replace function public.vendor_demo_extend(p_secret text, p_user uuid, p_days integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_err text;
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then return jsonb_build_object('error', v_err); end if;
  if not exists (select 1 from public.demo_accounts where user_id = p_user) then raise exception 'ده مش حساب ديمو'; end if;
  if p_days is null or p_days < 0 or p_days > 60 then raise exception 'المدة من 0 لـ 60 يوم'; end if;
  if p_days = 0 then
    update public.demo_accounts set expires_at = now() where user_id = p_user;
    update public.profiles set active = false where id = p_user;
    perform public._kick_sessions(p_user);
  else
    update public.demo_accounts set expires_at = greatest(expires_at, now()) + make_interval(days => p_days) where user_id = p_user;
    update public.profiles set active = true where id = p_user;
  end if;
  return public.vendor_status(p_secret);
end $$;

-- الصلاحيات: لوحة المزوّد بتنادي الدوال دي من غير تسجيل دخول، والحماية بكلمة السر
revoke all on function public.vendor_status(text), public.vendor_user_save(text, jsonb), public.vendor_set_user_active(text, uuid, boolean),
  public.vendor_demo_create(text, text, text, integer, text), public.vendor_demo_extend(text, uuid, integer) from public;
grant execute on function public.vendor_status(text), public.vendor_user_save(text, jsonb), public.vendor_set_user_active(text, uuid, boolean),
  public.vendor_demo_create(text, text, text, integer, text), public.vendor_demo_extend(text, uuid, integer) to anon, authenticated;
revoke all on function public.is_active_user(), public.is_admin() from public, anon;
grant execute on function public.is_active_user(), public.is_admin() to authenticated;

-- قفل الديمو المنتهي كل ساعة (لو الجدولة pg_cron متاحة في المشروع)
do $$ begin
  create extension if not exists pg_cron;
  perform cron.unschedule(jobid) from cron.job where jobname = 'demo_expire';
  perform cron.schedule('demo_expire', '7 * * * *', 'select public.demo_expire()');
exception when others then null; end $$;

-- تم ✔


-- ===================== (21) الموارد البشرية (HR) =====================
-- =====================================================================
--  (21) مديول الموارد البشرية (HR)
--  حساب «موارد بشرية» • ملف الموظف الكامل والمستندات • الشيفتات • الإجازات الرسمية • طلبات الإجازة والأرصدة
--  الإضافي • البدلات • التأمينات وضريبة كسب العمل • السلف بالأقساط • المرتب بالأيام • الصرف الجماعي وقسيمة المرتب
--  حضور الموظفين من الموبايل بالموقع • صفحة الموظف • تقييم الأداء
--  شغّله مرة واحدة في Supabase → SQL Editor → Run (آمن ويتشغل أكتر من مرة، محتاج 20 قبله)
-- =====================================================================

-- ============================ الحساب الجديد: موارد بشرية ============================
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('admin', 'rep', 'keeper', 'accountant', 'callcenter', 'hr'));

create or replace function public.is_hr() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'hr' and active) and public.is_active_user();
$$;
-- مين يشتغل في الـ HR: الأدمن والمحاسب وموظف الموارد البشرية
create or replace function public.can_hr() returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_admin() or public.is_accountant() or public.is_hr();
$$;

-- الدوال اللي بتعمل/بتعدّل المستخدمين تقبل النوع الجديد (بنعدّل القايمة جوه الدالة نفسها من غير ما نعيد كتابتها)
do $$
declare f text; d text;
begin
  foreach f in array array['public.admin_create_user(text,text,text,text,numeric,numeric,text[],boolean,text,uuid)',
                           'public.admin_update_user(uuid,text,text,text,text,numeric,numeric,text[],boolean,text,uuid)',
                           'public.vendor_user_save(text,jsonb)'] loop
    if to_regprocedure(f) is null then continue; end if;
    d := pg_get_functiondef(to_regprocedure(f));
    if position($q$'hr'$q$ in d) = 0 then
      d := replace(d, $q$'accountant', 'callcenter'$q$, $q$'accountant', 'callcenter', 'hr'$q$);
      execute d;
    end if;
  end loop;
  if to_regprocedure('public.trg_profile_employee()') is not null then
    d := pg_get_functiondef('public.trg_profile_employee()'::regprocedure);
    if position($q$'موارد بشرية'$q$ in d) = 0 then
      d := replace(d, $q$when 'callcenter' then 'موظف اتصال' end$q$, $q$when 'callcenter' then 'موظف اتصال' when 'hr' then 'موارد بشرية' end$q$);
      execute d;
    end if;
  end if;
end $$;

-- ============================ الإعدادات ============================
alter table public.app_settings
  add column if not exists hr_can_pay         boolean not null default false,          -- موظف الـ HR يقدر يصرف المرتبات والسلف من الخزنة
  add column if not exists annual_leave_days  integer not null default 21 check (annual_leave_days between 0 and 60),
  add column if not exists casual_leave_days  integer not null default 6 check (casual_leave_days between 0 and 30),
  add column if not exists work_hours_day     numeric(4,2) not null default 8 check (work_hours_day between 1 and 16),
  add column if not exists ot_rate            numeric(4,2) not null default 1.35 check (ot_rate between 1 and 5),
  add column if not exists ins_emp_pct        numeric(5,2) not null default 11 check (ins_emp_pct between 0 and 50),
  add column if not exists ins_co_pct         numeric(5,2) not null default 18.75 check (ins_co_pct between 0 and 50),
  add column if not exists tax_brackets       jsonb not null default '[]'::jsonb,       -- [{"upTo": 40000, "pct": 0}, ...] سنوي، آخر شريحة upTo = null
  add column if not exists tax_exemption      numeric(12,2) not null default 0,         -- الإعفاء الشخصي السنوي
  add column if not exists checkin_radius     integer not null default 200 check (checkin_radius between 20 and 5000),
  add column if not exists hr_sites           jsonb not null default '[]'::jsonb;       -- أماكن الشغل للحضور بالموبايل [{"name","lat","lng"}]

-- ============================ الشيفتات ============================
create table if not exists public.work_shifts (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  start_time  time not null default '09:00',
  end_time    time not null default '17:00',
  grace       integer not null default 15 check (grace >= 0),
  off_days    int[],                         -- فاضي = نفس راحة الشركة
  active      boolean not null default true,
  created_at  timestamptz not null default now()
);

-- ============================ ملف الموظف ============================
alter table public.employees
  add column if not exists hired_on         date,
  add column if not exists left_on          date,
  add column if not exists national_id      text,
  add column if not exists birth_date       date,
  add column if not exists address          text,
  add column if not exists emergency        text,
  add column if not exists pay_method       text not null default 'cash',
  add column if not exists pay_account      text,
  add column if not exists contract_type    text not null default 'permanent',
  add column if not exists contract_end     date,
  add column if not exists shift_id         uuid references public.work_shifts(id) on delete set null,
  add column if not exists att_mode         text,                                   -- shift (المندوب) / checkin (من الموبايل) / manual
  add column if not exists insured          boolean not null default false,
  add column if not exists insurance_salary numeric(12,2),
  add column if not exists allowances       jsonb not null default '[]'::jsonb,     -- [{"name":"انتقالات","amount":500}]
  add column if not exists annual_leave     integer,                                -- فاضي = حسب الإعدادات
  add column if not exists monthly_tax      numeric(12,2);                          -- فاضي = يتحسب من الشرايح
do $$ begin
  alter table public.employees add constraint employees_pay_method_check check (pay_method in ('cash', 'bank', 'wallet'));
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.employees add constraint employees_contract_check check (contract_type in ('permanent', 'temporary', 'part_time', 'trainee'));
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.employees add constraint employees_att_mode_check check (att_mode is null or att_mode in ('shift', 'checkin', 'manual'));
exception when duplicate_object then null; end $$;
update public.employees set hired_on = (created_at at time zone 'Africa/Cairo')::date where hired_on is null;
alter table public.employees alter column hired_on set default public.cairo_today();
update public.employees e set left_on = coalesce((select max(day) from public.attendance a where a.employee_id = e.id), (e.created_at at time zone 'Africa/Cairo')::date)
 where not e.active and e.left_on is null;

-- طريقة الحضور: المندوب من «بدء العمل»، والباقي يدوي لحد ما الـ HR يغيّرها
create or replace function public.hr_att_mode(p_emp uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce(e.att_mode, case when p.role = 'rep' then 'shift' else 'manual' end)
    from public.employees e left join public.profiles p on p.id = e.profile_id where e.id = p_emp;
$$;

-- الموظف لما يبطّل: يتسجل تاريخ تركه للشغل لوحده (عشان آخر مرتب يتحسب بالأيام وميختفيش)
create or replace function public.trg_employee_left() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and old.active and not new.active and new.left_on is null then new.left_on := public.cairo_today(); end if;
  if tg_op = 'UPDATE' and not old.active and new.active and new.left_on is not null and new.left_on <= public.cairo_today() then new.left_on := null; end if;
  return new;
end $$;
drop trigger if exists employee_left on public.employees;
create trigger employee_left before update on public.employees for each row execute function public.trg_employee_left();

-- ============================ الإجازات الرسمية ============================
create table if not exists public.hr_holidays (
  day  date primary key,
  name text not null
);
insert into public.hr_holidays (day, name) values
  ('2026-01-07', 'عيد الميلاد المجيد'), ('2026-01-25', 'عيد الشرطة وثورة 25 يناير'), ('2026-04-25', 'عيد تحرير سيناء'),
  ('2026-05-01', 'عيد العمال'), ('2026-06-30', 'ذكرى 30 يونيو'), ('2026-07-23', 'عيد ثورة 23 يوليو'), ('2026-10-06', 'عيد القوات المسلحة'),
  ('2027-01-07', 'عيد الميلاد المجيد'), ('2027-01-25', 'عيد الشرطة وثورة 25 يناير'), ('2027-04-25', 'عيد تحرير سيناء'),
  ('2027-05-01', 'عيد العمال'), ('2027-06-30', 'ذكرى 30 يونيو'), ('2027-07-23', 'عيد ثورة 23 يوليو'), ('2027-10-06', 'عيد القوات المسلحة')
on conflict (day) do nothing;

-- ============================ الحضور: بيانات زيادة ============================
alter table public.attendance
  add column if not exists leave_kind text,
  add column if not exists leave_id   uuid,
  add column if not exists in_lat  double precision, add column if not exists in_lng  double precision,
  add column if not exists out_lat double precision, add column if not exists out_lng double precision;
alter table public.attendance drop constraint if exists attendance_source_check;
alter table public.attendance add constraint attendance_source_check check (source in ('shift', 'manual', 'checkin', 'leave'));

-- ============================ طلبات الإجازة ============================
create sequence if not exists public.leave_no_seq start 1;
create table if not exists public.leave_requests (
  id            uuid primary key default gen_random_uuid(),
  no            bigint not null unique default nextval('public.leave_no_seq'),
  employee_id   uuid not null references public.employees(id) on delete cascade,
  kind          text not null check (kind in ('annual', 'casual', 'sick', 'unpaid', 'other')),
  from_day      date not null,
  to_day        date not null,
  days          numeric(5,1) not null default 0,
  reason        text,
  status        text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'cancelled')),
  requested_by  uuid references public.profiles(id) on delete set null,
  decided_by    uuid references public.profiles(id) on delete set null,
  decided_at    timestamptz,
  decision_note text,
  created_at    timestamptz not null default now(),
  check (to_day >= from_day)
);
create index if not exists leave_requests_emp on public.leave_requests(employee_id, from_day desc);

-- ============================ الإضافي ============================
create table if not exists public.overtime (
  id          uuid primary key default gen_random_uuid(),
  employee_id uuid not null references public.employees(id) on delete cascade,
  day         date not null,
  hours       numeric(5,2) not null check (hours > 0 and hours <= 24),
  rate        numeric(4,2) not null default 1.35,
  amount      numeric(12,2) not null default 0,
  note        text,
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now()
);
create index if not exists overtime_emp_day on public.overtime(employee_id, day);

-- ============================ المستندات والتقييم ============================
create table if not exists public.emp_docs (
  id          uuid primary key default gen_random_uuid(),
  employee_id uuid not null references public.employees(id) on delete cascade,
  title       text not null,
  path        text not null,
  expires_on  date,
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now()
);
create table if not exists public.emp_reviews (
  id          uuid primary key default gen_random_uuid(),
  employee_id uuid not null references public.employees(id) on delete cascade,
  month       date not null,
  score       integer not null check (score between 1 and 5),
  strengths   text,
  improve     text,
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now(),
  unique (employee_id, month)
);

-- ============================ السلف بالأقساط + تفاصيل المرتب ============================
alter table public.emp_advances add column if not exists installment numeric(12,2) check (installment is null or installment > 0);
alter table public.payroll
  add column if not exists allowances numeric(12,2) not null default 0,
  add column if not exists overtime   numeric(12,2) not null default 0,
  add column if not exists insurance  numeric(12,2) not null default 0,
  add column if not exists ins_company numeric(12,2) not null default 0,
  add column if not exists tax        numeric(12,2) not null default 0,
  add column if not exists days_paid  numeric(5,1),
  add column if not exists details    jsonb not null default '{}'::jsonb;

-- ============================ حسابات التأمينات والضريبة ============================
do $$
declare g_liab uuid; g_exp uuid;
begin
  select parent_id into g_liab from public.accounts where sys = 'comm_payable';
  select parent_id into g_exp from public.accounts where sys = 'salaries';
  if g_liab is null or g_exp is null then return; end if;
  if not exists (select 1 from public.accounts where sys = 'ins_payable') then
    insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_liab), 'التأمينات الاجتماعية المستحقة', 'liability', g_liab, 'ins_payable');
  end if;
  if not exists (select 1 from public.accounts where sys = 'payroll_tax') then
    insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_liab), 'ضريبة كسب العمل المستحقة', 'liability', g_liab, 'payroll_tax');
  end if;
  if not exists (select 1 from public.accounts where sys = 'ins_exp') then
    insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_exp), 'حصة الشركة في التأمينات', 'expense', g_exp, 'ins_exp');
  end if;
end $$;

-- ============================ الصلاحيات (RLS) ============================
alter table public.work_shifts enable row level security;
alter table public.hr_holidays enable row level security;
alter table public.leave_requests enable row level security;
alter table public.overtime enable row level security;
alter table public.emp_docs enable row level security;
alter table public.emp_reviews enable row level security;

drop policy if exists work_shifts_select on public.work_shifts;
create policy work_shifts_select on public.work_shifts for select to authenticated using (public.is_active_user());
drop policy if exists hr_holidays_select on public.hr_holidays;
create policy hr_holidays_select on public.hr_holidays for select to authenticated using (public.is_active_user());
drop policy if exists leave_requests_select on public.leave_requests;
create policy leave_requests_select on public.leave_requests for select to authenticated
  using (public.can_hr() or employee_id in (select id from public.employees where profile_id = auth.uid()));
drop policy if exists overtime_select on public.overtime;
create policy overtime_select on public.overtime for select to authenticated
  using (public.can_hr() or employee_id in (select id from public.employees where profile_id = auth.uid()));
drop policy if exists emp_docs_select on public.emp_docs;
create policy emp_docs_select on public.emp_docs for select to authenticated using (public.can_hr());
drop policy if exists emp_reviews_select on public.emp_reviews;
create policy emp_reviews_select on public.emp_reviews for select to authenticated
  using (public.can_hr() or employee_id in (select id from public.employees where profile_id = auth.uid()));

drop policy if exists employees_select on public.employees;
create policy employees_select on public.employees for select to authenticated using (public.can_hr() or profile_id = auth.uid());
drop policy if exists advances_select on public.emp_advances;
create policy advances_select on public.emp_advances for select to authenticated
  using (public.can_hr() or employee_id in (select id from public.employees where profile_id = auth.uid()));
drop policy if exists payroll_select on public.payroll;
create policy payroll_select on public.payroll for select to authenticated
  using (public.can_hr() or employee_id in (select id from public.employees where profile_id = auth.uid()));
drop policy if exists attendance_select on public.attendance;
create policy attendance_select on public.attendance for select to authenticated
  using (public.can_hr() or employee_id in (select id from public.employees where profile_id = auth.uid()));

revoke all on public.work_shifts, public.hr_holidays, public.leave_requests, public.overtime, public.emp_docs, public.emp_reviews from anon;
revoke insert, update, delete on public.work_shifts, public.hr_holidays, public.leave_requests, public.overtime, public.emp_docs, public.emp_reviews from authenticated;
grant select on public.work_shifts, public.hr_holidays, public.leave_requests, public.overtime, public.emp_docs, public.emp_reviews to authenticated;

-- مستندات الموظفين: مخزن خاص (مش عام) والـ HR بس يرفع ويشوف
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('hr-docs', 'hr-docs', false, 5242880, array['image/png', 'image/jpeg', 'image/webp', 'application/pdf'])
on conflict (id) do update set public = false, file_size_limit = 5242880, allowed_mime_types = array['image/png', 'image/jpeg', 'image/webp', 'application/pdf'];
drop policy if exists hr_docs_read on storage.objects;
create policy hr_docs_read on storage.objects for select to authenticated using (bucket_id = 'hr-docs' and public.can_hr());
drop policy if exists hr_docs_write on storage.objects;
create policy hr_docs_write on storage.objects for insert to authenticated with check (bucket_id = 'hr-docs' and public.can_hr());
drop policy if exists hr_docs_delete on storage.objects;
create policy hr_docs_delete on storage.objects for delete to authenticated using (bucket_id = 'hr-docs' and public.can_hr());

-- ============================ أدوات ============================
-- مين يقدر يصرف فلوس (مرتبات وسلف): المحاسب والأدمن، والـ HR لو الإعداد مفتوح
create or replace function public.hr_can_pay() returns boolean
language sql stable security definer set search_path = public as $$
  select public.can_account() or (public.is_hr() and coalesce((select hr_can_pay from public.app_settings where id = 1), false));
$$;

-- يوم شغل للموظف؟ (مش راحته الأسبوعية ومش إجازة رسمية)
create or replace function public.hr_is_workday(p_emp uuid, p_day date) returns boolean
language sql stable security definer set search_path = public as $$
  select not exists (select 1 from public.hr_holidays h where h.day = p_day)
     and not (extract(dow from p_day)::int = any(coalesce(
           (select w.off_days from public.employees e join public.work_shifts w on w.id = e.shift_id where e.id = p_emp),
           (select weekly_off from public.app_settings where id = 1), '{5}')));
$$;

create or replace function public.hr_workdays(p_emp uuid, p_from date, p_to date) returns integer
language sql stable security definer set search_path = public as $$
  select count(*)::int from generate_series(p_from, p_to, interval '1 day') g where public.hr_is_workday(p_emp, g::date);
$$;

-- دقايق التأخير حسب شيفت الموظف (أو مواعيد الشركة)
create or replace function public.hr_late_minutes(p_emp uuid, p_at timestamptz) returns integer
language sql stable security definer set search_path = public as $$
  select greatest(0, floor(extract(epoch from ((p_at at time zone 'Africa/Cairo')::time
           - coalesce(w.start_time, s.work_start))) / 60)::int - coalesce(w.grace, s.late_grace))
    from public.app_settings s
    left join public.employees e on e.id = p_emp
    left join public.work_shifts w on w.id = e.shift_id and w.active
   where s.id = 1;
$$;

-- «بدء العمل» للمندوب: التأخير بيتحسب من شيفته
create or replace function public.trg_shift_attendance() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_emp uuid; v_day date; v_late int;
begin
  select id into v_emp from public.employees where profile_id = new.rep_id;
  if v_emp is null then return new; end if;
  v_day := (new.started_at at time zone 'Africa/Cairo')::date;
  if tg_op = 'INSERT' then
    v_late := public.hr_late_minutes(v_emp, new.started_at);
    insert into public.attendance (employee_id, day, check_in, status, late_min, source, in_lat, in_lng)
    values (v_emp, v_day, new.started_at, case when v_late > 0 then 'late' else 'present' end, v_late, 'shift', new.start_lat, new.start_lng)
    on conflict (employee_id, day) do update set
      check_in = least(coalesce(public.attendance.check_in, excluded.check_in), excluded.check_in),
      status = case when public.attendance.source in ('manual', 'leave') and public.attendance.status in ('leave', 'off') then public.attendance.status
                    when public.attendance.check_in is not null and public.attendance.check_in <= excluded.check_in then public.attendance.status
                    else excluded.status end,
      late_min = case when public.attendance.check_in is not null and public.attendance.check_in <= excluded.check_in then public.attendance.late_min else excluded.late_min end,
      updated_at = now();
  elsif new.ended_at is not null and old.ended_at is null then
    update public.attendance set check_out = greatest(coalesce(check_out, new.ended_at), new.ended_at), out_lat = new.end_lat, out_lng = new.end_lng, updated_at = now()
     where employee_id = v_emp and day = v_day;
  end if;
  return new;
end $$;

-- ============================ ملخص الحضور الشهري ============================
-- بيحسب لكل موظف (حتى اللي ساب في الشهر ده): أيام الشغل، الحضور، التأخير، الغياب، الإجازات المدفوعة واللي من غير مرتب، ونسبة الأيام اللي اشتغلها
create or replace function public.hr_attendance_summary(p_month date)
returns table (employee_id uuid, work_days int, month_days int, present int, late_days int, late_min int, absent int,
               leave_days int, unpaid_days int, sick_days int, prorate numeric, deduction numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare s public.app_settings; m0 date := date_trunc('month', p_month)::date; m1 date;
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  select * into s from public.app_settings where id = 1;
  m1 := (m0 + interval '1 month - 1 day')::date;
  return query
  with e as (
    select x.id as id, x.salary as salary, greatest(m0, coalesce(x.hired_on, m0)) as d0, least(m1, coalesce(x.left_on, m1)) as d1, public.hr_att_mode(x.id) as amode
      from public.employees x
     where (x.active or x.left_on >= m0) and coalesce(x.hired_on, m0) <= m1
  ), allw as (
    select e.id as id, d.day::date as day, public.hr_is_workday(e.id, d.day::date) as wd, (e.d0 <= d.day::date and d.day::date <= e.d1) as emp
      from e cross join generate_series(m0, m1, interval '1 day') d(day)
  ), grid as (
    select a.id as id, a.day as day, a.emp as emp, att.status as status, att.leave_kind as leave_kind, coalesce(att.late_min, 0) as lm, e.amode as amode, e.salary as salary
      from allw a join e on e.id = a.id
      left join public.attendance att on att.employee_id = a.id and att.day = a.day
     where a.wd
  ), agg as (
    select g.id,
      count(*) filter (where g.emp)::int wdays,
      count(*)::int mdays,
      count(*) filter (where g.emp and g.status in ('present', 'late'))::int pres,
      count(*) filter (where g.emp and g.status = 'late')::int lated,
      coalesce(sum(g.lm) filter (where g.emp and g.status = 'late'), 0)::int latem,
      count(*) filter (where g.emp and (g.status = 'absent' or (g.status is null and g.amode in ('shift', 'checkin') and g.day < public.cairo_today())))::int abs,
      count(*) filter (where g.emp and g.status in ('leave', 'off') and coalesce(g.leave_kind, '') <> 'unpaid')::int lv,
      count(*) filter (where g.emp and g.status = 'leave' and g.leave_kind = 'unpaid')::int unp,
      count(*) filter (where g.emp and g.status = 'leave' and g.leave_kind = 'sick')::int sick,
      max(g.salary) sal
    from grid g group by g.id
  )
  select a.id, a.wdays, a.mdays, a.pres, a.lated, a.latem, a.abs, a.lv, a.unp, a.sick,
         case when a.mdays = 0 then 1 else round(a.wdays::numeric / a.mdays, 4) end,
         round((a.abs + a.unp) * coalesce(a.sal, 0) / greatest(s.work_days_month, 1) + a.lated * s.late_penalty, 2)
    from agg a;
end $$;

-- الدالة القديمة (بيستخدمها المحاسب وملف الديمو) بقت بتقرا من الجديدة: الإجازات الرسمية بقت مش غياب
create or replace function public.attendance_summary(p_month date)
returns table (employee_id uuid, work_days int, present int, late_days int, late_min int, absent int, leave_days int, deduction numeric)
language sql stable security definer set search_path = public as $$
  select h.employee_id, h.work_days, h.present, h.late_days, h.late_min, h.absent, h.leave_days + h.unpaid_days, h.deduction
    from public.hr_attendance_summary(p_month) h;
$$;

-- ============================ السلف: المستحق خصمه الشهر ده ============================
-- المخصوم قبل كده بيتوزّع على السلف الأقدم الأول، وكل سلفة ليها قسط بيتخصم منها لحد ما تخلص
create or replace function public.hr_adv_due()
returns table (employee_id uuid, balance numeric, due numeric)
language sql stable security definer set search_path = public as $$
  with adv as (
    select a.employee_id, a.amount, a.installment,
           sum(a.amount) over (partition by a.employee_id order by a.date, a.no rows unbounded preceding) cum,
           sum(a.amount) over (partition by a.employee_id) total
      from public.emp_advances a where not a.voided
  ), bal as (
    select e.id, public.employee_adv_balance(e.id) b from public.employees e
  ), rem as (
    select adv.employee_id, greatest(0, least(adv.amount, adv.cum - greatest(0, adv.total - bal.b))) r, adv.installment
      from adv join bal on bal.id = adv.employee_id
  )
  select bal.id, round(bal.b, 2),
         round(least(bal.b, coalesce((select sum(least(rem.r, coalesce(rem.installment, rem.r))) from rem where rem.employee_id = bal.id), 0)
                 + greatest(0, bal.b - coalesce((select sum(rem.r) from rem where rem.employee_id = bal.id), 0))), 2)
    from bal
   where public.can_hr() and bal.b > 0.004;
$$;

-- ============================ ضريبة كسب العمل (من الشرايح في الإعدادات) ============================
create or replace function public.hr_monthly_tax(p_monthly_taxable numeric) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare s public.app_settings; v_annual numeric; v_tax numeric := 0; v_prev numeric := 0; b jsonb; v_cap numeric;
begin
  select * into s from public.app_settings where id = 1;
  if jsonb_array_length(coalesce(s.tax_brackets, '[]')) = 0 then return 0; end if;
  v_annual := greatest(0, coalesce(p_monthly_taxable, 0) * 12 - coalesce(s.tax_exemption, 0));
  for b in select x from jsonb_array_elements(s.tax_brackets) x order by coalesce(nullif(x->>'upTo', '')::numeric, 1e15) loop
    v_cap := coalesce(nullif(b->>'upTo', '')::numeric, 1e15);
    if v_annual > v_prev then
      v_tax := v_tax + (least(v_annual, v_cap) - v_prev) * coalesce((b->>'pct')::numeric, 0) / 100;
    end if;
    v_prev := v_cap;
  end loop;
  return round(v_tax / 12, 2);
end $$;

-- ============================ معاينة المرتبات ============================
create or replace function public.hr_payroll_preview(p_month date)
returns table (employee_id uuid, name text, job text, branch_id uuid, salary numeric, prorate numeric, days_paid numeric, gross numeric, allowances numeric,
               overtime numeric, commission numeric, adv_balance numeric, adv numeric, absent_ded numeric, late_ded numeric, penalty numeric,
               insurance numeric, ins_company numeric, tax numeric, net numeric, paid boolean, payroll_id uuid, att jsonb)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare s public.app_settings; m0 date := date_trunc('month', p_month)::date; m1 date;
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  select * into s from public.app_settings where id = 1;
  m1 := (m0 + interval '1 month - 1 day')::date;
  return query
  with a as (select * from public.hr_attendance_summary(m0) x),
  ad as (select * from public.hr_adv_due()),
  base as (
    select e.*, coalesce(a.prorate, 1) pr, a.work_days wd, a.absent ab, a.unpaid_days up, a.late_days ld,
      to_jsonb(a) aj,
      coalesce((select sum(o.amount) from public.overtime o where o.employee_id = e.id and o.day between m0 and m1), 0) ot,
      case when e.profile_id is null then 0 else coalesce((select sum(l.credit - l.debit) from public.journal_lines l
        where l.account_id = public.acc_id('comm_payable') and l.party_id = e.profile_id), 0) end comm,
      coalesce((select sum(coalesce((x->>'amount')::numeric, 0)) from jsonb_array_elements(e.allowances) x), 0) allw,
      coalesce(ad.balance, 0) advb, coalesce(ad.due, 0) advd,
      p.id pid
    from public.employees e
    join a on a.employee_id = e.id
    left join ad on ad.employee_id = e.id
    left join public.payroll p on p.employee_id = e.id and p.month = m0 and not p.voided
  ), calc as (
    select b.*, round(b.salary * b.pr, 2) g, round(b.allw * b.pr, 2) al,
      round((b.ab + b.up) * b.salary / greatest(s.work_days_month, 1), 2) abd, round(b.ld * s.late_penalty, 2) lt,
      case when b.insured then round(coalesce(b.insurance_salary, b.salary) * s.ins_emp_pct / 100, 2) else 0 end ins,
      case when b.insured then round(coalesce(b.insurance_salary, b.salary) * s.ins_co_pct / 100, 2) else 0 end insc
    from base b
  ), calc2 as (
    select c.*, coalesce(c.monthly_tax, public.hr_monthly_tax(c.g + c.al + c.ot - c.ins)) tx from calc c
  ), calc3 as (
    select c.*, greatest(0, least(c.advd, c.g + c.al + c.ot + greatest(c.comm, 0) - c.abd - c.lt - c.ins - c.tx)) av from calc2 c
  )
  select c.id, c.name, c.job, c.branch_id, c.salary, c.pr, c.wd::numeric, c.g, c.al, c.ot, greatest(c.comm, 0), round(c.advb, 2), round(c.av, 2),
         c.abd, c.lt, c.abd + c.lt, c.ins, c.insc, c.tx,
         round(c.g + c.al + c.ot + greatest(c.comm, 0) - c.av - c.abd - c.lt - c.ins - c.tx, 2),
         c.pid is not null, c.pid, c.aj
    from calc3 c
   order by c.name;
end $$;

-- ============================ صرف المرتب ============================
create or replace function public.hr_pay_salary(p_emp uuid, p_month date, p jsonb, p_box uuid, p_date date default null, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare e public.employees; s public.app_settings; v_m date := date_trunc('month', coalesce(p_month, public.cairo_today()))::date;
  g numeric := round(coalesce((p->>'gross')::numeric, 0), 2); al numeric := round(coalesce((p->>'allowances')::numeric, 0), 2);
  ot numeric := round(coalesce((p->>'overtime')::numeric, 0), 2); b numeric := round(coalesce((p->>'bonus')::numeric, 0), 2);
  cm numeric := round(coalesce((p->>'commission')::numeric, 0), 2); ad numeric := round(coalesce((p->>'adv')::numeric, 0), 2);
  pn numeric := round(coalesce((p->>'penalty')::numeric, 0), 2); ins numeric := round(coalesce((p->>'insurance')::numeric, 0), 2);
  insc numeric := round(coalesce((p->>'insCompany')::numeric, 0), 2); tx numeric := round(coalesce((p->>'tax')::numeric, 0), 2);
  v_net numeric; v_id uuid; v_e uuid; v_due numeric; v_earn numeric;
begin
  if not public.hr_can_pay() then raise exception 'الصرف من المحاسب. اطلب منه يصرف المرتب'; end if;
  select * into e from public.employees where id = p_emp;
  if e.id is null then raise exception 'اختار الموظف'; end if;
  select * into s from public.app_settings where id = 1;
  if least(g, al, ot, b, cm, ad, pn, ins, insc, tx) < 0 then raise exception 'مينفعش أرقام بالسالب'; end if;
  if exists (select 1 from public.payroll where employee_id = e.id and month = v_m and not voided) then
    raise exception 'مرتب % لشهر % اتصرف قبل كده', e.name, to_char(v_m, 'YYYY-MM'); end if;
  if ad > public.employee_adv_balance(e.id) + 0.004 then raise exception 'خصم السلف أكبر من السلف اللي عليه (%)', public.employee_adv_balance(e.id); end if;
  if cm > 0 then
    if e.profile_id is null then raise exception 'الموظف ده مش مندوب وملوش عمولة'; end if;
    select coalesce(sum(credit - debit), 0) into v_due from public.journal_lines where account_id = public.acc_id('comm_payable') and party_id = e.profile_id;
    if cm > v_due + 0.004 then raise exception 'العمولة أكبر من المستحق له (%)', v_due; end if;
  end if;
  v_earn := g + al + ot + b;
  if v_earn + cm = 0 then raise exception 'اكتب المرتب'; end if;
  if pn > v_earn + 0.004 then raise exception 'الخصومات أكبر من المرتب'; end if;
  v_net := v_earn + cm - ad - pn - ins - tx;
  if v_net < 0 then raise exception 'الصافي بالسالب: قلّل خصم السلف أو الجزاءات'; end if;
  if v_net > 0 then perform public.check_box(p_box); perform public.check_funds(p_box, v_net); end if;
  insert into public.payroll (month, date, employee_id, gross, bonus, commission, adv_deduct, penalty, net, box_id, note, created_by,
                              allowances, overtime, insurance, ins_company, tax, days_paid, details)
  values (v_m, coalesce(p_date, public.cairo_today()), e.id, g, b, cm, ad, pn, v_net, case when v_net > 0 then p_box end,
          nullif(btrim(coalesce(p_note, '')), ''), auth.uid(), al, ot, ins, insc, tx, nullif(p->>'daysPaid', '')::numeric,
          coalesce(p - 'gross' - 'allowances' - 'overtime' - 'bonus' - 'commission' - 'adv' - 'penalty' - 'insurance' - 'insCompany' - 'tax', '{}'::jsonb)
            || jsonb_build_object('allowanceItems', e.allowances, 'insured', e.insured))
  returning id into v_id;
  -- الخصومات (غياب/تأخير/جزاء) بتقلل مصروف المرتبات، والتأمينات والضريبة التزامات لحد ما تتورّد
  v_e := public.post_entry(p_date, 'مرتب ' || to_char(v_m, 'YYYY-MM') || ' — ' || e.name, 'payroll', v_id, jsonb_build_array(
    jsonb_build_object('sys', 'salaries', 'dr', v_earn - pn),
    jsonb_build_object('sys', 'comm_payable', 'dr', cm, 'party', e.profile_id),
    jsonb_build_object('sys', 'ins_exp', 'dr', insc),
    jsonb_build_object('sys', 'emp_adv', 'cr', ad, 'party', e.id),
    jsonb_build_object('sys', 'ins_payable', 'cr', ins + insc),
    jsonb_build_object('sys', 'payroll_tax', 'cr', tx),
    case when v_net > 0 then jsonb_build_object('acc', p_box, 'cr', v_net) else jsonb_build_object('sys', 'salaries', 'cr', 0) end));
  update public.journal_entries set branch_id = coalesce(e.branch_id, public.main_branch()) where id = v_e;
  update public.payroll set entry_id = v_e where id = v_id;
  return v_id;
end $$;

-- صرف جماعي: كله يتصرف أو مفيش حاجة تتصرف
create or replace function public.hr_pay_all(p_month date, p_box uuid, p_rows jsonb, p_date date default null)
returns integer language plpgsql security definer set search_path = public as $$
declare r jsonb; n int := 0;
begin
  if not public.hr_can_pay() then raise exception 'الصرف من المحاسب. اطلب منه يصرف المرتبات'; end if;
  if jsonb_array_length(coalesce(p_rows, '[]')) = 0 then raise exception 'مفيش مرتبات تتصرف'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    perform public.hr_pay_salary((r->>'emp')::uuid, p_month, r, p_box, p_date, r->>'note');
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function public.hr_void_salary(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare s public.payroll;
begin
  if not public.hr_can_pay() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'اكتب سبب الإلغاء'; end if;
  select * into s from public.payroll where id = p_id for update;
  if s.id is null or s.voided then raise exception 'المرتب مش موجود أو اتلغى قبل كده'; end if;
  if s.entry_id is not null then perform public.reverse_entry(s.entry_id, 'إلغاء مرتب ' || to_char(s.month, 'YYYY-MM') || ' — ' || btrim(p_reason)); end if;
  update public.payroll set voided = true, void_reason = btrim(p_reason) where id = p_id;
end $$;

-- خزن الصرف (للـ HR اللي مش بيشوف الحسابات)
create or replace function public.hr_pay_boxes()
returns table (id uuid, name text, kind text, balance numeric)
language sql stable security definer set search_path = public as $$
  select a.id, a.name, a.kind, coalesce((select sum(l.debit - l.credit) from public.journal_lines l where l.account_id = a.id), 0)::numeric
    from public.accounts a
   where public.hr_can_pay() and a.active and not a.is_group and (a.kind in ('cash', 'bank', 'wallet') or a.sys in ('cash_main', 'bank', 'vodafone', 'instapay'))
   order by a.code;
$$;

-- ============================ السلف ============================
create or replace function public.hr_give_advance(p_emp uuid, p_amount numeric, p_kind text, p_box uuid, p_installment numeric default null,
  p_date date default null, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare e public.employees; v_amt numeric := round(coalesce(p_amount, 0), 2); v_id uuid; v_e uuid; v_memo text; v_role text;
begin
  if not public.hr_can_pay() then raise exception 'السلفة بتتصرف من المحاسب'; end if;
  select * into e from public.employees where id = p_emp;
  if e.id is null then raise exception 'اختار الموظف'; end if;
  if v_amt <= 0 then raise exception 'اكتب مبلغ صحيح'; end if;
  if p_installment is not null and (p_installment <= 0 or p_installment > v_amt) then raise exception 'القسط لازم يكون أكبر من صفر ومش أكبر من السلفة'; end if;
  if p_kind not in ('cash', 'vodafone', 'in_kind', 'shortage', 'other') then raise exception 'نوع السلفة غير صحيح'; end if;
  if p_box is not null then perform public.check_box(p_box); perform public.check_funds(p_box, v_amt);
  else
    select role into v_role from public.profiles where id = e.profile_id;
    if v_role is distinct from 'rep' then raise exception 'اختار الخزنة اللي هتصرف منها'; end if;
    if v_amt > public.rep_custody(e.profile_id) + 0.004 then raise exception 'عهدة المندوب فيها % بس', public.rep_custody(e.profile_id); end if;
  end if;
  v_memo := (case p_kind when 'cash' then 'سلفة نقدية' when 'vodafone' then 'سلفة فودافون كاش' when 'in_kind' then 'سلفة عينية'
                         when 'shortage' then 'تسوية عجز' else 'سلفة' end) || ' — ' || e.name || coalesce(' • ' || nullif(btrim(p_note), ''), '');
  insert into public.emp_advances (date, employee_id, amount, kind, box_id, note, created_by, installment)
  values (coalesce(p_date, public.cairo_today()), e.id, v_amt, p_kind, p_box, nullif(btrim(coalesce(p_note, '')), ''), auth.uid(), round(p_installment, 2))
  returning id into v_id;
  v_e := public.post_entry(p_date, v_memo, 'advance', v_id, jsonb_build_array(
    jsonb_build_object('sys', 'emp_adv', 'dr', v_amt, 'party', e.id),
    case when p_box is not null then jsonb_build_object('acc', p_box, 'cr', v_amt)
         else jsonb_build_object('sys', 'rep_custody', 'cr', v_amt, 'party', e.profile_id) end));
  update public.journal_entries set branch_id = coalesce(e.branch_id, public.main_branch()) where id = v_e;
  update public.emp_advances set entry_id = v_e where id = v_id;
  return v_id;
end $$;

create or replace function public.hr_void_advance(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare a public.emp_advances;
begin
  if not public.hr_can_pay() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'اكتب سبب الإلغاء'; end if;
  select * into a from public.emp_advances where id = p_id for update;
  if a.id is null or a.voided then raise exception 'السلفة مش موجودة أو اتلغت قبل كده'; end if;
  if a.entry_id is not null then perform public.reverse_entry(a.entry_id, 'إلغاء سلفة #' || a.no || ' — ' || btrim(p_reason)); end if;
  update public.emp_advances set voided = true, void_reason = btrim(p_reason) where id = p_id;
end $$;

create or replace function public.hr_set_installment(p_id uuid, p_installment numeric)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  if p_installment is not null and p_installment <= 0 then raise exception 'القسط لازم يكون أكبر من صفر'; end if;
  update public.emp_advances set installment = round(p_installment, 2) where id = p_id and not voided;
  if not found then raise exception 'السلفة مش موجودة'; end if;
end $$;

-- ============================ الموظفين ============================
create or replace function public.hr_employees()
returns table (id uuid, name text, job text, phone text, branch_id uuid, profile_id uuid, role text, username text, salary numeric, active boolean, notes text,
               hired_on date, left_on date, national_id text, birth_date date, address text, emergency text, pay_method text, pay_account text,
               contract_type text, contract_end date, shift_id uuid, att_mode text, insured boolean, insurance_salary numeric, allowances jsonb,
               annual_leave integer, monthly_tax numeric, adv_balance numeric, commission_due numeric, docs integer)
language sql stable security definer set search_path = public as $$
  select e.id, e.name, e.job, e.phone, e.branch_id, e.profile_id, p.role, p.username, e.salary, e.active, e.notes,
         e.hired_on, e.left_on, e.national_id, e.birth_date, e.address, e.emergency, e.pay_method, e.pay_account,
         e.contract_type, e.contract_end, e.shift_id, public.hr_att_mode(e.id), e.insured, e.insurance_salary, e.allowances,
         e.annual_leave, e.monthly_tax, round(public.employee_adv_balance(e.id), 2),
         case when e.profile_id is null then 0 else coalesce((select sum(l.credit - l.debit) from public.journal_lines l
           where l.account_id = public.acc_id('comm_payable') and l.party_id = e.profile_id), 0) end::numeric,
         (select count(*)::int from public.emp_docs d where d.employee_id = e.id)
    from public.employees e left join public.profiles p on p.id = e.profile_id
   where public.can_hr()
   order by e.active desc, e.name;
$$;

create or replace function public.hr_save_employee(p jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid := nullif(p->>'id', '')::uuid; v_old public.employees; v_name text := nullif(btrim(coalesce(p->>'name', '')), '');
  v_left date := nullif(p->>'leftOn', '')::date; v_active boolean := coalesce((p->>'active')::boolean, true);
  v_allw jsonb := coalesce(p->'allowances', '[]'::jsonb);
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  if v_id is not null then
    select * into v_old from public.employees where id = v_id;
    if v_old.id is null then raise exception 'الموظف مش موجود'; end if;
  end if;
  if v_name is null and v_old.profile_id is null then raise exception 'اكتب اسم الموظف'; end if;
  if coalesce((p->>'salary')::numeric, 0) < 0 then raise exception 'المرتب مينفعش يبقى بالسالب'; end if;
  if jsonb_typeof(v_allw) <> 'array' then raise exception 'البدلات غلط'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('name', btrim(x->>'name'), 'amount', round((x->>'amount')::numeric, 2))), '[]'::jsonb) into v_allw
    from jsonb_array_elements(v_allw) x where nullif(btrim(coalesce(x->>'name', '')), '') is not null and coalesce((x->>'amount')::numeric, 0) > 0;
  if nullif(p->>'nationalId', '') is not null and (p->>'nationalId') !~ '^[0-9]{14}$' then raise exception 'الرقم القومي 14 رقم'; end if;
  -- الموظف اللي ليه حساب دخول: اسمه وحالته بيتغيروا من شاشة المستخدمين
  if v_old.profile_id is not null then v_name := v_old.name; v_active := v_old.active;
  elsif v_left is not null and v_left <= public.cairo_today() then v_active := false; end if;
  if v_id is null then
    insert into public.employees (name, active) values (v_name, v_active) returning id into v_id;
  end if;
  update public.employees set
    name = v_name, active = v_active,
    job = nullif(btrim(coalesce(p->>'job', '')), ''), phone = nullif(btrim(coalesce(p->>'phone', '')), ''),
    branch_id = nullif(p->>'branchId', '')::uuid, salary = round(coalesce((p->>'salary')::numeric, 0), 2),
    notes = nullif(btrim(coalesce(p->>'notes', '')), ''),
    hired_on = coalesce(nullif(p->>'hiredOn', '')::date, hired_on, public.cairo_today()), left_on = v_left,
    national_id = nullif(p->>'nationalId', ''), birth_date = nullif(p->>'birthDate', '')::date,
    address = nullif(btrim(coalesce(p->>'address', '')), ''), emergency = nullif(btrim(coalesce(p->>'emergency', '')), ''),
    pay_method = coalesce(nullif(p->>'payMethod', ''), 'cash'), pay_account = nullif(btrim(coalesce(p->>'payAccount', '')), ''),
    contract_type = coalesce(nullif(p->>'contractType', ''), 'permanent'), contract_end = nullif(p->>'contractEnd', '')::date,
    shift_id = nullif(p->>'shiftId', '')::uuid, att_mode = nullif(p->>'attMode', ''),
    insured = coalesce((p->>'insured')::boolean, false), insurance_salary = nullif(p->>'insuranceSalary', '')::numeric,
    allowances = v_allw, annual_leave = nullif(p->>'annualLeave', '')::int, monthly_tax = nullif(p->>'monthlyTax', '')::numeric
  where id = v_id;
  return v_id;
end $$;

-- ============================ الحضور اليدوي ============================
create or replace function public.hr_set_attendance(p_emp uuid, p_day date, p_status text, p_in timestamptz default null, p_out timestamptz default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_late int := 0;
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  if p_status not in ('present', 'late', 'absent', 'leave', 'off', 'clear') then raise exception 'حالة غير صحيحة'; end if;
  if p_day > public.cairo_today() then raise exception 'مينفعش تسجّل حضور ليوم لسه مجاش'; end if;
  if p_status = 'clear' then delete from public.attendance where employee_id = p_emp and day = p_day; return; end if;
  if p_in is not null and p_status in ('present', 'late') then v_late := public.hr_late_minutes(p_emp, p_in); end if;
  insert into public.attendance (employee_id, day, check_in, check_out, status, late_min, source, note, updated_by, leave_kind)
  values (p_emp, p_day, p_in, p_out, case when p_status in ('present', 'late') then (case when v_late > 0 then 'late' else 'present' end) else p_status end,
          v_late, 'manual', nullif(btrim(coalesce(p_note, '')), ''), auth.uid(), case when p_status = 'leave' then 'annual' end)
  on conflict (employee_id, day) do update set check_in = coalesce(excluded.check_in, public.attendance.check_in),
    check_out = coalesce(excluded.check_out, public.attendance.check_out), status = excluded.status, late_min = excluded.late_min,
    source = 'manual', note = excluded.note, updated_by = auth.uid(), updated_at = now(),
    leave_kind = case when excluded.status = 'leave' then coalesce(public.attendance.leave_kind, 'annual') end,
    leave_id = case when excluded.status = 'leave' then public.attendance.leave_id end;
end $$;

-- ============================ الحضور من الموبايل (غير المناديب) ============================
create or replace function public.hr_checkin(p_lat double precision, p_lng double precision)
returns jsonb language plpgsql security definer set search_path = public as $$
declare e public.employees; s public.app_settings; v_day date := public.cairo_today(); a public.attendance; v_best numeric; v_site text; x jsonb; v_d numeric; v_late int;
begin
  select * into e from public.employees where profile_id = auth.uid() and active;
  if e.id is null or not public.is_active_user() then raise exception 'حسابك مش مربوط بملف موظف. كلّم الـ HR'; end if;
  if public.hr_att_mode(e.id) = 'shift' then raise exception 'حضورك بيتسجل من «بدء العمل»'; end if;
  if public.hr_att_mode(e.id) <> 'checkin' then raise exception 'الحضور من الموبايل مش مفعّل ليك. كلّم الـ HR'; end if;
  select * into s from public.app_settings where id = 1;
  if jsonb_array_length(coalesce(s.hr_sites, '[]')) > 0 then
    if p_lat is null or p_lng is null then raise exception 'شغّل الموقع (GPS) عشان تسجّل'; end if;
    for x in select * from jsonb_array_elements(s.hr_sites) loop
      v_d := 6371000 * 2 * asin(sqrt(power(sin(radians(((x->>'lat')::numeric - p_lat::numeric) / 2)), 2)
             + cos(radians(p_lat)) * cos(radians((x->>'lat')::numeric)) * power(sin(radians(((x->>'lng')::numeric - p_lng::numeric) / 2)), 2)));
      if v_best is null or v_d < v_best then v_best := v_d; v_site := x->>'name'; end if;
    end loop;
    if v_best > s.checkin_radius then raise exception 'انت بعيد عن مكان الشغل (% متر من %)', round(v_best), v_site; end if;
  end if;
  select * into a from public.attendance where employee_id = e.id and day = v_day;
  if a.id is null or (a.check_in is null and a.status not in ('leave', 'off')) then
    v_late := public.hr_late_minutes(e.id, now());
    insert into public.attendance (employee_id, day, check_in, status, late_min, source, in_lat, in_lng)
    values (e.id, v_day, now(), case when v_late > 0 then 'late' else 'present' end, v_late, 'checkin', p_lat, p_lng)
    on conflict (employee_id, day) do update set check_in = now(), status = excluded.status, late_min = excluded.late_min,
      source = 'checkin', in_lat = p_lat, in_lng = p_lng, updated_at = now();
    return jsonb_build_object('action', 'in', 'late', v_late, 'site', v_site);
  elsif a.status in ('leave', 'off') then raise exception 'النهارده مسجّل لك إجازة';
  else
    update public.attendance set check_out = now(), out_lat = p_lat, out_lng = p_lng, updated_at = now() where id = a.id;
    return jsonb_build_object('action', 'out', 'site', v_site);
  end if;
end $$;

-- ============================ الإجازات ============================
create or replace function public.hr_leave_balance(p_emp uuid, p_year int default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare e public.employees; s public.app_settings; y int := coalesce(p_year, extract(year from public.cairo_today())::int); v jsonb;
begin
  select * into e from public.employees where id = p_emp;
  if e.id is null then raise exception 'الموظف مش موجود'; end if;
  if not (public.can_hr() or e.profile_id = auth.uid()) then raise exception 'غير مسموح'; end if;
  select * into s from public.app_settings where id = 1;
  select jsonb_build_object('year', y,
    'annual', coalesce(e.annual_leave, s.annual_leave_days), 'casual', s.casual_leave_days,
    'usedAnnual', coalesce(sum(days) filter (where kind = 'annual' and status = 'approved'), 0),
    'usedCasual', coalesce(sum(days) filter (where kind = 'casual' and status = 'approved'), 0),
    'usedSick', coalesce(sum(days) filter (where kind = 'sick' and status = 'approved'), 0),
    'usedUnpaid', coalesce(sum(days) filter (where kind = 'unpaid' and status = 'approved'), 0),
    'pending', coalesce(sum(days) filter (where status = 'pending'), 0))
  into v from public.leave_requests where employee_id = p_emp and extract(year from from_day) = y;
  return v;
end $$;

create or replace function public.hr_apply_leave(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare l public.leave_requests; d date;
begin
  select * into l from public.leave_requests where id = p_id;
  for d in select g::date from generate_series(l.from_day, l.to_day, interval '1 day') g loop
    continue when not public.hr_is_workday(l.employee_id, d);
    insert into public.attendance (employee_id, day, status, source, leave_kind, leave_id, note, updated_by)
    values (l.employee_id, d, 'leave', 'leave', l.kind, l.id, 'إجازة #' || l.no, auth.uid())
    on conflict (employee_id, day) do update set status = 'leave', source = 'leave', leave_kind = l.kind, leave_id = l.id,
      check_in = null, check_out = null, late_min = 0, note = 'إجازة #' || l.no, updated_by = auth.uid(), updated_at = now();
  end loop;
end $$;
revoke all on function public.hr_apply_leave(uuid) from public, anon, authenticated;

create or replace function public.hr_request_leave(p_emp uuid, p_kind text, p_from date, p_to date, p_reason text default null, p_approve boolean default false)
returns uuid language plpgsql security definer set search_path = public as $$
declare e public.employees; v_days int; v_bal jsonb; v_id uuid; v_self boolean;
begin
  if p_emp is null then select * into e from public.employees where profile_id = auth.uid() and active;
  else select * into e from public.employees where id = p_emp; end if;
  if e.id is null then raise exception 'الموظف مش موجود'; end if;
  v_self := e.profile_id = auth.uid();
  if not (public.can_hr() or (v_self and public.is_active_user())) then raise exception 'غير مسموح'; end if;
  if p_kind not in ('annual', 'casual', 'sick', 'unpaid', 'other') then raise exception 'نوع الإجازة غلط'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'اختار من يوم لحد يوم صح'; end if;
  if p_to - p_from > 90 then raise exception 'الإجازة طويلة أوي (أكتر من 90 يوم)'; end if;
  if exists (select 1 from public.leave_requests where employee_id = e.id and status in ('pending', 'approved') and from_day <= p_to and to_day >= p_from) then
    raise exception 'فيه إجازة متسجلة في نفس الأيام دي'; end if;
  v_days := public.hr_workdays(e.id, p_from, p_to);
  if v_days = 0 then raise exception 'الأيام دي كلها راحة أو إجازات رسمية'; end if;
  if p_kind in ('annual', 'casual') then
    v_bal := public.hr_leave_balance(e.id, extract(year from p_from)::int);
    if p_kind = 'annual' and (v_bal->>'usedAnnual')::numeric + v_days > (v_bal->>'annual')::numeric then
      raise exception 'رصيد الاعتيادي مش كفاية (فاضل % يوم)', (v_bal->>'annual')::numeric - (v_bal->>'usedAnnual')::numeric; end if;
    if p_kind = 'casual' and (v_bal->>'usedCasual')::numeric + v_days > (v_bal->>'casual')::numeric then
      raise exception 'رصيد العارضة مش كفاية (فاضل % يوم)', (v_bal->>'casual')::numeric - (v_bal->>'usedCasual')::numeric; end if;
  end if;
  insert into public.leave_requests (employee_id, kind, from_day, to_day, days, reason, requested_by)
  values (e.id, p_kind, p_from, p_to, v_days, nullif(btrim(coalesce(p_reason, '')), ''), auth.uid()) returning id into v_id;
  if p_approve and public.can_hr() then
    update public.leave_requests set status = 'approved', decided_by = auth.uid(), decided_at = now() where id = v_id;
    perform public.hr_apply_leave(v_id);
  end if;
  return v_id;
end $$;

create or replace function public.hr_decide_leave(p_id uuid, p_approve boolean, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare l public.leave_requests;
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  select * into l from public.leave_requests where id = p_id for update;
  if l.id is null or l.status <> 'pending' then raise exception 'الطلب مش موجود أو اتقرر قبل كده'; end if;
  if not p_approve and nullif(btrim(coalesce(p_note, '')), '') is null then raise exception 'اكتب سبب الرفض'; end if;
  update public.leave_requests set status = case when p_approve then 'approved' else 'rejected' end, decided_by = auth.uid(), decided_at = now(),
    decision_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  if p_approve then perform public.hr_apply_leave(p_id); end if;
end $$;

create or replace function public.hr_cancel_leave(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare l public.leave_requests; v_self boolean;
begin
  select * into l from public.leave_requests where id = p_id for update;
  if l.id is null then raise exception 'الطلب مش موجود'; end if;
  v_self := exists (select 1 from public.employees where id = l.employee_id and profile_id = auth.uid());
  if not (public.can_hr() or (v_self and l.status = 'pending')) then raise exception 'غير مسموح'; end if;
  if l.status not in ('pending', 'approved') then raise exception 'الطلب ده مقفول'; end if;
  update public.leave_requests set status = 'cancelled', decided_by = auth.uid(), decided_at = now() where id = p_id;
  delete from public.attendance where leave_id = p_id;
end $$;

-- ============================ الإضافي ============================
create or replace function public.hr_save_overtime(p_id uuid, p_emp uuid, p_day date, p_hours numeric, p_rate numeric default null, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare e public.employees; s public.app_settings; v_rate numeric; v_amt numeric; v_id uuid := p_id; o public.overtime;
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  select * into e from public.employees where id = p_emp;
  if e.id is null then raise exception 'اختار الموظف'; end if;
  if coalesce(p_hours, 0) <= 0 or p_hours > 24 then raise exception 'عدد الساعات غلط'; end if;
  if p_day is null or p_day > public.cairo_today() then raise exception 'اختار اليوم'; end if;
  if v_id is not null then
    select * into o from public.overtime where id = v_id;
    if exists (select 1 from public.payroll where employee_id = o.employee_id and month = date_trunc('month', o.day)::date and not voided) then
      raise exception 'مرتب الشهر ده اتصرف خلاص'; end if;
  end if;
  if exists (select 1 from public.payroll where employee_id = e.id and month = date_trunc('month', p_day)::date and not voided) then
    raise exception 'مرتب الشهر ده اتصرف خلاص. سجّل الإضافي على الشهر اللي بعده'; end if;
  select * into s from public.app_settings where id = 1;
  v_rate := coalesce(p_rate, s.ot_rate);
  if v_rate < 1 or v_rate > 5 then raise exception 'معامل الإضافي غلط'; end if;
  v_amt := round(e.salary / greatest(s.work_days_month, 1) / s.work_hours_day * p_hours * v_rate, 2);
  if v_id is null then
    insert into public.overtime (employee_id, day, hours, rate, amount, note, created_by)
    values (e.id, p_day, p_hours, v_rate, v_amt, nullif(btrim(coalesce(p_note, '')), ''), auth.uid()) returning id into v_id;
  else
    update public.overtime set employee_id = e.id, day = p_day, hours = p_hours, rate = v_rate, amount = v_amt, note = nullif(btrim(coalesce(p_note, '')), '') where id = v_id;
  end if;
  return v_id;
end $$;

create or replace function public.hr_delete_overtime(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare o public.overtime;
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  select * into o from public.overtime where id = p_id;
  if o.id is null then return; end if;
  if exists (select 1 from public.payroll where employee_id = o.employee_id and month = date_trunc('month', o.day)::date and not voided) then
    raise exception 'مرتب الشهر ده اتصرف خلاص'; end if;
  delete from public.overtime where id = p_id;
end $$;

-- ============================ الإجازات الرسمية والشيفتات والإعدادات ============================
create or replace function public.hr_save_holiday(p_day date, p_name text, p_delete boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  if p_delete then delete from public.hr_holidays where day = p_day; return; end if;
  if p_day is null or nullif(btrim(coalesce(p_name, '')), '') is null then raise exception 'اكتب اليوم واسم الإجازة'; end if;
  insert into public.hr_holidays (day, name) values (p_day, btrim(p_name)) on conflict (day) do update set name = excluded.name;
end $$;

create or replace function public.hr_save_shift(p jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid := nullif(p->>'id', '')::uuid; v_off int[];
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p->>'name', '')), '') is null then raise exception 'اكتب اسم الشيفت'; end if;
  if jsonb_typeof(p->'offDays') = 'array' and jsonb_array_length(p->'offDays') > 0 then
    select array_agg(x::int) into v_off from jsonb_array_elements_text(p->'offDays') x;
  end if;
  if v_id is null then
    insert into public.work_shifts (name, start_time, end_time, grace, off_days, active)
    values (btrim(p->>'name'), coalesce(nullif(p->>'start', '')::time, '09:00'), coalesce(nullif(p->>'end', '')::time, '17:00'),
            coalesce((p->>'grace')::int, 15), v_off, coalesce((p->>'active')::boolean, true)) returning id into v_id;
  else
    update public.work_shifts set name = btrim(p->>'name'), start_time = coalesce(nullif(p->>'start', '')::time, start_time),
      end_time = coalesce(nullif(p->>'end', '')::time, end_time), grace = coalesce((p->>'grace')::int, grace), off_days = v_off,
      active = coalesce((p->>'active')::boolean, active) where id = v_id;
  end if;
  return v_id;
end $$;

create or replace function public.hr_save_settings(p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare v_br jsonb := coalesce(p->'taxBrackets', '[]'::jsonb); v_sites jsonb := coalesce(p->'sites', '[]'::jsonb);
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  if (p ? 'canPay') and not public.is_admin() then raise exception 'صلاحية الصرف للـ HR بيغيّرها الأدمن بس'; end if;
  if jsonb_typeof(v_br) <> 'array' or jsonb_typeof(v_sites) <> 'array' then raise exception 'بيانات غلط'; end if;
  update public.app_settings set
    work_start = coalesce(nullif(p->>'workStart', '')::time, work_start),
    late_grace = coalesce((p->>'lateGrace')::int, late_grace),
    late_penalty = coalesce((p->>'latePenalty')::numeric, late_penalty),
    work_days_month = coalesce((p->>'workDaysMonth')::int, work_days_month),
    weekly_off = case when jsonb_typeof(p->'weeklyOff') = 'array' then (select coalesce(array_agg(x::int), '{}') from jsonb_array_elements_text(p->'weeklyOff') x) else weekly_off end,
    annual_leave_days = coalesce((p->>'annualLeave')::int, annual_leave_days),
    casual_leave_days = coalesce((p->>'casualLeave')::int, casual_leave_days),
    work_hours_day = coalesce((p->>'workHours')::numeric, work_hours_day),
    ot_rate = coalesce((p->>'otRate')::numeric, ot_rate),
    ins_emp_pct = coalesce((p->>'insEmp')::numeric, ins_emp_pct),
    ins_co_pct = coalesce((p->>'insCo')::numeric, ins_co_pct),
    tax_brackets = case when p ? 'taxBrackets' then v_br else tax_brackets end,
    tax_exemption = coalesce((p->>'taxExemption')::numeric, tax_exemption),
    checkin_radius = coalesce((p->>'radius')::int, checkin_radius),
    hr_sites = case when p ? 'sites' then v_sites else hr_sites end,
    hr_can_pay = case when p ? 'canPay' then (p->>'canPay')::boolean else hr_can_pay end,
    updated_at = now()
  where id = 1;
end $$;

-- ============================ المستندات والتقييم ============================
create or replace function public.hr_save_doc(p_emp uuid, p_title text, p_path text, p_expires date default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_title, '')), '') is null or nullif(p_path, '') is null then raise exception 'اكتب اسم المستند'; end if;
  insert into public.emp_docs (employee_id, title, path, expires_on, created_by) values (p_emp, btrim(p_title), p_path, p_expires, auth.uid()) returning id into v_id;
  return v_id;
end $$;

create or replace function public.hr_delete_doc(p_id uuid)
returns text language plpgsql security definer set search_path = public as $$
declare v_path text;
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  delete from public.emp_docs where id = p_id returning path into v_path;
  return v_path;
end $$;

create or replace function public.hr_save_review(p_emp uuid, p_month date, p_score int, p_strengths text, p_improve text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  if p_score not between 1 and 5 then raise exception 'التقييم من 1 لـ 5'; end if;
  insert into public.emp_reviews (employee_id, month, score, strengths, improve, created_by)
  values (p_emp, date_trunc('month', p_month)::date, p_score, nullif(btrim(coalesce(p_strengths, '')), ''), nullif(btrim(coalesce(p_improve, '')), ''), auth.uid())
  on conflict (employee_id, month) do update set score = excluded.score, strengths = excluded.strengths, improve = excluded.improve, created_by = auth.uid(), created_at = now();
end $$;

-- الأداء: حضور الشهر + مبيعات المندوب قصاد التارجت + التقييم
create or replace function public.hr_performance(p_month date)
returns table (employee_id uuid, work_days int, present int, late_days int, absent int, att_pct numeric,
               sales numeric, target numeric, target_pct numeric, score int, strengths text, improve text)
language sql stable security definer set search_path = public as $$
  select a.employee_id, a.work_days, a.present, a.late_days, a.absent,
         case when a.work_days = 0 then null else round(100.0 * a.present / a.work_days, 1) end,
         case when p.role = 'rep' then coalesce((select sum(i.total) from public.invoices i where i.rep_id = p.id
           and (i.created_at at time zone 'Africa/Cairo')::date between date_trunc('month', p_month)::date and (date_trunc('month', p_month) + interval '1 month - 1 day')::date), 0) end,
         case when p.role = 'rep' then nullif(p.target, 0) end,
         case when p.role = 'rep' and coalesce(p.target, 0) > 0 then round(100.0 * coalesce((select sum(i.total) from public.invoices i where i.rep_id = p.id
           and (i.created_at at time zone 'Africa/Cairo')::date between date_trunc('month', p_month)::date and (date_trunc('month', p_month) + interval '1 month - 1 day')::date), 0) / p.target, 1) end,
         r.score, r.strengths, r.improve
    from public.hr_attendance_summary(p_month) a
    join public.employees e on e.id = a.employee_id
    left join public.profiles p on p.id = e.profile_id
    left join public.emp_reviews r on r.employee_id = e.id and r.month = date_trunc('month', p_month)::date;
$$;

-- ============================ لوحة الـ HR ============================
create or replace function public.hr_dashboard()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := public.cairo_today(); v jsonb;
begin
  if not public.can_hr() then raise exception 'غير مسموح'; end if;
  select jsonb_build_object(
    'headcount', (select count(*) from public.employees where active),
    'monthlySalaries', (select coalesce(sum(salary), 0) from public.employees where active),
    'insured', (select count(*) from public.employees where active and insured),
    'today', (select jsonb_build_object(
        'present', count(*) filter (where status in ('present', 'late')), 'late', count(*) filter (where status = 'late'),
        'leave', count(*) filter (where status = 'leave'), 'absent', count(*) filter (where status = 'absent'))
       from public.attendance where day = d),
    'pendingLeaves', (select count(*) from public.leave_requests where status = 'pending'),
    'advances', (select coalesce(sum(public.employee_adv_balance(id)), 0) from public.employees),
    'contracts', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'date', contract_end) order by contract_end), '[]')
       from public.employees where active and contract_end between d - 7 and d + 30),
    'docs', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', e.name, 'title', x.title, 'date', x.expires_on) order by x.expires_on), '[]')
       from public.emp_docs x join public.employees e on e.id = x.employee_id where e.active and x.expires_on between d - 30 and d + 30),
    'birthdays', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'date', birth_date) order by extract(day from birth_date)), '[]')
       from public.employees where active and extract(month from birth_date) = extract(month from d)),
    'holidays', (select coalesce(jsonb_agg(jsonb_build_object('day', day, 'name', name) order by day), '[]') from public.hr_holidays where day between d and d + 45),
    'payrollTrend', (select coalesce(jsonb_agg(jsonb_build_object('month', m, 'net', net, 'cost', cost) order by m), '[]') from (
        select month m, sum(net) net, sum(gross + allowances + overtime + bonus + ins_company - penalty) cost
          from public.payroll where not voided and month >= date_trunc('month', d - interval '5 months')::date group by month) t),
    'noSalary', (select count(*) from public.employees where active and coalesce(salary, 0) = 0)
  ) into v;
  return v;
end $$;

-- ============================ صفحة الموظف (حسابي) ============================
create or replace function public.hr_me()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare e public.employees; d date := public.cairo_today(); m0 date := date_trunc('month', d)::date; v jsonb;
begin
  select * into e from public.employees where profile_id = auth.uid();
  if e.id is null or not public.is_active_user() then return null; end if;
  select jsonb_build_object(
    'id', e.id, 'name', e.name, 'job', e.job, 'hiredOn', e.hired_on, 'mode', public.hr_att_mode(e.id),
    'today', (select to_jsonb(a) - 'in_lat' - 'in_lng' - 'out_lat' - 'out_lng' from public.attendance a where a.employee_id = e.id and a.day = d),
    'month', (select jsonb_build_object('present', count(*) filter (where status in ('present', 'late')), 'late', count(*) filter (where status = 'late'),
                'lateMin', coalesce(sum(late_min) filter (where status = 'late'), 0), 'absent', count(*) filter (where status = 'absent'),
                'leave', count(*) filter (where status = 'leave'))
              from public.attendance where employee_id = e.id and day between m0 and d),
    'balance', public.hr_leave_balance(e.id, null),
    'advance', round(public.employee_adv_balance(e.id), 2),
    'leaves', (select coalesce(jsonb_agg(to_jsonb(l) order by l.from_day desc), '[]') from (select * from public.leave_requests where employee_id = e.id order by from_day desc limit 20) l),
    'payslips', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'month', p.month, 'net', p.net, 'date', p.date) order by p.month desc), '[]')
                   from (select * from public.payroll where employee_id = e.id and not voided order by month desc limit 12) p)
  ) into v;
  return v;
end $$;

-- قسيمة المرتب (للـ HR وللموظف نفسه)
create or replace function public.hr_payslip(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare p public.payroll; e public.employees; s public.app_settings;
begin
  select * into p from public.payroll where id = p_id;
  if p.id is null then raise exception 'القسيمة مش موجودة'; end if;
  select * into e from public.employees where id = p.employee_id;
  if not (public.can_hr() or e.profile_id = auth.uid()) then raise exception 'غير مسموح'; end if;
  select * into s from public.app_settings where id = 1;
  return jsonb_build_object(
    'company', s.company_name, 'logo', s.logo_url, 'month', p.month, 'date', p.date, 'voided', p.voided,
    'employee', jsonb_build_object('name', e.name, 'job', e.job, 'phone', e.phone, 'nationalId', e.national_id, 'payMethod', e.pay_method),
    'gross', p.gross, 'allowances', p.allowances, 'allowanceItems', coalesce(p.details->'allowanceItems', '[]'::jsonb), 'overtime', p.overtime,
    'bonus', p.bonus, 'commission', p.commission, 'adv', p.adv_deduct, 'penalty', p.penalty, 'insurance', p.insurance, 'tax', p.tax,
    'net', p.net, 'daysPaid', p.days_paid, 'details', p.details, 'no', left(p.id::text, 8));
end $$;

-- ============================ الصلاحيات على الدوال ============================
do $$
declare f text;
begin
  foreach f in array array[
    'public.is_hr()', 'public.can_hr()', 'public.hr_att_mode(uuid)', 'public.hr_can_pay()', 'public.hr_is_workday(uuid,date)', 'public.hr_workdays(uuid,date,date)',
    'public.hr_late_minutes(uuid,timestamptz)', 'public.hr_attendance_summary(date)', 'public.attendance_summary(date)', 'public.hr_adv_due()',
    'public.hr_monthly_tax(numeric)', 'public.hr_payroll_preview(date)', 'public.hr_pay_salary(uuid,date,jsonb,uuid,date,text)',
    'public.hr_pay_all(date,uuid,jsonb,date)', 'public.hr_void_salary(uuid,text)', 'public.hr_pay_boxes()',
    'public.hr_give_advance(uuid,numeric,text,uuid,numeric,date,text)', 'public.hr_void_advance(uuid,text)', 'public.hr_set_installment(uuid,numeric)',
    'public.hr_employees()', 'public.hr_save_employee(jsonb)', 'public.hr_set_attendance(uuid,date,text,timestamptz,timestamptz,text)',
    'public.hr_checkin(double precision,double precision)', 'public.hr_leave_balance(uuid,integer)', 'public.hr_request_leave(uuid,text,date,date,text,boolean)',
    'public.hr_decide_leave(uuid,boolean,text)', 'public.hr_cancel_leave(uuid)', 'public.hr_save_overtime(uuid,uuid,date,numeric,numeric,text)',
    'public.hr_delete_overtime(uuid)', 'public.hr_save_holiday(date,text,boolean)', 'public.hr_save_shift(jsonb)', 'public.hr_save_settings(jsonb)',
    'public.hr_save_doc(uuid,text,text,date)', 'public.hr_delete_doc(uuid)', 'public.hr_save_review(uuid,date,integer,text,text)',
    'public.hr_performance(date)', 'public.hr_dashboard()', 'public.hr_me()', 'public.hr_payslip(uuid)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
revoke all on function public.trg_employee_left() from public, anon, authenticated;

-- تم ✔
