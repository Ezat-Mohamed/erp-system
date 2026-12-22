-- =====================================================================
--  تحديث: طلبات تعديل الفواتير (المندوب يطلب ← الأدمن يوافق أو يرفض)
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run
--  آمن: مش بيمسح أي بيانات موجودة، وينفع يتشغل أكتر من مرة.
-- =====================================================================

create table if not exists public.invoice_edit_requests (
  id            uuid primary key default gen_random_uuid(),
  created_at    timestamptz not null default now(),
  invoice_id    uuid references public.invoices(id) on delete set null,
  invoice_no    bigint not null,
  rep_id        uuid references public.profiles(id) on delete set null,
  rep_name      text,
  customer_name text,
  reason        text not null,
  old_items     jsonb not null,
  new_items     jsonb not null,
  old_total     numeric(12,2) not null,
  new_total     numeric(12,2) not null,
  status        text not null default 'pending' check (status in ('pending','approved','rejected')),
  admin_note    text,
  decided_at    timestamptz,
  decided_by    uuid references public.profiles(id) on delete set null
);
create index if not exists invoice_edit_requests_status_idx on public.invoice_edit_requests(status);
create index if not exists invoice_edit_requests_invoice_idx on public.invoice_edit_requests(invoice_id);
-- طلب واحد بس مستني على كل فاتورة
create unique index if not exists invoice_edit_requests_one_pending
  on public.invoice_edit_requests(invoice_id) where status = 'pending';

alter table public.invoice_edit_requests enable row level security;
drop policy if exists edit_requests_select on public.invoice_edit_requests;
create policy edit_requests_select on public.invoice_edit_requests for select to authenticated
  using (public.is_admin() or rep_id = auth.uid());
revoke all on public.invoice_edit_requests from anon;
grant select on public.invoice_edit_requests to authenticated;

-- المندوب يطلب تعديل فاتورته (لازم سبب). الفاتورة مش بتتغير لحد موافقة الأدمن.
-- لو كل الكميات صفر يبقى طلب إلغاء الفاتورة.
create or replace function public.request_invoice_edit(p_invoice uuid, p_items jsonb, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_prof  public.profiles;
  v_inv   public.invoices;
  v_old   jsonb;
  v_new   jsonb;
  v_total numeric;
  v_id    uuid;
begin
  select * into v_prof from public.profiles where id = auth.uid() and active;
  if not found then raise exception 'الحساب غير نشط أو غير مسجل'; end if;
  select * into v_inv from public.invoices where id = p_invoice;
  if not found then raise exception 'الفاتورة غير موجودة'; end if;
  if v_prof.role <> 'admin' and v_inv.rep_id is distinct from v_prof.id then
    raise exception 'تقدر تطلب تعديل على فواتيرك بس';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب التعديل'; end if;
  if exists (select 1 from public.invoice_edit_requests where invoice_id = p_invoice and status = 'pending') then
    raise exception 'فيه طلب تعديل على الفاتورة دي لسه مستني موافقة الإدارة';
  end if;
  if exists (select 1 from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::int, 0) < 0) then
    raise exception 'الكمية لا يمكن أن تكون سالبة';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('pid', product_id, 'name', name, 'qty', qty, 'price', price) order by product_id desc), '[]')
    into v_old from public.invoice_items where invoice_id = p_invoice;

  select coalesce(jsonb_agg(jsonb_build_object('pid', p.id, 'name', p.short, 'qty', q.qty, 'price', coalesce(oi.price, p.price)) order by p.id desc), '[]'),
         coalesce(sum(q.qty * coalesce(oi.price, p.price)), 0)
    into v_new, v_total
  from (select x->>'pid' as pid, sum((x->>'qty')::int) as qty from jsonb_array_elements(p_items) x group by 1) q
  join public.products p on p.id = q.pid
  left join public.invoice_items oi on oi.invoice_id = p_invoice and oi.product_id = q.pid
  where q.qty > 0;

  if v_new = v_old then raise exception 'مفيش أي تغيير عن الفاتورة الحالية'; end if;

  insert into public.invoice_edit_requests (invoice_id, invoice_no, rep_id, rep_name, customer_name, reason,
    old_items, new_items, old_total, new_total)
  values (v_inv.id, v_inv.no, v_prof.id, v_prof.name, v_inv.customer_name, btrim(p_reason),
    v_old, v_new, v_inv.total, v_total)
  returning id into v_id;
  return v_id;
end $$;

