-- =====================================================================
--  تحديث: الخزنة والمصروفات • فودافون كاش وإنستاباي • الموظفين والسلف والمرتبات • الفروع
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run
--  آمن: مش بيمسح أي بيانات، وينفع يتشغل أكتر من مرة. محتاج 07 و 08 و 09 يكونوا اتشغلوا قبله.
-- =====================================================================

-- ============================ الفروع ============================
create table if not exists public.branches (
  id         uuid primary key default gen_random_uuid(),
  name       text not null unique,
  active     boolean not null default true,
  sort       int not null default 0,
  created_at timestamptz not null default now()
);
insert into public.branches (name) select 'الفرع الرئيسي' where not exists (select 1 from public.branches);

create or replace function public.main_branch() returns uuid
language sql stable security definer set search_path = public as $$
  select id from public.branches order by active desc, sort, created_at limit 1;
$$;

alter table public.profiles   add column if not exists branch_id uuid references public.branches(id) on delete set null;
alter table public.warehouses add column if not exists branch_id uuid references public.branches(id) on delete set null;
alter table public.accounts   add column if not exists branch_id uuid references public.branches(id) on delete set null;
alter table public.journal_entries add column if not exists branch_id uuid references public.branches(id) on delete set null;
create index if not exists journal_entries_branch on public.journal_entries(branch_id);
create or replace function public.my_branch() returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select branch_id from public.profiles where id = auth.uid()), public.main_branch());
$$;

update public.profiles   set branch_id = public.main_branch() where branch_id is null and role <> 'admin';
update public.warehouses set branch_id = public.main_branch() where branch_id is null;
update public.accounts   set branch_id = public.main_branch() where branch_id is null and kind is not null;

-- أي موظف أو مخزن أو خزنة جديدة بتروح للفرع الرئيسي لو مختارتلهاش فرع
create or replace function public.trg_default_branch() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.branch_id is null then
    if tg_table_name = 'profiles' then
      if (to_jsonb(new)->>'role') = 'admin' then return new; end if;
    elsif tg_table_name = 'accounts' then
      if (to_jsonb(new)->>'kind') is null then return new; end if;
    end if;
    new.branch_id := public.main_branch();
  end if;
  return new;
end $$;
drop trigger if exists default_branch on public.profiles;
create trigger default_branch before insert on public.profiles for each row execute function public.trg_default_branch();
drop trigger if exists default_branch on public.warehouses;
create trigger default_branch before insert on public.warehouses for each row execute function public.trg_default_branch();
drop trigger if exists default_branch on public.accounts;
create trigger default_branch before insert or update of kind on public.accounts for each row execute function public.trg_default_branch();

-- كل قيد بيتسجل على فرع: الفاتورة والتحصيل والتوريد على فرع المندوب، والباقي على فرع اللي سجّله
create or replace function public.trg_entry_branch() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_rep uuid;
begin
  if new.branch_id is not null then return new; end if;
  if new.source = 'invoice' then select rep_id into v_rep from public.invoices where id = new.source_id;
  elsif new.source = 'payment' then select rep_id into v_rep from public.customer_payments where id = new.source_id;
  elsif new.source = 'handover' then select rep_id into v_rep from public.cash_handovers where id = new.source_id;
  elsif new.source = 'reversal' and new.reverses is not null then
    select branch_id into new.branch_id from public.journal_entries where id = new.reverses;
    if new.branch_id is not null then return new; end if;
  end if;
  if v_rep is not null then select branch_id into new.branch_id from public.profiles where id = v_rep; end if;
  if new.branch_id is null then new.branch_id := public.my_branch(); end if;
  return new;
end $$;
drop trigger if exists entry_branch on public.journal_entries;
create trigger entry_branch before insert on public.journal_entries for each row execute function public.trg_entry_branch();

-- القيود القديمة: على فرع المندوب لو ليها مندوب، وإلا الفرع الرئيسي
update public.journal_entries e set branch_id = coalesce(
  (select p.branch_id from public.invoices i join public.profiles p on p.id = i.rep_id where e.source = 'invoice' and i.id = e.source_id),
  (select p.branch_id from public.customer_payments x join public.profiles p on p.id = x.rep_id where e.source = 'payment' and x.id = e.source_id),
  (select p.branch_id from public.cash_handovers x join public.profiles p on p.id = x.rep_id where e.source = 'handover' and x.id = e.source_id),
  public.main_branch())
 where e.branch_id is null;

-- ============================ توسيع الحسابات ============================
alter table public.accounts drop constraint if exists accounts_kind_check;
alter table public.accounts add constraint accounts_kind_check check (kind in ('cash', 'bank', 'wallet'));
alter table public.accounts drop constraint if exists accounts_party_check;
alter table public.accounts add constraint accounts_party_check check (party in ('customer', 'supplier', 'rep', 'employee'));
alter table public.journal_lines drop constraint if exists journal_lines_party_type_check;
alter table public.journal_lines add constraint journal_lines_party_type_check check (party_type in ('customer', 'supplier', 'rep', 'employee'));
alter table public.journal_entries drop constraint if exists journal_entries_source_check;
alter table public.journal_entries add constraint journal_entries_source_check check (source in (
  'manual', 'invoice', 'payment', 'handover', 'purchase', 'stock', 'opening', 'receipt', 'disbursement', 'bill', 'adjust', 'reversal',
  'treasury', 'transfer', 'advance', 'payroll'));

