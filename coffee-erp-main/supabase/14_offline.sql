-- =====================================================================
--  تحديث: شغل المندوب من غير نت
--  الفاتورة اللي اتعملت والنت فاصل بتتحفظ على الموبايل برقم مرجعي، وأول ما النت يرجع بتتبعت هنا.
--  الرقم المرجعي بيمنع إن نفس الفاتورة تتسجل مرتين لو اتبعتت أكتر من مرة.
--  شغّله مرة واحدة في Supabase → SQL Editor → Run (آمن ويتشغل أكتر من مرة، محتاج 13 قبله)
-- =====================================================================
alter table public.invoices add column if not exists client_ref text;
alter table public.invoices add column if not exists offline_at timestamptz;
create unique index if not exists invoices_client_ref on public.invoices(client_ref) where client_ref is not null;

create or replace function public.sell_ref(p_ref text, p_customer uuid, p_items jsonb, p_paid numeric default null,
  p_discounts jsonb default '[]'::jsonb, p_at timestamptz default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v jsonb; i public.invoices;
begin
  if nullif(btrim(coalesce(p_ref, '')), '') is null then raise exception 'رقم مرجعي ناقص'; end if;
  -- لو اتبعتت قبل كده رجّع نفس الفاتورة
  select * into i from public.invoices where client_ref = p_ref;
  if i.id is not null then
    return jsonb_build_object('id', i.id, 'no', i.no, 'date', i.created_at, 'total', i.total, 'duplicate', true);
  end if;
  perform pg_advisory_xact_lock(hashtext('sell_ref:' || p_ref));
  select * into i from public.invoices where client_ref = p_ref;
  if i.id is not null then
    return jsonb_build_object('id', i.id, 'no', i.no, 'date', i.created_at, 'total', i.total, 'duplicate', true);
  end if;
  v := public.sell(p_customer, p_items, p_paid, p_discounts);
  update public.invoices set client_ref = p_ref, offline_at = case when p_at is not null and p_at < now() - interval '1 minute' then p_at end
   where id = (v->>'id')::uuid;
  return v;
end $$;

revoke all on function public.sell_ref(text, uuid, jsonb, numeric, jsonb, timestamptz) from public, anon;
grant execute on function public.sell_ref(text, uuid, jsonb, numeric, jsonb, timestamptz) to authenticated;

-- تم ✔
