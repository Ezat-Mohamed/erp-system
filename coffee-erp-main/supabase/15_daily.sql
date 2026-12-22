-- =====================================================================
--  تحديث: الحضور والانصراف • التقفيل اليومي للمندوب • أعمار الديون • سجل التعديلات • النسخة الاحتياطية • وضع «قراءة بس»
--  شغّله مرة واحدة في Supabase → SQL Editor → Run (آمن ويتشغل أكتر من مرة، محتاج 14 قبله)
-- =====================================================================

-- ============================ إعدادات الحضور ============================
alter table public.app_settings
  add column if not exists work_start   time not null default '09:00',
  add column if not exists late_grace   integer not null default 15 check (late_grace >= 0),       -- دقايق سماح
  add column if not exists late_penalty numeric(10,2) not null default 0 check (late_penalty >= 0), -- خصم يوم التأخير
  add column if not exists work_days_month integer not null default 26 check (work_days_month between 20 and 31); -- المرتب ÷ كده = يومية

create table if not exists public.attendance (
  id          uuid primary key default gen_random_uuid(),
  employee_id uuid not null references public.employees(id) on delete cascade,
  day         date not null,
  check_in    timestamptz,
  check_out   timestamptz,
  status      text not null default 'present' check (status in ('present', 'late', 'absent', 'leave', 'off')),
  late_min    integer not null default 0,
  source      text not null default 'manual' check (source in ('shift', 'manual')),
  note        text,
  updated_by  uuid references public.profiles(id) on delete set null,
  updated_at  timestamptz not null default now(),
  unique (employee_id, day)
);

create or replace function public.late_minutes(p_at timestamptz) returns integer
language sql stable security definer set search_path = public as $$
  select greatest(0, floor(extract(epoch from ((p_at at time zone 'Africa/Cairo')::time - s.work_start)) / 60)::int - s.late_grace)
    from public.app_settings s where s.id = 1;
$$;

-- «بدء العمل» = حضور، و«إنهاء العمل» = انصراف (أول بداية في اليوم وآخر نهاية)
create or replace function public.trg_shift_attendance() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_emp uuid; v_day date; v_late int;
begin
  select id into v_emp from public.employees where profile_id = new.rep_id;
  if v_emp is null then return new; end if;
  v_day := (new.started_at at time zone 'Africa/Cairo')::date;
  if tg_op = 'INSERT' then
    v_late := public.late_minutes(new.started_at);
    insert into public.attendance (employee_id, day, check_in, status, late_min, source)
    values (v_emp, v_day, new.started_at, case when v_late > 0 then 'late' else 'present' end, v_late, 'shift')
    on conflict (employee_id, day) do update set
      check_in = least(coalesce(public.attendance.check_in, excluded.check_in), excluded.check_in),
      status = case when public.attendance.source = 'manual' and public.attendance.status in ('leave', 'off') then public.attendance.status
                    when public.attendance.check_in is not null and public.attendance.check_in <= excluded.check_in then public.attendance.status
                    else excluded.status end,
      late_min = case when public.attendance.check_in is not null and public.attendance.check_in <= excluded.check_in then public.attendance.late_min else excluded.late_min end,
      updated_at = now();
  elsif new.ended_at is not null and old.ended_at is null then
    update public.attendance set check_out = greatest(coalesce(check_out, new.ended_at), new.ended_at), updated_at = now()
     where employee_id = v_emp and day = v_day;
  end if;
  return new;
end $$;
drop trigger if exists shift_attendance on public.shifts;
create trigger shift_attendance after insert or update of ended_at on public.shifts for each row execute function public.trg_shift_attendance();