-- كود جديد تحت مجموعة (أكبر كود + 1)
create or replace function public.next_account_code(p_parent uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare v_pcode text; v_max bigint;
begin
  select code into v_pcode from public.accounts where id = p_parent;
  select max(code::bigint) into v_max from public.accounts where parent_id = p_parent and code ~ '^[0-9]+$';
  if v_max is null then return v_pcode || '01'; end if;
  loop
    v_max := v_max + 1;
    exit when not exists (select 1 from public.accounts where code = v_max::text);
  end loop;
  return v_max::text;
end $$;

-- حسابات جديدة: فودافون كاش، إنستاباي، سلف العاملين، المرتبات، إيرادات أخرى، مصروفات إدارية وبيع، عمولات تحويل
do $$
declare g_cur uuid; g_exp uuid; g_rev uuid; v uuid;
begin
  select parent_id into g_cur from public.accounts where sys = 'cash_main';
  select parent_id into g_exp from public.accounts where sys = 'comm_exp';
  select parent_id into g_rev from public.accounts where sys = 'sales';
  if not exists (select 1 from public.accounts where sys = 'vodafone') then
    insert into public.accounts (code, name, type, parent_id, kind, sys) values (public.next_account_code(g_cur), 'فودافون كاش', 'asset', g_cur, 'wallet', 'vodafone');
  end if;
  if not exists (select 1 from public.accounts where sys = 'instapay') then
    insert into public.accounts (code, name, type, parent_id, kind, sys) values (public.next_account_code(g_cur), 'إنستاباي', 'asset', g_cur, 'wallet', 'instapay');
  end if;
  if not exists (select 1 from public.accounts where sys = 'emp_adv') then
    insert into public.accounts (code, name, type, parent_id, party, sys) values (public.next_account_code(g_cur), 'سلف العاملين', 'asset', g_cur, 'employee', 'emp_adv');
  end if;
  if not exists (select 1 from public.accounts where sys = 'salaries') then
    select id into v from public.accounts where code = '6102' and sys is null and not is_group and type = 'expense';
    if v is not null then update public.accounts set sys = 'salaries' where id = v;
    else insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_exp), 'مرتبات وأجور', 'expense', g_exp, 'salaries'); end if;
  end if;
  if not exists (select 1 from public.accounts where sys = 'other_income') then
    select id into v from public.accounts where code = '4102' and sys is null and not is_group and type = 'revenue';
    if v is not null then update public.accounts set sys = 'other_income' where id = v;
    else insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_rev), 'إيرادات أخرى', 'revenue', g_rev, 'other_income'); end if;
  end if;
  if not exists (select 1 from public.accounts where sys = 'admin_exp') then
    insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_exp), 'مصروفات إدارية', 'expense', g_exp, 'admin_exp');
  end if;
  if not exists (select 1 from public.accounts where sys = 'selling_exp') then
    insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_exp), 'مصروفات بيع وتسويق', 'expense', g_exp, 'selling_exp');
  end if;
  if not exists (select 1 from public.accounts where sys = 'transfer_fee') then
    insert into public.accounts (code, name, type, parent_id, sys) values (public.next_account_code(g_exp), 'عمولات تحويل وبنوك', 'expense', g_exp, 'transfer_fee');
  end if;
end $$;

-- ============================ أبواب الخزنة (بنود الصرف والإيراد) ============================
create table if not exists public.cash_categories (
  id         uuid primary key default gen_random_uuid(),
  kind       text not null check (kind in ('in', 'out')),
  grp        text not null,
  name       text not null,
  account_id uuid not null references public.accounts(id) on delete restrict,
  needs_rep  boolean not null default false,      -- مصروفات العربيات: تختار العربية (المندوب)
  sort       int not null default 0,
  active     boolean not null default true,
  created_at timestamptz not null default now(),
  unique (kind, grp, name)
);

do $$
declare a_car uuid; a_rent uuid; a_util uuid; a_admin uuid; a_sell uuid; a_misc uuid; a_draw uuid; a_oi uuid; r record; i int := 0;
begin
  if exists (select 1 from public.cash_categories) then return; end if;
  select id into a_admin from public.accounts where sys = 'admin_exp';
  select id into a_sell from public.accounts where sys = 'selling_exp';
  select id into a_draw from public.accounts where sys = 'drawings';
  select id into a_oi from public.accounts where sys = 'other_income';
  select id into a_misc from public.accounts where code = '6108' and not is_group and type = 'expense';
  a_misc := coalesce(a_misc, a_admin);
  select id into a_car from public.accounts where code = '6103' and not is_group and type = 'expense';
  select id into a_rent from public.accounts where code = '6104' and not is_group and type = 'expense';
  select id into a_util from public.accounts where code = '6105' and not is_group and type = 'expense';
  a_car := coalesce(a_car, a_misc); a_rent := coalesce(a_rent, a_admin); a_util := coalesce(a_util, a_admin);
  for r in select * from (values
    ('out', 'مصروفات سيارات', 'بنزين', a_car, true), ('out', 'مصروفات سيارات', 'زيت', a_car, true),
    ('out', 'مصروفات سيارات', 'صيانة', a_car, true), ('out', 'مصروفات سيارات', 'كاوتش', a_car, true),
    ('out', 'مصروفات سيارات', 'غسيل', a_car, true), ('out', 'مصروفات سيارات', 'مرور ورخص', a_car, true),
    ('out', 'إيجارات', 'المكتب', a_rent, false), ('out', 'إيجارات', 'الجراج', a_rent, false),
    ('out', 'مرافق', 'كهرباء', a_util, false), ('out', 'مرافق', 'مياه', a_util, false), ('out', 'مرافق', 'تليفونات وإنترنت', a_util, false),
    ('out', 'مصروفات إدارية', 'صيانة', a_admin, false), ('out', 'مصروفات إدارية', 'أثاث ومعدات مكتب', a_admin, false),
    ('out', 'مصروفات إدارية', 'أدوات مكتبية', a_admin, false),
    ('out', 'مصروفات بيع', 'نثريات', a_sell, false), ('out', 'مصروفات بيع', 'ضيافة', a_sell, false),
    ('out', 'مصروفات بيع', 'سمسرة', a_sell, false), ('out', 'مصروفات بيع', 'هدايا', a_sell, false),
    ('out', 'مصروفات بيع', 'تبرعات', a_sell, false), ('out', 'مصروفات بيع', 'دعاية وإعلان', a_sell, false),
    ('out', 'مسحوبات', 'مسحوبات شخصية', a_draw, false),
    ('in', 'إيرادات', 'إيرادات أخرى', a_oi, false), ('in', 'تمويل', 'إيداع من المالك', a_draw, false),
    ('in', 'تمويل', 'رصيد أول المدة', (select id from public.accounts where sys = 'opening'), false)
  ) as t(kind, grp, name, acc, needs_rep) loop
    i := i + 1;
    insert into public.cash_categories (kind, grp, name, account_id, needs_rep, sort) values (r.kind, r.grp, r.name, r.acc, r.needs_rep, i);
  end loop;