-- الأدمن يوافق أو يرفض. الموافقة بتعدّل الفاتورة والمخزون والعمولة والتكلفة في نفس العملية.
create or replace function public.decide_invoice_edit(p_request uuid, p_approve boolean, p_note text)
returns text language plpgsql security definer set search_path = public as $$
declare
  r       public.invoice_edit_requests;
  v_inv   public.invoices;
  v_prod  public.products;
  it      record;
  v_unit  numeric;
  v_delta numeric := 0;
  v_total numeric;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  select * into r from public.invoice_edit_requests where id = p_request for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  if r.status <> 'pending' then raise exception 'الطلب ده اتقرر قبل كده'; end if;

  if not p_approve then
    update public.invoice_edit_requests
       set status = 'rejected', admin_note = nullif(btrim(coalesce(p_note, '')), ''), decided_at = now(), decided_by = auth.uid()
     where id = p_request;
    return 'rejected';
  end if;

  select * into v_inv from public.invoices where id = r.invoice_id for update;
  if not found then raise exception 'الفاتورة دي اتلغت، مينفعش تتعدل'; end if;

  -- فرق الكمية لكل صنف: نخصم الزيادة من المخزون ونرجّع النقص
  for it in
    select coalesce(n.pid, o.pid) as pid, coalesce(n.qty, 0) as new_qty, coalesce(o.qty, 0) as old_qty
    from (select x->>'pid' as pid, (x->>'qty')::int as qty from jsonb_array_elements(r.new_items) x) n
    full join (select product_id as pid, sum(qty)::int as qty from public.invoice_items where invoice_id = v_inv.id group by 1) o
      on o.pid = n.pid
  loop
    continue when it.new_qty = it.old_qty;
    select * into v_prod from public.products where id = it.pid for update;
    if it.new_qty - it.old_qty > v_prod.stock then
      raise exception 'المخزون مش كفاية: التعديل محتاج % باكتة زيادة من % والمتاح % بس', it.new_qty - it.old_qty, v_prod.short, v_prod.stock;
    end if;
    update public.products set stock = stock - (it.new_qty - it.old_qty) where id = it.pid;
    select coalesce(c.raw, 0) + coalesce(c.pack, 0) * 50 into v_unit from public.product_costs c where c.product_id = it.pid;
    v_delta := v_delta + (it.new_qty - it.old_qty) * coalesce(v_unit, 0);
  end loop;

  update public.invoice_edit_requests
     set status = 'approved', admin_note = nullif(btrim(coalesce(p_note, '')), ''), decided_at = now(), decided_by = auth.uid()
   where id = p_request;

  if jsonb_array_length(r.new_items) = 0 then
    delete from public.invoices where id = v_inv.id;  -- طلب إلغاء: الكمية رجعت للمخزون فوق
    return 'cancelled';
  end if;

  delete from public.invoice_items where invoice_id = v_inv.id;
  insert into public.invoice_items (invoice_id, product_id, name, qty, price)
  select v_inv.id, x->>'pid', x->>'name', (x->>'qty')::int, (x->>'price')::numeric
    from jsonb_array_elements(r.new_items) x;
  select sum(qty * price) into v_total from public.invoice_items where invoice_id = v_inv.id;

  update public.invoices set total = v_total, commission = round(v_total * comm_rate / 100, 2) where id = v_inv.id;
  insert into public.invoice_costs (invoice_id, cost) values (v_inv.id, greatest(v_delta, 0))
  on conflict (invoice_id) do update set cost = greatest(public.invoice_costs.cost + v_delta, 0);
  return 'approved';
end $$;

-- إلغاء فاتورة من الأدمن: نقفل أي طلب تعديل مستني عليها
create or replace function public.cancel_invoice(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  update public.invoice_edit_requests
     set status = 'rejected', admin_note = 'الفاتورة اتلغت من الإدارة', decided_at = now(), decided_by = auth.uid()
   where invoice_id = p_id and status = 'pending';
  update public.products p set stock = p.stock + s.qty
    from (select product_id, sum(qty) qty from public.invoice_items where invoice_id = p_id group by product_id) s
   where p.id = s.product_id;
  delete from public.invoices where id = p_id;
end $$;

-- تصفير المبيعات: يمسح طلبات التعديل كمان
create or replace function public.reset_demo()
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  delete from public.invoice_edit_requests where true;
  delete from public.invoices where true;
  delete from public.batches where true;
  update public.products set stock = 100, price = case id when 'sada' then 300 else 330 end where true;
  update public.product_costs set raw = case product_id when 'sada' then 130 else 145 end, pack = 1.9 where true;
  insert into public.batches (product_id, kilos, packets, tier, pack, raw_kg, cost, note) values
    ('sada', 50, 100, 'شريحة 100 كجم (نوعين)', 1.9, 260, 22500, 'مخزون افتتاحي'),
    ('mahwag', 50, 100, 'شريحة 100 كجم (نوعين)', 1.9, 290, 24000, 'مخزون افتتاحي');
  perform setval('public.invoice_no_seq', 1001, false);
end $$;

revoke execute on function public.request_invoice_edit(uuid, jsonb, text) from public, anon;
revoke execute on function public.decide_invoice_edit(uuid, boolean, text) from public, anon;
grant execute on function public.request_invoice_edit(uuid, jsonb, text), public.decide_invoice_edit(uuid, boolean, text),
  public.cancel_invoice(uuid), public.reset_demo() to authenticated;

-- التحديث اللحظي للطلبات
do $$
begin
  alter publication supabase_realtime add table public.invoice_edit_requests;
exception when duplicate_object then null;
end $$;

-- تم ✔