-- تسجيل يدوي (للسواق والموظفين اللي مالهمش «بدء العمل»، أو إجازة/غياب)
create or replace function public.set_attendance(p_emp uuid, p_day date, p_status text, p_in timestamptz default null, p_out timestamptz default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_late int := 0;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if p_status not in ('present', 'late', 'absent', 'leave', 'off', 'clear') then raise exception 'حالة غير صحيحة'; end if;
  if p_status = 'clear' then delete from public.attendance where employee_id = p_emp and day = p_day; return; end if;
  if p_in is not null and p_status in ('present', 'late') then v_late := public.late_minutes(p_in); end if;
  insert into public.attendance (employee_id, day, check_in, check_out, status, late_min, source, note, updated_by)
  values (p_emp, p_day, p_in, p_out, case when p_status in ('present', 'late') then (case when v_late > 0 then 'late' else 'present' end) else p_status end,
          v_late, 'manual', nullif(btrim(coalesce(p_note, '')), ''), auth.uid())
  on conflict (employee_id, day) do update set check_in = coalesce(excluded.check_in, public.attendance.check_in),
    check_out = coalesce(excluded.check_out, public.attendance.check_out), status = excluded.status, late_min = excluded.late_min,
    source = 'manual', note = excluded.note, updated_by = auth.uid(), updated_at = now();
end $$;

-- ملخص الشهر لكل موظف + الخصم المقترح (غياب × اليومية + أيام التأخير × خصم التأخير)
create or replace function public.attendance_summary(p_month date)
returns table (employee_id uuid, work_days int, present int, late_days int, late_min int, absent int, leave_days int, deduction numeric)
language plpgsql stable security definer set search_path = public as $$
declare s public.app_settings; m0 date := date_trunc('month', p_month)::date; m1 date; v_to date;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  select * into s from public.app_settings where id = 1;
  m1 := (m0 + interval '1 month - 1 day')::date;
  v_to := least(m1, public.cairo_today());
  return query
  with days as (
    select d::date as day from generate_series(m0, v_to, interval '1 day') d
     where not (extract(dow from d)::int = any(coalesce(s.weekly_off, '{5}')))
  ), e as (
    -- الغياب التلقائي (يوم شغل من غير «بدء العمل») للمناديب بس؛ الباقي الغياب بيتسجل يدوي
    select x.id, x.salary, x.created_at, exists (select 1 from public.profiles p where p.id = x.profile_id and p.role = 'rep') auto
      from public.employees x where x.active
  ), grid as (
    select e.id, e.salary, e.auto, d.day, a.status, coalesce(a.late_min, 0) lm
      from e cross join days d
      left join public.attendance a on a.employee_id = e.id and a.day = d.day
     where d.day >= (e.created_at at time zone 'Africa/Cairo')::date
  )
  select g.id,
    count(*)::int,
    count(*) filter (where g.status in ('present', 'late'))::int,
    count(*) filter (where g.status = 'late')::int,
    coalesce(sum(g.lm) filter (where g.status = 'late'), 0)::int,
    count(*) filter (where g.status = 'absent' or (g.status is null and g.auto and g.day < public.cairo_today()))::int,
    count(*) filter (where g.status in ('leave', 'off'))::int,
    round(count(*) filter (where g.status = 'absent' or (g.status is null and g.auto and g.day < public.cairo_today())) * max(g.salary) / s.work_days_month
          + count(*) filter (where g.status = 'late') * s.late_penalty, 2)
  from grid g group by g.id;
end $$;

-- ============================ التقفيل اليومي للمندوب ============================
create table if not exists public.day_closings (
  id          uuid primary key default gen_random_uuid(),
  rep_id      uuid not null references public.profiles(id) on delete cascade,
  day         date not null,
  summary     jsonb not null default '{}'::jsonb,
  note        text,
  status      text not null default 'submitted' check (status in ('submitted', 'approved', 'rejected')),
  reviewed_by uuid references public.profiles(id) on delete set null,
  reviewed_at timestamptz,
  review_note text,
  created_at  timestamptz not null default now(),
  unique (rep_id, day)
);

create or replace function public.rep_day_summary(p_rep uuid, p_day date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := coalesce(p_day, public.cairo_today()); v jsonb;
begin
  if not (public.can_account() or public.is_admin() or p_rep = auth.uid()) then raise exception 'غير مسموح'; end if;
  with inv as (
    select i.* from public.invoices i where i.rep_id = p_rep and (i.created_at at time zone 'Africa/Cairo')::date = d
  ), pay as (
    select p.* from public.customer_payments p where p.rep_id = p_rep and p.date = d and not p.voided
  ), ret as (
    select r.* from public.sales_returns r where r.rep_id = p_rep and (r.created_at at time zone 'Africa/Cairo')::date = d and not r.voided
  )
  select jsonb_build_object(
    'day', d,
    'invoices', (select count(*) from inv),
    'customers', (select count(distinct customer_id) from inv),
    'sales', (select coalesce(sum(total), 0) from inv),
    'cashAtSale', (select coalesce(sum(amount), 0) from pay where at_sale),
    'credit', (select coalesce(sum(total), 0) from inv) - (select coalesce(sum(amount), 0) from pay where at_sale),
    'collections', (select coalesce(sum(amount), 0) from pay where not at_sale),
    'cashIn', (select coalesce(sum(amount), 0) from pay),
    'returns', (select coalesce(sum(total), 0) from ret),
    'refunds', (select coalesce(sum(refund), 0) from ret),
    'handedOver', (select coalesce(sum(coalesce(received, amount)), 0) from public.cash_handovers h where h.rep_id = p_rep
                     and (h.created_at at time zone 'Africa/Cairo')::date = d and h.status <> 'rejected'),
    'custody', public.rep_custody(p_rep),
    'van', (select coalesce(jsonb_agg(jsonb_build_object('pid', vs.product_id, 'name', pr.short, 'pieces', vs.qty, 'text', public.fmt_pq(vs.product_id, vs.qty)) order by pr.sort), '[]'::jsonb)
              from public.van_stock vs join public.products pr on pr.id = vs.product_id where vs.rep_id = p_rep and vs.qty > 0),
    'shiftStart', (select min(started_at) from public.shifts where rep_id = p_rep and (started_at at time zone 'Africa/Cairo')::date = d),
    'shiftEnd', (select max(ended_at) from public.shifts where rep_id = p_rep and (started_at at time zone 'Africa/Cairo')::date = d)
  ) into v;
  return v;
end $$;

create or replace function public.submit_closing(p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_sum jsonb; d date := public.cairo_today(); c public.day_closings;
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and role = 'rep' and active) then raise exception 'التقفيل للمندوب بس'; end if;
  select * into c from public.day_closings where rep_id = auth.uid() and day = d;
  if c.status = 'approved' then raise exception 'تقفيل النهارده اتوافق عليه خلاص'; end if;
  v_sum := public.rep_day_summary(auth.uid(), d);
  insert into public.day_closings (rep_id, day, summary, note, status)
  values (auth.uid(), d, v_sum, nullif(btrim(coalesce(p_note, '')), ''), 'submitted')
  on conflict (rep_id, day) do update set summary = excluded.summary, note = excluded.note, status = 'submitted',
    reviewed_by = null, reviewed_at = null, review_note = null, created_at = now();
  return v_sum;
end $$;

create or replace function public.review_closing(p_id uuid, p_approve boolean, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not (public.is_admin() or public.is_accountant()) then raise exception 'غير مسموح'; end if;
  if not p_approve and nullif(btrim(coalesce(p_note, '')), '') is null then raise exception 'اكتب سبب الرفض عشان المندوب يعرف يصلّح إيه'; end if;
  update public.day_closings set status = case when p_approve then 'approved' else 'rejected' end, reviewed_by = auth.uid(), reviewed_at = now(),
    review_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  if not found then raise exception 'التقفيل مش موجود'; end if;
end $$;

-- ============================ أعمار الديون ============================
-- اللي على العميل بيتوزع على آخر فواتيره (الدفع بيقفل الأقدم الأول)، وكل جزء بيتحسب عمره من تاريخ فاتورته
create or replace function public.customer_aging()
returns table (customer_id uuid, balance numeric, d0_30 numeric, d31_60 numeric, d61_90 numeric, d90p numeric, oldest_days int)
language sql stable security definer set search_path = public as $$
  with bal as (
    select l.party_id cid, sum(l.debit - l.credit) b
      from public.journal_lines l where l.account_id = public.acc_id('ar') and l.party_id is not null
     group by l.party_id having sum(l.debit - l.credit) > 0.005
  ), deb as (
    select l.party_id cid, e.date, l.debit,
           sum(l.debit) over (partition by l.party_id order by e.date desc, e.no desc, l.id rows unbounded preceding) run
      from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
     where l.account_id = public.acc_id('ar') and l.debit > 0 and l.party_id in (select cid from bal)
  ), part as (
    select d.cid, (public.cairo_today() - d.date) age, greatest(0, least(d.debit, b.b - (d.run - d.debit))) amt
      from deb d join bal b on b.cid = d.cid
  )
  select b.cid, round(b.b, 2),
    round(coalesce(sum(p.amt) filter (where p.age <= 30), 0), 2),
    round(coalesce(sum(p.amt) filter (where p.age between 31 and 60), 0), 2),
    round(coalesce(sum(p.amt) filter (where p.age between 61 and 90), 0), 2),
    round(coalesce(sum(p.amt) filter (where p.age > 90), 0), 2),
    coalesce(max(p.age) filter (where p.amt > 0), 0)::int
  from bal b left join part p on p.cid = b.cid
  where public.can_account() or public.can_see_customer(b.cid)
  group by b.cid, b.b;
$$;

-- ============================ سجل التعديلات ============================
create table if not exists public.audit_log (
  id         bigint generated always as identity primary key,
  at         timestamptz not null default now(),
  user_id    uuid,
  user_name  text,
  action     text not null,
  table_name text not null,
  row_id     text,
  label      text,
  changes    jsonb
);
create index if not exists audit_log_at on public.audit_log(at desc);

create or replace function public.trg_audit() returns trigger
language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb; ch jsonb := '{}'::jsonb; k text; v_skip text[] := array['updated_at', 'status_at', 'stock', 'last_visit'];
  v_label text; v_row jsonb;
begin
  if auth.uid() is null then return coalesce(new, old); end if;   -- تغييرات السيستم نفسه
  o := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  n := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  -- تعديل الصف في نفس الدقيقة اللي اتعمل فيها = جزء من إنشاءه، مش تعديل
  if tg_op = 'UPDATE' and o ? 'created_at' and (o->>'created_at')::timestamptz > now() - interval '1 minute' then return new; end if;
  if tg_op = 'UPDATE' then
    for k in select jsonb_object_keys(n) loop
      continue when k = any(v_skip);
      if (o->k) is distinct from (n->k) then ch := ch || jsonb_build_object(k, jsonb_build_array(o->k, n->k)); end if;
    end loop;
    if ch = '{}'::jsonb then return new; end if;
  elsif tg_op = 'DELETE' then ch := o;
  else ch := n;
  end if;
  v_row := coalesce(n, o);
  v_label := coalesce(v_row->>'shop', v_row->>'name', v_row->>'customer_name', case when v_row ? 'no' then '#' || (v_row->>'no') end, v_row->>'memo');
  insert into public.audit_log (user_id, user_name, action, table_name, row_id, label, changes)
  values (auth.uid(), (select name from public.profiles where id = auth.uid()), lower(tg_op), tg_table_name, v_row->>'id', v_label, ch);
  return coalesce(new, old);
end $$;

do $$
declare t text;
begin
  foreach t in array array['customers', 'products', 'product_costs', 'invoices', 'customer_payments', 'treasury_tx', 'emp_advances', 'payroll',
                           'profiles', 'app_settings', 'offers', 'sales_returns', 'employees', 'accounts', 'cash_categories'] loop
    if to_regclass('public.' || t) is not null then
      execute format('drop trigger if exists audit_trg on public.%I', t);
      execute format('create trigger audit_trg after update or delete on public.%I for each row execute function public.trg_audit()', t);
    end if;
  end loop;
  drop trigger if exists audit_trg on public.attendance;
  drop trigger if exists audit_trg on public.day_closings;
  -- القيود اليدوية والعروض والأصناف الجديدة بتتسجل وقت إنشاءها كمان
  drop trigger if exists audit_ins on public.journal_entries;
  create trigger audit_ins after insert on public.journal_entries for each row when (new.source = 'manual') execute function public.trg_audit();
  drop trigger if exists audit_ins on public.products;
  create trigger audit_ins after insert on public.products for each row execute function public.trg_audit();
  drop trigger if exists audit_ins on public.offers;
  create trigger audit_ins after insert on public.offers for each row execute function public.trg_audit();
end $$;

-- ============================ النسخة الاحتياطية ============================
create or replace function public.backup_data() returns jsonb
language plpgsql security definer set search_path = public as $$
declare t text; v jsonb := jsonb_build_object('version', 15, 'at', now(), 'company', (select company_name from public.app_settings where id = 1)); r jsonb;
begin
  foreach t in array array['app_settings', 'license', 'branches', 'profiles', 'employees', 'products', 'product_costs', 'offers', 'customers',
    'warehouses', 'warehouse_stock', 'van_stock', 'load_requests', 'stock_moves', 'batches', 'stock_counts', 'suppliers',
    'invoices', 'invoice_items', 'invoice_edit_requests', 'customer_payments', 'cash_handovers', 'sales_returns',
    'accounts', 'journal_entries', 'journal_lines', 'cash_categories', 'treasury_tx', 'emp_advances', 'payroll',
    'calls', 'shifts', 'attendance', 'day_closings'] loop
    if to_regclass('public.' || t) is not null then
      execute format('select coalesce(jsonb_agg(x), ''[]''::jsonb) from public.%I x', t) into r;
      v := v || jsonb_build_object(t, r);
    end if;
  end loop;
  return v;
end $$;
create or replace function public.admin_backup() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  return public.backup_data();
end $$;
create or replace function public.vendor_backup(p_secret text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_err text;
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then return jsonb_build_object('error', v_err); end if;
  return public.backup_data();
end $$;

-- ============================ وضع «قراءة بس» ============================
-- plan = 'readonly' أو الاشتراك متأخر وعدّى أيام السماح و overdue_action = 'readonly'
alter table public.license drop constraint if exists license_plan_check;
alter table public.license add constraint license_plan_check check (plan in ('trial', 'active', 'suspended', 'readonly'));
alter table public.license add column if not exists overdue_action text not null default 'lock' check (overdue_action in ('lock', 'readonly'));

create or replace function public.license_locked() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select plan = 'suspended'
                       or (plan = 'trial' and trial_until is not null and trial_until < now())
                       or (plan = 'active' and overdue_action = 'lock' and paid_until is not null and paid_until + make_interval(days => grace_days) < now())
                     from public.license where id = 1), false);
$$;
create or replace function public.license_readonly() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select plan = 'readonly'
                       or (plan = 'active' and overdue_action = 'readonly' and paid_until is not null and paid_until + make_interval(days => grace_days) < now())
                     from public.license where id = 1), false);