end $$;

insert into public.cash_categories (kind, grp, name, account_id, sort)
  select 'in', 'تمويل', 'رصيد أول المدة', (select id from public.accounts where sys = 'opening'), 0
   where not exists (select 1 from public.cash_categories where kind = 'in' and name = 'رصيد أول المدة');

-- ============================ حركات الخزنة ============================
create sequence if not exists public.treasury_no_seq start 1;
create table if not exists public.treasury_tx (
  id          uuid primary key default gen_random_uuid(),
  no          bigint not null unique default nextval('public.treasury_no_seq'),
  date        date not null default public.cairo_today(),
  kind        text not null check (kind in ('in', 'out', 'transfer')),
  box_id      uuid not null references public.accounts(id) on delete restrict,
  box_to      uuid references public.accounts(id) on delete restrict,
  category_id uuid references public.cash_categories(id) on delete restrict,
  account_id  uuid references public.accounts(id) on delete restrict,
  amount      numeric(14,2) not null check (amount > 0),
  fee         numeric(14,2) not null default 0 check (fee >= 0),
  payee       text,
  note        text,
  rep_id      uuid references public.profiles(id) on delete set null,
  branch_id   uuid references public.branches(id) on delete set null,
  entry_id    uuid references public.journal_entries(id) on delete set null,
  voided      boolean not null default false,
  void_reason text,
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now()
);
create index if not exists treasury_tx_date on public.treasury_tx(date);

create or replace function public.box_branch(p_box uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select branch_id from public.accounts where id = p_box), public.main_branch());
$$;
create or replace function public.check_box(p_box uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from public.accounts where id = p_box and kind is not null and active and not is_group) then
    raise exception 'اختار الخزنة'; end if;
end $$;

-- رصيد الخزنة، والخزنة النقدية أو المحفظة مينفعش تصرف منها أكتر من اللي فيها (البنك عادي)
create or replace function public.box_balance(p_box uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(debit - credit), 0)::numeric from public.journal_lines where account_id = p_box;
$$;
create or replace function public.check_funds(p_box uuid, p_amount numeric) returns void
language plpgsql stable security definer set search_path = public as $$
declare v_bal numeric;
begin
  if (select kind from public.accounts where id = p_box) = 'bank' then return; end if;
  v_bal := public.box_balance(p_box);
  if p_amount > v_bal + 0.004 then
    raise exception 'رصيد «%» مش كفاية: فيها % بس. لو الخزنة ليها رصيد قديم سجّله الأول «رصيد أول المدة»',
      (select name from public.accounts where id = p_box), round(v_bal, 2);
  end if;
end $$;

