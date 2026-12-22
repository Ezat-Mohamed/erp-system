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

-- تم ✔