$$;
create or replace function public.block_in_maintenance()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.license_locked() then
    raise exception 'الفترة التجريبية خلصت أو الاشتراك موقوف. تواصل مع مزوّد النظام لتفعيله.';
  end if;
  if public.license_readonly() then
    raise exception 'النظام في وضع «قراءة بس» لحد تجديد الاشتراك. تقدر تشوف بياناتك بس مش هينفع تسجّل حاجة جديدة. تواصل مع مزوّد النظام';
  end if;
  if coalesce((select maintenance from public.app_settings where id = 1), false) and not public.is_admin() then
    raise exception 'التطبيق في الصيانة دلوقتي، جرّب بعد شوية';
  end if;
  return new;
end $$;
-- الحماية على الجداول اللي بيتسجل فيها شغل جديد
do $$
declare t text;
begin
  foreach t in array array['invoices', 'customer_payments', 'customers', 'cash_handovers', 'calls', 'attendance', 'day_closings', 'journal_entries'] loop
    if to_regclass('public.' || t) is not null then
      execute format('drop trigger if exists maintenance_guard on public.%I', t);
      execute format('create trigger maintenance_guard before insert on public.%I for each row execute function public.block_in_maintenance()', t);
    end if;
  end loop;
end $$;

create or replace function public.get_public_info()
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'company', s.company_name, 'tagline', s.company_tagline, 'logo', s.logo_url,
    'maintenance', jsonb_build_object('on', s.maintenance, 'message', s.maintenance_message, 'phone', s.maintenance_phone, 'until', s.maintenance_until),
    'license', (select jsonb_build_object('plan', l.plan, 'trialUntil', l.trial_until, 'locked', public.license_locked(), 'readOnly', public.license_readonly(),
                       'clientName', l.client_name, 'vendorName', l.vendor_name, 'vendorPhone', l.vendor_phone,
                       'paidUntil', l.paid_until, 'graceDays', l.grace_days, 'suspendMessage', l.suspend_message, 'notice', l.notice)
                  from public.license l where l.id = 1))
  from public.app_settings s where s.id = 1;