-- وارد / منصرف على باب من أبواب الخزنة
create or replace function public.record_cash(p_kind text, p_date date, p_box uuid, p_category uuid, p_amount numeric,
  p_payee text default null, p_note text default null, p_rep uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare c public.cash_categories; v_amt numeric := round(coalesce(p_amount, 0), 2); v_id uuid; v_e uuid; v_memo text; v_b uuid;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if p_kind not in ('in', 'out') then raise exception 'نوع الحركة غير صحيح'; end if;
  if v_amt <= 0 then raise exception 'اكتب مبلغ صحيح'; end if;
  perform public.check_box(p_box);
  select * into c from public.cash_categories where id = p_category;
  if c.id is null or not c.active or c.kind <> p_kind then raise exception 'اختار البند'; end if;
  if exists (select 1 from public.accounts where id = c.account_id and party is not null) then
    raise exception 'البند ده محتاج طرف (عميل/مورد). استعمل سندات القبض والصرف'; end if;
  if c.needs_rep and p_rep is null then raise exception 'اختار العربية (المندوب)'; end if;
  if p_kind = 'out' then perform public.check_funds(p_box, v_amt); end if;
  v_b := public.box_branch(p_box);
  v_memo := c.grp || ' — ' || c.name || coalesce(' • ' || nullif(btrim(p_payee), ''), '') || coalesce(' • ' || nullif(btrim(p_note), ''), '');
  insert into public.treasury_tx (date, kind, box_id, category_id, account_id, amount, payee, note, rep_id, branch_id, created_by)
  values (coalesce(p_date, public.cairo_today()), p_kind, p_box, c.id, c.account_id, v_amt, nullif(btrim(coalesce(p_payee, '')), ''),
          nullif(btrim(coalesce(p_note, '')), ''), p_rep, v_b, auth.uid())
  returning id into v_id;
  if p_kind = 'out' then
    v_e := public.post_entry(p_date, v_memo, 'treasury', v_id, jsonb_build_array(
      jsonb_build_object('acc', c.account_id, 'dr', v_amt), jsonb_build_object('acc', p_box, 'cr', v_amt)));
  else
    v_e := public.post_entry(p_date, v_memo, 'treasury', v_id, jsonb_build_array(
      jsonb_build_object('acc', p_box, 'dr', v_amt), jsonb_build_object('acc', c.account_id, 'cr', v_amt)));
  end if;
  update public.journal_entries set branch_id = v_b where id = v_e;
  update public.treasury_tx set entry_id = v_e where id = v_id;
  return v_id;
end $$;

-- تحويل بين خزنتين (مثلاً من فودافون كاش للخزنة، أو تسليم نقدية الفرع للإدارة) ومعاه عمولة التحويل لو فيه
create or replace function public.transfer_cash(p_date date, p_from uuid, p_to uuid, p_amount numeric, p_fee numeric default 0, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_amt numeric := round(coalesce(p_amount, 0), 2); v_fee numeric := round(coalesce(p_fee, 0), 2); v_id uuid; v_e uuid; v_memo text;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  perform public.check_box(p_from); perform public.check_box(p_to);
  if p_from = p_to then raise exception 'اختار خزنتين مختلفين'; end if;
  if v_amt <= 0 then raise exception 'اكتب مبلغ صحيح'; end if;
  if v_fee < 0 then raise exception 'العمولة غلط'; end if;
  perform public.check_funds(p_from, v_amt + v_fee);
  v_memo := 'تحويل من ' || (select name from public.accounts where id = p_from) || ' إلى ' || (select name from public.accounts where id = p_to)
            || coalesce(' • ' || nullif(btrim(p_note), ''), '');
  insert into public.treasury_tx (date, kind, box_id, box_to, amount, fee, note, branch_id, created_by)
  values (coalesce(p_date, public.cairo_today()), 'transfer', p_from, p_to, v_amt, v_fee, nullif(btrim(coalesce(p_note, '')), ''), public.box_branch(p_from), auth.uid())
  returning id into v_id;
  v_e := public.post_entry(p_date, v_memo, 'transfer', v_id, jsonb_build_array(
    jsonb_build_object('acc', p_to, 'dr', v_amt),
    jsonb_build_object('sys', 'transfer_fee', 'dr', v_fee),
    jsonb_build_object('acc', p_from, 'cr', v_amt + v_fee)));
  update public.journal_entries set branch_id = public.box_branch(p_from) where id = v_e;
  update public.treasury_tx set entry_id = v_e where id = v_id;
  return v_id;
end $$;

create or replace function public.void_cash(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare t public.treasury_tx; v_lock date;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'اكتب سبب الإلغاء'; end if;
  select * into t from public.treasury_tx where id = p_id for update;
  if t.id is null or t.voided then raise exception 'الحركة مش موجودة أو اتلغت قبل كده'; end if;
  select books_locked_until into v_lock from public.app_settings where id = 1;
  if v_lock is not null and t.date <= v_lock then raise exception 'الدفاتر مقفولة لحد %', to_char(v_lock, 'YYYY-MM-DD'); end if;
  if t.entry_id is not null then perform public.reverse_entry(t.entry_id, 'إلغاء حركة خزنة #' || t.no || ' — ' || btrim(p_reason)); end if;
  update public.treasury_tx set voided = true, void_reason = btrim(p_reason) where id = p_id;
end $$;

-- خزنة جديدة (نقدي / بنك / محفظة) على فرع
create or replace function public.add_box(p_name text, p_kind text, p_branch uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare g uuid; v uuid;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_name, '')), '') is null then raise exception 'اكتب اسم الخزنة'; end if;
  if p_kind not in ('cash', 'bank', 'wallet') then raise exception 'اختار نوع الخزنة'; end if;
  select parent_id into g from public.accounts where sys = 'cash_main';
  insert into public.accounts (code, name, type, parent_id, kind, branch_id)
  values (public.next_account_code(g), btrim(p_name), 'asset', g, p_kind, coalesce(p_branch, public.main_branch()))
  returning id into v;
  return v;
end $$;

-- ============================ الموظفين والسلف والمرتبات ============================
create table if not exists public.employees (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  job        text,
  phone      text,
  branch_id  uuid references public.branches(id) on delete set null,
  profile_id uuid unique references public.profiles(id) on delete set null,
  salary     numeric(12,2) not null default 0 check (salary >= 0),
  active     boolean not null default true,
  notes      text,
  created_at timestamptz not null default now()
);

-- كل حساب موظف (مندوب / مخزن / محاسب / اتصال) ليه سجل موظف تلقائي
create or replace function public.trg_profile_employee() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role = 'admin' then return new; end if;
  if tg_op = 'INSERT' then
    insert into public.employees (name, job, phone, branch_id, profile_id)
    values (new.name, case new.role when 'rep' then 'مندوب مبيعات' when 'keeper' then 'مسؤول مخزن' when 'accountant' then 'محاسب' when 'callcenter' then 'موظف اتصال' end,
            new.phone, new.branch_id, new.id)
    on conflict (profile_id) do nothing;
  else
    update public.employees set name = new.name, phone = coalesce(new.phone, phone),
           branch_id = coalesce(new.branch_id, branch_id), active = new.active
     where profile_id = new.id;
  end if;
  return new;
end $$;
drop trigger if exists profile_employee on public.profiles;
create trigger profile_employee after insert or update of name, phone, branch_id, active on public.profiles for each row execute function public.trg_profile_employee();
insert into public.employees (name, job, phone, branch_id, profile_id, active)
  select p.name, case p.role when 'rep' then 'مندوب مبيعات' when 'keeper' then 'مسؤول مخزن' when 'accountant' then 'محاسب' when 'callcenter' then 'موظف اتصال' end,
         p.phone, p.branch_id, p.id, p.active
    from public.profiles p where p.role <> 'admin' and not exists (select 1 from public.employees e where e.profile_id = p.id);

create sequence if not exists public.advance_no_seq start 1;
create table if not exists public.emp_advances (
  id          uuid primary key default gen_random_uuid(),
  no          bigint not null unique default nextval('public.advance_no_seq'),
  date        date not null default public.cairo_today(),
  employee_id uuid not null references public.employees(id) on delete restrict,
  amount      numeric(12,2) not null check (amount > 0),
  kind        text not null check (kind in ('cash', 'vodafone', 'in_kind', 'shortage', 'other')),
  box_id      uuid references public.accounts(id) on delete restrict,   -- فاضي = من عهدة المندوب
  entry_id    uuid references public.journal_entries(id) on delete set null,
  note        text,
  voided      boolean not null default false,
  void_reason text,
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now()
);

create table if not exists public.payroll (
  id          uuid primary key default gen_random_uuid(),
  month       date not null,                     -- أول يوم في الشهر
  date        date not null default public.cairo_today(),
  employee_id uuid not null references public.employees(id) on delete restrict,
  gross       numeric(12,2) not null default 0,
  bonus       numeric(12,2) not null default 0,
  commission  numeric(12,2) not null default 0,
  adv_deduct  numeric(12,2) not null default 0,
  penalty     numeric(12,2) not null default 0,
  net         numeric(12,2) not null default 0,
  box_id      uuid references public.accounts(id) on delete restrict,
  entry_id    uuid references public.journal_entries(id) on delete set null,
  note        text,
  voided      boolean not null default false,
  void_reason text,
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now()
);
create unique index if not exists payroll_one_per_month on public.payroll(employee_id, month) where not voided;

create or replace function public.save_employee(p_id uuid, p_name text, p_job text, p_phone text, p_branch uuid,
  p_salary numeric, p_active boolean, p_notes text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; v_prof uuid;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_name, '')), '') is null then raise exception 'اكتب اسم الموظف'; end if;
  if coalesce(p_salary, 0) < 0 then raise exception 'المرتب غلط'; end if;
  if v is null then
    insert into public.employees (name, job, phone, branch_id, salary, active, notes)
    values (btrim(p_name), nullif(btrim(coalesce(p_job, '')), ''), nullif(btrim(coalesce(p_phone, '')), ''), coalesce(p_branch, public.main_branch()),
            coalesce(p_salary, 0), coalesce(p_active, true), nullif(btrim(coalesce(p_notes, '')), ''))
    returning id into v;
  else
    select profile_id into v_prof from public.employees where id = v;
    update public.employees set
      name = case when v_prof is null then btrim(p_name) else name end,   -- اسم صاحب الحساب بيتغير من شاشة الموظفين
      job = nullif(btrim(coalesce(p_job, '')), ''), phone = nullif(btrim(coalesce(p_phone, '')), ''),
      branch_id = coalesce(p_branch, branch_id), salary = coalesce(p_salary, 0),
      active = case when v_prof is null then coalesce(p_active, true) else active end,
      notes = nullif(btrim(coalesce(p_notes, '')), '')
     where id = v;
    if not found then raise exception 'الموظف غير موجود'; end if;
    if v_prof is not null and p_branch is not null and public.is_admin() then update public.profiles set branch_id = p_branch where id = v_prof; end if;
  end if;
  return v;
