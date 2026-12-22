-- =====================================================================
--  تحديث: مخزن رئيسي ومخازن فرعية • كل مندوب على مخزن واحد بس • طلبات تحويل من الفرعي للرئيسي
--  شغّله مرة واحدة في Supabase → SQL Editor → Run (آمن ويتشغل أكتر من مرة، محتاج 15 قبله)
-- =====================================================================

-- المخزن الفرعي ليه «مخزن بيمونه» (parent_id). المخزن اللي من غير parent_id = رئيسي وبيستلم من المورد/المحمصة مباشرة
alter table public.warehouses add column if not exists parent_id uuid references public.warehouses(id) on delete set null;
alter table public.warehouses drop constraint if exists warehouses_parent_self;
alter table public.warehouses add constraint warehouses_parent_self check (parent_id is null or parent_id <> id);

-- المخزن الفرعي مايمونش مخزن تاني (مستوى واحد بس) والرئيسي مايبقاش فرعي لفرعي
create or replace function public.trg_wh_parent() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.parent_id is not null then
    if exists (select 1 from public.warehouses where id = new.parent_id and parent_id is not null) then
      raise exception 'المخزن اللي بيمون لازم يكون مخزن رئيسي';
    end if;
    if exists (select 1 from public.warehouses where parent_id = new.id) then
      raise exception 'المخزن ده بيمون مخازن تانية، فمينفعش يبقى فرعي';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists wh_parent on public.warehouses;
create trigger wh_parent before insert or update of parent_id on public.warehouses for each row execute function public.trg_wh_parent();

-- نوع حركة جديد: تحويل بين مخزنين
alter table public.stock_moves drop constraint if exists stock_moves_type_check;
alter table public.stock_moves add constraint stock_moves_type_check
  check (type in ('opening', 'receipt', 'load', 'unload', 'sale', 'bonus', 'tasting', 'gift', 'offer', 'return', 'count', 'purchase_return', 'transfer'));

-- قواعد الحركة:
--  • البضاعة من المورد بتدخل المخزن الرئيسي بس
--  • المندوب بيحمّل وبينزّل من مخزنه هو بس
create or replace function public.trg_stock_rules() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_parent uuid; v_rep_wh uuid; v_name text;
begin
  if new.type = 'receipt' and new.from_kind = 'supplier' and new.to_kind = 'warehouse' then
    select parent_id into v_parent from public.warehouses where id = new.to_id;
    if v_parent is not null then
      select name into v_name from public.warehouses where id = v_parent;
      raise exception 'المخزن ده فرعي وبياخد بضاعته من «%» بطلب تحويل. البضاعة الجديدة بتدخل المخزن الرئيسي.', v_name;
    end if;
  elsif new.type = 'load' and new.from_kind = 'warehouse' and new.to_kind = 'van' then
    select warehouse_id into v_rep_wh from public.profiles where id = new.to_id;
    if v_rep_wh is not null and v_rep_wh <> new.from_id then
      select name into v_name from public.warehouses where id = v_rep_wh;
      raise exception 'المندوب ده بيحمّل من «%» بس', v_name;
    end if;
  elsif new.type = 'unload' and new.from_kind = 'van' and new.to_kind = 'warehouse' then
    select warehouse_id into v_rep_wh from public.profiles where id = new.from_id;
    if v_rep_wh is not null and v_rep_wh <> new.to_id then
      select name into v_name from public.warehouses where id = v_rep_wh;
      raise exception 'بضاعة المندوب ده بترجع «%» بس', v_name;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists stock_rules on public.stock_moves;
create trigger stock_rules before insert on public.stock_moves for each row execute function public.trg_stock_rules();

