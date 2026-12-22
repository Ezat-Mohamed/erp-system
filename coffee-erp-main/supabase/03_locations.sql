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

-- تم ✔