end $$;

create or replace function public.employee_adv_balance(p_emp uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(debit - credit), 0)::numeric from public.journal_lines where account_id = public.acc_id('emp_adv') and party_id = p_emp;
$$;

-- سلفة: من خزنة (نقدي / فودافون) أو من عهدة المندوب (سلفة عينية أو تسوية عجز)
create or replace function public.give_advance(p_emp uuid, p_amount numeric, p_kind text, p_box uuid, p_date date default null, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare e public.employees; v_amt numeric := round(coalesce(p_amount, 0), 2); v_id uuid; v_e uuid; v_memo text; v_role text;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  select * into e from public.employees where id = p_emp;
  if e.id is null then raise exception 'اختار الموظف'; end if;
  if v_amt <= 0 then raise exception 'اكتب مبلغ صحيح'; end if;
  if p_kind not in ('cash', 'vodafone', 'in_kind', 'shortage', 'other') then raise exception 'نوع السلفة غير صحيح'; end if;
  if p_box is not null then perform public.check_box(p_box); perform public.check_funds(p_box, v_amt);
  else
    select role into v_role from public.profiles where id = e.profile_id;
    if v_role is distinct from 'rep' then raise exception 'اختار الخزنة اللي هتصرف منها'; end if;
    if v_amt > public.rep_custody(e.profile_id) + 0.004 then raise exception 'عهدة المندوب فيها % بس', public.rep_custody(e.profile_id); end if;
  end if;
  v_memo := (case p_kind when 'cash' then 'سلفة نقدية' when 'vodafone' then 'سلفة فودافون كاش' when 'in_kind' then 'سلفة عينية'
                         when 'shortage' then 'تسوية عجز' else 'سلفة' end) || ' — ' || e.name || coalesce(' • ' || nullif(btrim(p_note), ''), '');
  insert into public.emp_advances (date, employee_id, amount, kind, box_id, note, created_by)
  values (coalesce(p_date, public.cairo_today()), e.id, v_amt, p_kind, p_box, nullif(btrim(coalesce(p_note, '')), ''), auth.uid())
  returning id into v_id;
  v_e := public.post_entry(p_date, v_memo, 'advance', v_id, jsonb_build_array(
    jsonb_build_object('sys', 'emp_adv', 'dr', v_amt, 'party', e.id),
    case when p_box is not null then jsonb_build_object('acc', p_box, 'cr', v_amt)
         else jsonb_build_object('sys', 'rep_custody', 'cr', v_amt, 'party', e.profile_id) end));
  update public.journal_entries set branch_id = coalesce(e.branch_id, public.main_branch()) where id = v_e;
  update public.emp_advances set entry_id = v_e where id = v_id;
  return v_id;
end $$;

create or replace function public.void_advance(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare a public.emp_advances;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'اكتب سبب الإلغاء'; end if;
  select * into a from public.emp_advances where id = p_id for update;
  if a.id is null or a.voided then raise exception 'السلفة مش موجودة أو اتلغت قبل كده'; end if;
  if a.entry_id is not null then perform public.reverse_entry(a.entry_id, 'إلغاء سلفة #' || a.no || ' — ' || btrim(p_reason)); end if;
  update public.emp_advances set voided = true, void_reason = btrim(p_reason) where id = p_id;
end $$;

-- صرف مرتب شهر: المرتب + مكافأة + عمولة المندوب − خصم السلف − جزاءات = الصافي اللي بيتصرف من الخزنة
create or replace function public.pay_salary(p_emp uuid, p_month date, p_gross numeric, p_bonus numeric, p_commission numeric,
  p_adv_deduct numeric, p_penalty numeric, p_box uuid, p_date date default null, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare e public.employees; g numeric := round(coalesce(p_gross, 0), 2); b numeric := round(coalesce(p_bonus, 0), 2);
  cm numeric := round(coalesce(p_commission, 0), 2); ad numeric := round(coalesce(p_adv_deduct, 0), 2); pn numeric := round(coalesce(p_penalty, 0), 2);
  v_net numeric; v_m date := date_trunc('month', coalesce(p_month, public.cairo_today()))::date; v_id uuid; v_e uuid; v_due numeric;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  select * into e from public.employees where id = p_emp;
  if e.id is null then raise exception 'اختار الموظف'; end if;
  if least(g, b, cm, ad, pn) < 0 then raise exception 'مينفعش أرقام بالسالب'; end if;
  if exists (select 1 from public.payroll where employee_id = e.id and month = v_m and not voided) then
    raise exception 'مرتب % لشهر % اتصرف قبل كده', e.name, to_char(v_m, 'YYYY-MM'); end if;
  if ad > public.employee_adv_balance(e.id) + 0.004 then raise exception 'خصم السلف أكبر من السلف اللي عليه (%)', public.employee_adv_balance(e.id); end if;
  if cm > 0 then
    if e.profile_id is null then raise exception 'الموظف ده مش مندوب وملوش عمولة'; end if;
    select coalesce(sum(credit - debit), 0) into v_due from public.journal_lines where account_id = public.acc_id('comm_payable') and party_id = e.profile_id;
    if cm > v_due + 0.004 then raise exception 'العمولة أكبر من المستحق له (%)', v_due; end if;
  end if;
  v_net := g + b + cm - ad - pn;
  if v_net < 0 then raise exception 'الصافي بالسالب: قلّل خصم السلف أو الجزاءات'; end if;
  if g + b + cm = 0 then raise exception 'اكتب المرتب'; end if;
  if v_net > 0 then perform public.check_box(p_box); perform public.check_funds(p_box, v_net); end if;
  insert into public.payroll (month, date, employee_id, gross, bonus, commission, adv_deduct, penalty, net, box_id, note, created_by)
  values (v_m, coalesce(p_date, public.cairo_today()), e.id, g, b, cm, ad, pn, v_net, case when v_net > 0 then p_box end,
          nullif(btrim(coalesce(p_note, '')), ''), auth.uid())
  returning id into v_id;
  v_e := public.post_entry(p_date, 'مرتب ' || to_char(v_m, 'YYYY-MM') || ' — ' || e.name, 'payroll', v_id, jsonb_build_array(
    jsonb_build_object('sys', 'salaries', 'dr', g + b),
    jsonb_build_object('sys', 'comm_payable', 'dr', cm, 'party', e.profile_id),
    jsonb_build_object('sys', 'emp_adv', 'cr', ad, 'party', e.id),
    jsonb_build_object('sys', 'other_income', 'cr', pn, 'memo', 'جزاءات'),
    case when v_net > 0 then jsonb_build_object('acc', p_box, 'cr', v_net) else jsonb_build_object('sys', 'salaries', 'cr', 0) end));
  update public.journal_entries set branch_id = coalesce(e.branch_id, public.main_branch()) where id = v_e;
  update public.payroll set entry_id = v_e where id = v_id;
  return v_id;
end $$;

create or replace function public.void_salary(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare s public.payroll;
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then raise exception 'اكتب سبب الإلغاء'; end if;
  select * into s from public.payroll where id = p_id for update;
  if s.id is null or s.voided then raise exception 'المرتب مش موجود أو اتلغى قبل كده'; end if;
  if s.entry_id is not null then perform public.reverse_entry(s.entry_id, 'إلغاء مرتب ' || to_char(s.month, 'YYYY-MM') || ' — ' || btrim(p_reason)); end if;
  update public.payroll set voided = true, void_reason = btrim(p_reason) where id = p_id;
end $$;

-- أرصدة الموظفين: السلف اللي عليهم + العمولة المستحقة للمناديب
create or replace function public.employee_balances()
returns table (employee_id uuid, advances numeric, commission_due numeric)
language sql stable security definer set search_path = public as $$
  select e.id, public.employee_adv_balance(e.id),
         case when e.profile_id is null then 0 else coalesce((select sum(l.credit - l.debit) from public.journal_lines l
           where l.account_id = public.acc_id('comm_payable') and l.party_id = e.profile_id), 0) end::numeric
    from public.employees e
   where public.can_account() or e.profile_id = auth.uid();
$$;

-- ============================ الفروع: إدارة وتقارير ============================
create or replace function public.save_branch(p_id uuid, p_name text, p_active boolean default true)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := p_id;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if nullif(btrim(coalesce(p_name, '')), '') is null then raise exception 'اكتب اسم الفرع'; end if;
  if exists (select 1 from public.branches where name = btrim(p_name) and id is distinct from p_id) then raise exception 'في فرع بنفس الاسم'; end if;
  if v is null then
    insert into public.branches (name, sort) values (btrim(p_name), coalesce((select max(sort) + 1 from public.branches), 0)) returning id into v;
  else
    if not coalesce(p_active, true) and v = public.main_branch() and (select count(*) from public.branches where active) = 1 then
      raise exception 'لازم يفضل فرع واحد شغال على الأقل'; end if;
    update public.branches set name = btrim(p_name), active = coalesce(p_active, true) where id = v;
  end if;
  return v;
end $$;

-- نقل موظف / مخزن / خزنة لفرع
create or replace function public.set_branch(p_kind text, p_id uuid, p_branch uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if not exists (select 1 from public.branches where id = p_branch) then raise exception 'اختار الفرع'; end if;
  if p_kind = 'user' then update public.profiles set branch_id = p_branch where id = p_id and role <> 'admin';
  elsif p_kind = 'warehouse' then update public.warehouses set branch_id = p_branch where id = p_id;
  elsif p_kind = 'box' then update public.accounts set branch_id = p_branch where id = p_id and kind is not null;
  elsif p_kind = 'employee' then
    update public.employees set branch_id = p_branch where id = p_id;
    update public.profiles set branch_id = p_branch where id = (select profile_id from public.employees where id = p_id);
  else raise exception 'نوع غير صحيح'; end if;
end $$;

-- أرصدة الحسابات لفرع واحد (لقائمة الدخل بتاعة الفرع)
create or replace function public.branch_account_balances(p_from date, p_to date, p_branch uuid)
returns table (account_id uuid, opening numeric, debit numeric, credit numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  return query
  select l.account_id,
         coalesce(sum(l.debit - l.credit) filter (where e.date < p_from), 0)::numeric,
         coalesce(sum(l.debit) filter (where e.date >= p_from and e.date <= p_to), 0)::numeric,
         coalesce(sum(l.credit) filter (where e.date >= p_from and e.date <= p_to), 0)::numeric
    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where e.date <= p_to and e.branch_id = p_branch
   group by l.account_id;
end $$;

-- ملخص كل فرع: مبيعات وتحصيل ومصروفات وصافي ونقدية
create or replace function public.branch_summary(p_from date, p_to date)
returns table (branch_id uuid, sales numeric, collected numeric, cogs numeric, expenses numeric, other_income numeric, cash numeric, invoices bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.can_account() then raise exception 'غير مسموح'; end if;
  return query
  select b.id,
    coalesce((select sum(l.credit - l.debit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              where e.branch_id = b.id and e.date between p_from and p_to and l.account_id in (select id from public.accounts where sys in ('sales', 'sales_disc'))), 0)::numeric,
    coalesce((select sum(x.amount) from public.customer_payments x join public.profiles p on p.id = x.rep_id
              where p.branch_id = b.id and not x.voided and x.date between p_from and p_to), 0)::numeric,
    coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              where e.branch_id = b.id and e.date between p_from and p_to and l.account_id = public.acc_id('cogs')), 0)::numeric,
    coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              join public.accounts a on a.id = l.account_id
              where e.branch_id = b.id and e.date between p_from and p_to and a.type = 'expense' and a.sys is distinct from 'cogs'), 0)::numeric,
    coalesce((select sum(l.credit - l.debit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              join public.accounts a on a.id = l.account_id
              where e.branch_id = b.id and e.date between p_from and p_to and a.type = 'revenue' and a.sys is distinct from 'sales' and a.sys is distinct from 'sales_disc'), 0)::numeric,
    coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              join public.accounts a on a.id = l.account_id
              where a.kind is not null and a.branch_id = b.id and e.date <= p_to), 0)::numeric,
    (select count(*) from public.invoices i join public.profiles p on p.id = i.rep_id
      where p.branch_id = b.id and (i.created_at at time zone 'Africa/Cairo')::date between p_from and p_to)
  from public.branches b;
end $$;

-- ============================ الصلاحيات (RLS) ============================
alter table public.branches enable row level security;
alter table public.cash_categories enable row level security;
alter table public.treasury_tx enable row level security;
alter table public.employees enable row level security;
alter table public.emp_advances enable row level security;
alter table public.payroll enable row level security;

drop policy if exists branches_select on public.branches;
create policy branches_select on public.branches for select to authenticated using (public.is_active_user());
drop policy if exists cash_categories_select on public.cash_categories;
create policy cash_categories_select on public.cash_categories for select to authenticated using (public.can_account());
drop policy if exists cash_categories_insert on public.cash_categories;
create policy cash_categories_insert on public.cash_categories for insert to authenticated with check (public.can_account());
drop policy if exists cash_categories_update on public.cash_categories;
create policy cash_categories_update on public.cash_categories for update to authenticated using (public.can_account()) with check (public.can_account());
drop policy if exists cash_categories_delete on public.cash_categories;
create policy cash_categories_delete on public.cash_categories for delete to authenticated using (public.can_account());
drop policy if exists treasury_select on public.treasury_tx;
create policy treasury_select on public.treasury_tx for select to authenticated using (public.can_account());
drop policy if exists employees_select on public.employees;
create policy employees_select on public.employees for select to authenticated using (public.can_account() or profile_id = auth.uid());
drop policy if exists advances_select on public.emp_advances;
create policy advances_select on public.emp_advances for select to authenticated
  using (public.can_account() or employee_id in (select id from public.employees where profile_id = auth.uid()));
drop policy if exists payroll_select on public.payroll;
create policy payroll_select on public.payroll for select to authenticated
  using (public.can_account() or employee_id in (select id from public.employees where profile_id = auth.uid()));

revoke all on public.branches, public.cash_categories, public.treasury_tx, public.employees, public.emp_advances, public.payroll from anon;
grant select on public.branches, public.treasury_tx, public.employees, public.emp_advances, public.payroll to authenticated;
grant select, insert, update, delete on public.cash_categories to authenticated;

-- ============================ التصفير ============================
create or replace function public.reset_demo()
returns void language plpgsql security definer set search_path = public as $$
declare v_wh uuid;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  delete from public.payroll where true;
  delete from public.emp_advances where true;
  delete from public.treasury_tx where true;
  perform setval('public.treasury_no_seq', 1, false); perform setval('public.advance_no_seq', 1, false);
  delete from public.stock_counts where true;
  delete from public.cash_handovers where true;
  delete from public.customer_payments where true;
  delete from public.journal_entries where true;
  perform setval('public.journal_no_seq', 1, false); perform setval('public.payment_no_seq', 1, false); perform setval('public.handover_no_seq', 1, false);
  delete from public.invoice_edit_requests where true;
  delete from public.invoices where true;
  delete from public.batches where true;
  delete from public.stock_moves where true;
  delete from public.load_requests where true;
  delete from public.van_stock where true;
  delete from public.warehouse_stock where true;
  update public.products set stock = 100 where true;
  select id into v_wh from public.warehouses where active order by created_at limit 1;
  insert into public.warehouse_stock (warehouse_id, product_id, qty) select v_wh, id, 100 * pieces from public.products where active;
  insert into public.stock_moves (type, product_id, qty, to_kind, to_id, by_user, note)
    select 'opening', id, 100 * pieces, 'warehouse', v_wh, auth.uid(), 'مخزون افتتاحي' from public.products where active;
  perform setval('public.invoice_no_seq', 1001, false);
  perform public.post_opening_inventory();
end $$;

create or replace function public.start_fresh(p_confirm text, p_delete_customers boolean default true, p_delete_staff boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if btrim(coalesce(p_confirm, '')) <> 'امسح' then raise exception 'اكتب كلمة «امسح» للتأكيد'; end if;
  delete from public.payroll where true;
  delete from public.emp_advances where true;
  delete from public.treasury_tx where true;
  perform setval('public.treasury_no_seq', 1, false); perform setval('public.advance_no_seq', 1, false);
  delete from public.calls where true;
  delete from public.stock_counts where true;
  delete from public.cash_handovers where true;
  delete from public.customer_payments where true;
  delete from public.journal_entries where true;
  perform setval('public.journal_no_seq', 1, false); perform setval('public.payment_no_seq', 1, false); perform setval('public.handover_no_seq', 1, false);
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
    delete from public.employees where true;
    delete from auth.users where id in (select id from public.profiles where role <> 'admin');
  end if;
  perform setval('public.invoice_no_seq', 1001, false);
end $$;

-- ============================ الحماية والصلاحيات ============================
drop trigger if exists maintenance_guard on public.treasury_tx;
create trigger maintenance_guard before insert on public.treasury_tx for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.emp_advances;
create trigger maintenance_guard before insert on public.emp_advances for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.payroll;
create trigger maintenance_guard before insert on public.payroll for each row execute function public.block_in_maintenance();

revoke all on function public.trg_default_branch(), public.trg_entry_branch(), public.trg_profile_employee() from public, anon, authenticated;
revoke all on function public.main_branch(), public.my_branch(), public.next_account_code(uuid), public.box_branch(uuid), public.check_box(uuid), public.box_balance(uuid), public.check_funds(uuid, numeric),
  public.record_cash(text, date, uuid, uuid, numeric, text, text, uuid), public.transfer_cash(date, uuid, uuid, numeric, numeric, text),
  public.void_cash(uuid, text), public.add_box(text, text, uuid),
  public.save_employee(uuid, text, text, text, uuid, numeric, boolean, text), public.employee_adv_balance(uuid),
  public.give_advance(uuid, numeric, text, uuid, date, text), public.void_advance(uuid, text),
  public.pay_salary(uuid, date, numeric, numeric, numeric, numeric, numeric, uuid, date, text), public.void_salary(uuid, text),
  public.employee_balances(), public.save_branch(uuid, text, boolean), public.set_branch(text, uuid, uuid),
  public.branch_account_balances(date, date, uuid), public.branch_summary(date, date) from public, anon;
grant execute on function public.main_branch(), public.my_branch(), public.next_account_code(uuid), public.box_branch(uuid), public.check_box(uuid), public.box_balance(uuid), public.check_funds(uuid, numeric),
  public.record_cash(text, date, uuid, uuid, numeric, text, text, uuid), public.transfer_cash(date, uuid, uuid, numeric, numeric, text),
  public.void_cash(uuid, text), public.add_box(text, text, uuid),
  public.save_employee(uuid, text, text, text, uuid, numeric, boolean, text), public.employee_adv_balance(uuid),
  public.give_advance(uuid, numeric, text, uuid, date, text), public.void_advance(uuid, text),
  public.pay_salary(uuid, date, numeric, numeric, numeric, numeric, numeric, uuid, date, text), public.void_salary(uuid, text),
  public.employee_balances(), public.save_branch(uuid, text, boolean), public.set_branch(text, uuid, uuid),
  public.branch_account_balances(date, date, uuid), public.branch_summary(date, date) to authenticated;

do $$ begin
  alter publication supabase_realtime add table public.treasury_tx;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.emp_advances;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.payroll;
exception when duplicate_object then null; when undefined_object then null; end $$;

-- تم ✔
