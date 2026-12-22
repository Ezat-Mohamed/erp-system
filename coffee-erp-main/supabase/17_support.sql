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
