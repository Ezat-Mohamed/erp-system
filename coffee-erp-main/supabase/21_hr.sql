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
