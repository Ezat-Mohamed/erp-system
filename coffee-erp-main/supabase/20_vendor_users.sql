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