$$;

-- لوحة المزوّد: حالة القراءة بس + نوع الإيقاف التلقائي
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
      'overdueAction', l.overdue_action, 'locked', public.license_locked(), 'readOnly', public.license_readonly(), 'updatedAt', l.updated_at),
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
    'schema', 15,
    'now', now()) into v;
  return v;
end $$;

create or replace function public.vendor_update(p_secret text, p_patch jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare p jsonb := coalesce(p_patch, '{}'::jsonb); v_err text;
begin
  v_err := public.vendor_check(p_secret);
  if v_err is not null then return jsonb_build_object('error', v_err); end if;
  if p ? 'plan' and p->>'plan' not in ('trial', 'active', 'suspended', 'readonly') then raise exception 'حالة غير صحيحة'; end if;
  if p ? 'overdueAction' and p->>'overdueAction' not in ('lock', 'readonly') then raise exception 'نوع الإيقاف غير صحيح'; end if;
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
    overdue_action  = case when p ? 'overdueAction' then p->>'overdueAction' else overdue_action end,
    updated_at      = now()
   where id = 1;
  return public.vendor_status(p_secret);
end $$;

-- ============================ الصلاحيات ============================
alter table public.attendance enable row level security;
alter table public.day_closings enable row level security;
alter table public.audit_log enable row level security;
drop policy if exists attendance_select on public.attendance;
create policy attendance_select on public.attendance for select to authenticated
  using (public.can_account() or employee_id in (select id from public.employees where profile_id = auth.uid()));
drop policy if exists day_closings_select on public.day_closings;
create policy day_closings_select on public.day_closings for select to authenticated
  using (public.is_admin() or public.is_accountant() or rep_id = auth.uid());
drop policy if exists audit_log_select on public.audit_log;
create policy audit_log_select on public.audit_log for select to authenticated using (public.is_admin());
revoke all on public.attendance, public.day_closings, public.audit_log from anon;
grant select on public.attendance, public.day_closings, public.audit_log to authenticated;

revoke all on function public.trg_shift_attendance(), public.trg_audit(), public.backup_data() from public, anon, authenticated;
revoke all on function public.late_minutes(timestamptz), public.set_attendance(uuid, date, text, timestamptz, timestamptz, text), public.attendance_summary(date),
  public.rep_day_summary(uuid, date), public.submit_closing(text), public.review_closing(uuid, boolean, text), public.customer_aging(),
  public.admin_backup(), public.license_readonly() from public, anon;
grant execute on function public.late_minutes(timestamptz), public.set_attendance(uuid, date, text, timestamptz, timestamptz, text), public.attendance_summary(date),
  public.rep_day_summary(uuid, date), public.submit_closing(text), public.review_closing(uuid, boolean, text), public.customer_aging(),
  public.admin_backup(), public.license_readonly() to authenticated;
revoke all on function public.vendor_backup(text) from public;
grant execute on function public.vendor_backup(text) to anon, authenticated;
grant execute on function public.license_readonly() to anon;

do $$ begin
  alter publication supabase_realtime add table public.day_closings;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.attendance;
exception when duplicate_object then null; when undefined_object then null; end $$;

-- تم ✔
