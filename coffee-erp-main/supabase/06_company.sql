-- =====================================================================
--  تحديث: إعدادات الشركة + التكاليف العامة + الفترة التجريبية (الديمو) والتفعيل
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

-- تم ✔