-- طلب التحميل بيروح لمخزن المندوب نفسه (مهما اختار)
create or replace function public.request_load(p_warehouse uuid, p_items jsonb, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_prof public.profiles; v_items jsonb; v_id uuid; v_wh uuid;
begin
  select * into v_prof from public.profiles where id = auth.uid() and active and role = 'rep';
  if not found then raise exception 'طلب التحميل للمناديب بس'; end if;
  v_wh := coalesce(v_prof.warehouse_id, p_warehouse);
  if v_prof.warehouse_id is null and (select count(*) from public.warehouses where active) > 1 then
    raise exception 'الإدارة لسه ماحددتلكش مخزن. كلّمهم يحددوه من شاشة الموظفين.';
  end if;
  if not exists (select 1 from public.warehouses where id = v_wh and active) then raise exception 'مخزنك موقوف أو مش موجود. كلّم الإدارة.'; end if;
  if exists (select 1 from public.load_requests where rep_id = v_prof.id and status in ('pending', 'preparing')) then
    raise exception 'عندك طلب تحميل لسه متنفذش. استنى لما يتحمّل أو الغيه.';
  end if;
  perform public.to_pieces(x->>'pid', (x->>'packets')::numeric) from jsonb_array_elements(p_items) x where coalesce((x->>'packets')::numeric, 0) > 0;
  select coalesce(jsonb_agg(jsonb_build_object('pid', q.pid, 'name', p.short, 'packets', trim_scale(q.packets), 'unit', p.unit_name) order by p.sort, p.id), '[]')
    into v_items
  from (select x->>'pid' as pid, sum((x->>'packets')::numeric) as packets from jsonb_array_elements(p_items) x group by 1) q
  join public.products p on p.id = q.pid where q.packets > 0;
  if jsonb_array_length(v_items) = 0 then raise exception 'اكتب الكمية لصنف واحد على الأقل'; end if;
  insert into public.load_requests (rep_id, rep_name, warehouse_id, items, note)
  values (v_prof.id, v_prof.name, v_wh, v_items, nullif(btrim(coalesce(p_note, '')), ''))
  returning id into v_id;
  return v_id;
end $$;

-- ============================ طلبات التحويل بين المخازن ============================
create table if not exists public.wh_transfers (
  id           uuid primary key default gen_random_uuid(),
  no           bigint generated always as identity,
  created_at   timestamptz not null default now(),
  from_wh      uuid not null references public.warehouses(id) on delete cascade,
  to_wh        uuid not null references public.warehouses(id) on delete cascade,
  items        jsonb not null default '[]'::jsonb,   -- المطلوب [{pid, name, packets, unit}]
  sent_items   jsonb,                                -- اللي اتبعت فعلاً [{pid, name, pieces}]
  note         text,
  keeper_note  text,
  status       text not null default 'pending' check (status in ('pending', 'sent', 'rejected', 'cancelled')),
  requested_by uuid references public.profiles(id) on delete set null,
  handled_by   uuid references public.profiles(id) on delete set null,
  updated_at   timestamptz not null default now(),
  check (from_wh <> to_wh)
);
create index if not exists wh_transfers_status on public.wh_transfers(status, created_at desc);

-- المخزن الفرعي يطلب من المخزن اللي بيمونه
create or replace function public.request_transfer(p_items jsonb, p_note text default null, p_to uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_to uuid := coalesce(p_to, public.my_warehouse()); v_from uuid; v_items jsonb; v_id uuid;
begin
  if not (public.is_admin() or public.is_keeper()) then raise exception 'غير مسموح'; end if;
  if v_to is null then raise exception 'اختار المخزن اللي محتاج البضاعة'; end if;
  if not public.can_manage_wh(v_to) then raise exception 'غير مسموح'; end if;
  select parent_id into v_from from public.warehouses where id = v_to and active;
  if v_from is null then raise exception 'المخزن ده رئيسي، البضاعة بتدخله من «إضافة بضاعة» مش بطلب'; end if;
  if exists (select 1 from public.wh_transfers where to_wh = v_to and status = 'pending') then
    raise exception 'فيه طلب لسه متنفذش للمخزن ده. استنى أو الغيه.';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('pid', q.pid, 'name', p.short, 'packets', trim_scale(q.packets), 'unit', p.unit_name) order by p.sort, p.id), '[]')
    into v_items
  from (select x->>'pid' as pid, sum((x->>'packets')::numeric) as packets from jsonb_array_elements(p_items) x group by 1) q
  join public.products p on p.id = q.pid where q.packets > 0;
  if jsonb_array_length(v_items) = 0 then raise exception 'اكتب الكمية لصنف واحد على الأقل'; end if;
  perform public.to_pieces(x->>'pid', (x->>'packets')::numeric) from jsonb_array_elements(v_items) x;
  insert into public.wh_transfers (from_wh, to_wh, items, note, requested_by)
  values (v_from, v_to, v_items, nullif(btrim(coalesce(p_note, '')), ''), auth.uid()) returning id into v_id;
  return v_id;
end $$;

