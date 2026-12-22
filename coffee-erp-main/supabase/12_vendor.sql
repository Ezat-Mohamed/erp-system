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

-- تم ✔
