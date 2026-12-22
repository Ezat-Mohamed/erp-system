-- =====================================================================
--  لوحة المزوّد: الجدول اللي بيتحفظ فيه بيانات الشركات (في مشروع Supabase بتاعك إنت بس، مش مشاريع العملاء)
--  شغّله مرة واحدة في مشروعك → SQL Editor → Run
--  بعد كده: Authentication → Users → Add user → إيميلك وكلمة سر قوية (Auto Confirm)
--  وبعدين شغّل السطر ده بإيميلك عشان تبقى «مزوّد»:
--     insert into public.vendor_admins (user_id) select id from auth.users where email = 'your@email.com' on conflict do nothing;
-- =====================================================================
create table if not exists public.vendor_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
alter table public.vendor_admins enable row level security;
drop policy if exists vendor_admins_self on public.vendor_admins;
create policy vendor_admins_self on public.vendor_admins for select to authenticated using (user_id = auth.uid());
revoke all on public.vendor_admins from anon;
grant select on public.vendor_admins to authenticated;

create or replace function public.is_vendor() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.vendor_admins where user_id = auth.uid());
$$;

create table if not exists public.vendor_clients (
  id         uuid primary key default gen_random_uuid(),
  owner      uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name       text not null,
  url        text not null,
  anon_key   text not null,
  secret     text,
  created_at timestamptz not null default now()
);
-- رابط موقع الشركة (لزرار «ادخل كأدمن»)
alter table public.vendor_clients add column if not exists app_url text;
alter table public.vendor_clients enable row level security;
drop policy if exists vendor_clients_own on public.vendor_clients;
create policy vendor_clients_own on public.vendor_clients for all to authenticated
  using (owner = auth.uid() and public.is_vendor()) with check (owner = auth.uid() and public.is_vendor());
revoke all on public.vendor_clients from anon;
grant select, insert, update, delete on public.vendor_clients to authenticated;
revoke all on function public.is_vendor() from public, anon;
grant execute on function public.is_vendor() to authenticated;

-- سجل دفعات اشتراك الشركات
create table if not exists public.vendor_payments (
  id         uuid primary key default gen_random_uuid(),
  owner      uuid not null default auth.uid() references auth.users(id) on delete cascade,
  client_id  uuid not null references public.vendor_clients(id) on delete cascade,
  amount     numeric(12,2) not null check (amount > 0),
  paid_at    date not null default current_date,
  months     integer not null default 1 check (months >= 0),
  method     text,
  note       text,
  created_at timestamptz not null default now()
);
alter table public.vendor_payments enable row level security;
drop policy if exists vendor_payments_own on public.vendor_payments;
create policy vendor_payments_own on public.vendor_payments for all to authenticated
  using (owner = auth.uid() and public.is_vendor()) with check (owner = auth.uid() and public.is_vendor());
revoke all on public.vendor_payments from anon;
grant select, insert, update, delete on public.vendor_payments to authenticated;

-- تم ✔