-- المخزن الرئيسي يبعت (بطلب أو من غير طلب): البضاعة بتتخصم منه وتدخل الفرعي على طول
create or replace function public.send_transfer(p_from uuid, p_to uuid, p_items jsonb, p_request uuid default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare it record; v_have int; v_q int; v_short text; v_sent jsonb := '[]'; r public.wh_transfers; v_ok boolean;
begin
  if p_request is not null then
    select * into r from public.wh_transfers where id = p_request for update;
    if not found then raise exception 'الطلب مش موجود'; end if;
    if r.status <> 'pending' then raise exception 'الطلب ده اتقفل قبل كده'; end if;
    p_from := r.from_wh; p_to := r.to_wh;
  end if;
  if not public.can_manage_wh(p_from) then raise exception 'غير مسموح'; end if;
  -- التحويل بين المخزن الرئيسي والفرعي بتاعه بس (في الاتجاهين)
  select exists (select 1 from public.warehouses a join public.warehouses b on b.id = p_to
                  where a.id = p_from and a.active and b.active and (b.parent_id = a.id or a.parent_id = b.id)) into v_ok;
  if not v_ok then raise exception 'التحويل بيكون بين المخزن الرئيسي والفرعي اللي بيمونه بس'; end if;
  for it in select x->>'pid' as pid, sum(coalesce((x->>'packets')::numeric, 0)) as u, sum(coalesce((x->>'sachets')::numeric, 0)) as s
              from jsonb_array_elements(p_items) x group by 1 loop
    select short into v_short from public.products where id = it.pid;
    if v_short is null then raise exception 'صنف غير موجود'; end if;
    v_q := public.to_pieces(it.pid, it.u, it.s);
    continue when v_q <= 0;
    select qty into v_have from public.warehouse_stock where warehouse_id = p_from and product_id = it.pid for update;
    if coalesce(v_have, 0) < v_q then
      raise exception 'المخزن مش فيه كفاية من %: المطلوب % والمتاح %', v_short, public.fmt_pq(it.pid, v_q), public.fmt_pq(it.pid, coalesce(v_have, 0));
    end if;
    update public.warehouse_stock set qty = qty - v_q where warehouse_id = p_from and product_id = it.pid;
    insert into public.warehouse_stock (warehouse_id, product_id, qty) values (p_to, it.pid, v_q)
    on conflict (warehouse_id, product_id) do update set qty = public.warehouse_stock.qty + excluded.qty;
    insert into public.stock_moves (type, product_id, qty, from_kind, from_id, to_kind, to_id, request_id, by_user, note)
    values ('transfer', it.pid, v_q, 'warehouse', p_from, 'warehouse', p_to, p_request, auth.uid(), nullif(btrim(coalesce(p_note, '')), ''));
    v_sent := v_sent || jsonb_build_object('pid', it.pid, 'name', v_short, 'pieces', v_q);
  end loop;
  if jsonb_array_length(v_sent) = 0 then raise exception 'اكتب الكمية اللي هتتبعت'; end if;
  if p_request is not null then
    update public.wh_transfers set status = 'sent', sent_items = v_sent, keeper_note = nullif(btrim(coalesce(p_note, '')), ''),
      handled_by = auth.uid(), updated_at = now() where id = p_request;
  else
    insert into public.wh_transfers (from_wh, to_wh, items, sent_items, status, keeper_note, requested_by, handled_by)
    values (p_from, p_to, '[]'::jsonb, v_sent, 'sent', nullif(btrim(coalesce(p_note, '')), ''), auth.uid(), auth.uid());
  end if;
end $$;

-- رفض (من المخزن الرئيسي) أو إلغاء (من اللي طلب)
create or replace function public.close_transfer(p_id uuid, p_status text, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare r public.wh_transfers;
begin
  select * into r from public.wh_transfers where id = p_id for update;
  if not found then raise exception 'الطلب مش موجود'; end if;
  if r.status <> 'pending' then raise exception 'الطلب ده اتقفل قبل كده'; end if;
  if p_status = 'rejected' then
    if not public.can_manage_wh(r.from_wh) then raise exception 'غير مسموح'; end if;
    if nullif(btrim(coalesce(p_note, '')), '') is null then raise exception 'اكتب سبب الرفض'; end if;
  elsif p_status = 'cancelled' then
    if not public.can_manage_wh(r.to_wh) then raise exception 'غير مسموح'; end if;
  else raise exception 'حالة غير صحيحة';
  end if;
  update public.wh_transfers set status = p_status, keeper_note = nullif(btrim(coalesce(p_note, '')), ''), handled_by = auth.uid(), updated_at = now()
   where id = p_id;
end $$;

-- ============================ الصلاحيات ============================
alter table public.wh_transfers enable row level security;
drop policy if exists wh_transfers_select on public.wh_transfers;
create policy wh_transfers_select on public.wh_transfers for select to authenticated
  using (public.is_admin() or public.is_accountant() or public.can_manage_wh(from_wh) or public.can_manage_wh(to_wh));
revoke all on public.wh_transfers from anon;
grant select on public.wh_transfers to authenticated;

revoke all on function public.trg_wh_parent(), public.trg_stock_rules() from public, anon, authenticated;
revoke all on function public.request_transfer(jsonb, text, uuid), public.send_transfer(uuid, uuid, jsonb, uuid, text),
  public.close_transfer(uuid, text, text), public.request_load(uuid, jsonb, text) from public, anon;
grant execute on function public.request_transfer(jsonb, text, uuid), public.send_transfer(uuid, uuid, jsonb, uuid, text),
  public.close_transfer(uuid, text, text), public.request_load(uuid, jsonb, text) to authenticated;

do $$ begin
  alter publication supabase_realtime add table public.wh_transfers;
exception when duplicate_object then null; when undefined_object then null; end $$;

-- تم ✔
