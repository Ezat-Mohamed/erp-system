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

-- تم ✔
