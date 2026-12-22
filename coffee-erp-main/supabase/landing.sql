-- =====================================================================
--  صفحة الموقع (Landing) + طلبات التواصل — في مشروعك إنت بس (زي vendor_hub.sql)
--  المحتوى بتعدّله من لوحة المزوّد (hacket)، والزوار بيبعتوا طلباتهم من غير تسجيل دخول
--  آمن يتشغل أكتر من مرة، ومحتاج vendor_hub.sql قبله
-- =====================================================================
create table if not exists public.landing_page (
  id         int primary key default 1 check (id = 1),
  content    jsonb not null default '{}'::jsonb,
  published  boolean not null default true,
  updated_at timestamptz not null default now()
);
insert into public.landing_page (id) values (1) on conflict (id) do nothing;

create table if not exists public.landing_leads (
  id         uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name       text not null,
  company    text,
  phone      text not null,
  city       text,
  reps       text,
  message    text,
  source     text,
  status     text not null default 'new' check (status in ('new', 'contacted', 'demo', 'won', 'lost')),
  notes      text,
  updated_at timestamptz not null default now()
);
create index if not exists landing_leads_created on public.landing_leads(created_at desc);

-- الزائر بيقرا المحتوى بس (لو الصفحة منشورة)
create or replace function public.get_landing()
returns jsonb language sql stable security definer set search_path = public as $$
  select case when published then content else null end from public.landing_page where id = 1;
$$;

-- الزائر بيبعت طلب تواصل (بحدود عشان محدش يغرق الجدول)
create or replace function public.submit_lead(p jsonb)
returns text language plpgsql security definer set search_path = public as $$
declare v_name text := left(btrim(coalesce(p->>'name', '')), 80);
  v_phone text := regexp_replace(coalesce(p->>'phone', ''), '[^0-9+]', '', 'g');
begin
  if coalesce(p->>'website', '') <> '' then return 'ok'; end if;          -- فخ للبوتات
  if length(v_name) < 2 then raise exception 'اكتب اسمك'; end if;
  if v_phone !~ '^\+?[0-9]{8,15}$' then raise exception 'رقم الموبايل مش مظبوط'; end if;
  if (select count(*) from public.landing_leads where created_at > now() - interval '10 minutes') >= 30 then
    raise exception 'فيه ضغط دلوقتي، جرّب كمان شوية أو كلمنا واتساب';
  end if;
  if exists (select 1 from public.landing_leads where phone = v_phone and created_at > now() - interval '30 minutes') then return 'ok'; end if;
  insert into public.landing_leads (name, company, phone, city, reps, message, source)
  values (v_name, nullif(left(btrim(coalesce(p->>'company', '')), 120), ''), v_phone, nullif(left(btrim(coalesce(p->>'city', '')), 60), ''),
          nullif(left(btrim(coalesce(p->>'reps', '')), 20), ''), nullif(left(btrim(coalesce(p->>'message', '')), 1000), ''),
          nullif(left(btrim(coalesce(p->>'source', '')), 120), ''));
  return 'ok';
end $$;

alter table public.landing_page enable row level security;
alter table public.landing_leads enable row level security;
drop policy if exists landing_page_vendor on public.landing_page;
create policy landing_page_vendor on public.landing_page for all to authenticated using (public.is_vendor()) with check (public.is_vendor());
drop policy if exists landing_leads_vendor on public.landing_leads;
create policy landing_leads_vendor on public.landing_leads for all to authenticated using (public.is_vendor()) with check (public.is_vendor());
revoke all on public.landing_page, public.landing_leads from anon;
grant select, update on public.landing_page to authenticated;
grant select, update, delete on public.landing_leads to authenticated;
revoke all on function public.get_landing(), public.submit_lead(jsonb) from public;
grant execute on function public.get_landing(), public.submit_lead(jsonb) to anon, authenticated;

do $$ begin
  alter publication supabase_realtime add table public.landing_leads;
exception when duplicate_object then null; when undefined_object then null; end $$;

-- تم ✔
