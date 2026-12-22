-- =====================================================================
--  تحديث: استيراد العملاء والأصناف من Excel
--  شغّله مرة واحدة في Supabase → SQL Editor → Run (آمن ويتشغل أكتر من مرة، محتاج 12 قبله)
-- =====================================================================

-- أرقام التليفون للمقارنة (أرقام بس، والـ 2+ بتتشال)
create or replace function public.norm_phone(p text) returns text
language sql immutable as $$
  select nullif(regexp_replace(regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g'), '^(002|20)(?=1)', '0'), '');
$$;

-- p_rows: [{"code","shop","contact","phone","phone2","address","area","route","shop_type","notes","lat","lng","balance"}]
-- p_mode: 'skip' = العميل الموجود (نفس الكود أو التليفون) يتساب • 'update' = بياناته تتحدث
-- الرصيد (balance): موجب = عليه فلوس، سالب = ليه. بيتسجل رصيد افتتاحي بس لو العميل ملوش حركات قبل كده.
create or replace function public.import_customers(p_rows jsonb, p_mode text default 'skip')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  r jsonb; i int := 0; v_id uuid; v_routes text[]; v_route text; v_ins int := 0; v_upd int := 0; v_skip int := 0; v_bal int := 0;
  v_errs jsonb := '[]'::jsonb; v_shop text; v_code text; v_phone text; v_amt numeric; v_e uuid; v_acc boolean;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if jsonb_typeof(p_rows) <> 'array' then raise exception 'البيانات غلط'; end if;
  if jsonb_array_length(p_rows) > 1000 then raise exception 'ابعت 1000 صف بالكتير في المرة'; end if;
  select array_agg(x->>'name') into v_routes from public.app_settings s, jsonb_array_elements(coalesce(s.routes, '[]'::jsonb)) x where s.id = 1;
  v_acc := exists (select 1 from public.accounts where sys = 'opening') and exists (select 1 from public.accounts where sys = 'ar');

  for r in select * from jsonb_array_elements(p_rows) loop
    i := i + 1;
    begin
      v_shop := nullif(btrim(r->>'shop'), '');
      v_code := nullif(btrim(r->>'code'), '');
      v_phone := public.norm_phone(r->>'phone');
      v_route := nullif(btrim(r->>'route'), '');
      if v_shop is null then raise exception 'اسم المحل فاضي'; end if;
      if v_route is null then raise exception 'خط السير فاضي'; end if;
      if v_routes is not null and not (v_route = any(v_routes)) then raise exception 'خط السير «%» مش موجود في إعدادات الشركة', v_route; end if;

      v_id := null;
      if v_code is not null then select id into v_id from public.customers where code = v_code limit 1; end if;
      if v_id is null and v_phone is not null then
        select id into v_id from public.customers where public.norm_phone(phone) = v_phone or public.norm_phone(phone2) = v_phone limit 1;
      end if;

      if v_id is not null and p_mode <> 'update' then
        v_skip := v_skip + 1;
      elsif v_id is not null then
        update public.customers set
          shop = v_shop,
          contact = coalesce(nullif(btrim(r->>'contact'), ''), contact),
          phone = coalesce(nullif(btrim(r->>'phone'), ''), phone),
          phone2 = coalesce(nullif(btrim(r->>'phone2'), ''), phone2),
          address = coalesce(nullif(btrim(r->>'address'), ''), address),
          area = coalesce(nullif(btrim(r->>'area'), ''), area),
          route = v_route,
          shop_type = coalesce(nullif(btrim(r->>'shop_type'), ''), shop_type),
          notes = coalesce(nullif(btrim(r->>'notes'), ''), notes),
          lat = coalesce(nullif(r->>'lat', '')::double precision, lat),
          lng = coalesce(nullif(r->>'lng', '')::double precision, lng)
        where id = v_id;
        v_upd := v_upd + 1;
      else
        insert into public.customers (code, shop, contact, phone, phone2, address, area, route, shop_type, notes, lat, lng)
        values (v_code, v_shop, nullif(btrim(r->>'contact'), ''), nullif(btrim(r->>'phone'), ''), nullif(btrim(r->>'phone2'), ''),
                nullif(btrim(r->>'address'), ''), nullif(btrim(r->>'area'), ''), v_route, nullif(btrim(r->>'shop_type'), ''),
                nullif(btrim(r->>'notes'), ''), nullif(r->>'lat', '')::double precision, nullif(r->>'lng', '')::double precision)
        returning id into v_id;
        v_ins := v_ins + 1;
      end if;

      -- الرصيد الافتتاحي
      v_amt := round(coalesce(nullif(regexp_replace(coalesce(r->>'balance', ''), '[^0-9.\-]', '', 'g'), '')::numeric, 0), 2);
      if v_amt <> 0 and v_acc and v_id is not null
         and not exists (select 1 from public.journal_lines where account_id = public.acc_id('ar') and party_id = v_id) then
        v_e := public.post_entry(public.cairo_today(), 'رصيد افتتاحي — ' || v_shop, 'opening', v_id, jsonb_build_array(
          jsonb_build_object('sys', 'ar', 'dr', greatest(v_amt, 0), 'cr', greatest(-v_amt, 0), 'party', v_id),
          jsonb_build_object('sys', 'opening', 'dr', greatest(-v_amt, 0), 'cr', greatest(v_amt, 0))));
        v_bal := v_bal + 1;
      end if;
    exception when others then
      v_errs := v_errs || jsonb_build_object('row', coalesce((r->>'_row')::int, i), 'shop', r->>'shop', 'error', sqlerrm);
    end;
  end loop;
  return jsonb_build_object('inserted', v_ins, 'updated', v_upd, 'skipped', v_skip, 'balances', v_bal, 'errors', v_errs);
end $$;

-- p_rows: [{"code","name","short","category","unit","piece","pieces","price","cost"}]
-- الصنف بيتعرف بالكود، ولو مفيش كود بالاسم. السعر والتكلفة للوحدة (الكرتونة/الباكتة)
create or replace function public.import_products(p_rows jsonb, p_mode text default 'skip')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  r jsonb; i int := 0; v_id text; v_ins int := 0; v_upd int := 0; v_skip int := 0; v_errs jsonb := '[]'::jsonb;
  v_name text; v_code text; v_pieces int; v_price numeric; v_cost numeric;
begin
  if not public.is_admin() then raise exception 'غير مسموح'; end if;
  if jsonb_typeof(p_rows) <> 'array' then raise exception 'البيانات غلط'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    i := i + 1;
    begin
      v_name := nullif(btrim(r->>'name'), '');
      v_code := nullif(btrim(r->>'code'), '');
      if v_name is null then raise exception 'اسم الصنف فاضي'; end if;
      v_pieces := greatest(1, coalesce(nullif(regexp_replace(coalesce(r->>'pieces', ''), '[^0-9]', '', 'g'), '')::int, 1));
      v_price := nullif(regexp_replace(coalesce(r->>'price', ''), '[^0-9.]', '', 'g'), '')::numeric;
      v_cost := nullif(regexp_replace(coalesce(r->>'cost', ''), '[^0-9.]', '', 'g'), '')::numeric;
      v_id := null;
      if v_code is not null then select id into v_id from public.products where code = v_code limit 1; end if;
      if v_id is null then select id into v_id from public.products where btrim(name) = v_name limit 1; end if;

      if v_id is not null and p_mode <> 'update' then
        v_skip := v_skip + 1;
      elsif v_id is not null then
        update public.products set
          name = v_name, short = coalesce(nullif(btrim(r->>'short'), ''), short),
          code = coalesce(v_code, code), category = coalesce(nullif(btrim(r->>'category'), ''), category),
          unit_name = coalesce(nullif(btrim(r->>'unit'), ''), unit_name), piece_name = coalesce(nullif(btrim(r->>'piece'), ''), piece_name),
          pieces = case when nullif(r->>'pieces', '') is null then pieces else v_pieces end,
          price = coalesce(v_price, price), active = true
        where id = v_id;
        v_upd := v_upd + 1;
      else
        if v_price is null then raise exception 'سعر البيع فاضي'; end if;
        v_id := 'p_' || substr(md5(random()::text || clock_timestamp()::text), 1, 10);
        insert into public.products (id, name, short, price, code, category, unit_name, piece_name, pieces, active, sort)
        values (v_id, v_name, coalesce(nullif(btrim(r->>'short'), ''), left(v_name, 20)), v_price, v_code,
                coalesce(nullif(btrim(r->>'category'), ''), ''), coalesce(nullif(btrim(r->>'unit'), ''), 'كرتونة'),
                coalesce(nullif(btrim(r->>'piece'), ''), 'قطعة'), v_pieces, true,
                coalesce((select max(sort) + 1 from public.products), 0));
        v_ins := v_ins + 1;
      end if;
      if v_cost is not null then
        insert into public.product_costs (product_id, raw, pack, items)
        values (v_id, v_cost, 0, jsonb_build_array(jsonb_build_object('name', 'تكلفة الوحدة', 'amount', v_cost, 'per', 'pack')))
        on conflict (product_id) do update set raw = excluded.raw, pack = 0, items = excluded.items;
      end if;
    exception when others then
      v_errs := v_errs || jsonb_build_object('row', coalesce((r->>'_row')::int, i), 'shop', r->>'name', 'error', sqlerrm);
    end;
  end loop;
  return jsonb_build_object('inserted', v_ins, 'updated', v_upd, 'skipped', v_skip, 'errors', v_errs);
end $$;

revoke all on function public.import_customers(jsonb, text), public.import_products(jsonb, text) from public, anon;
grant execute on function public.import_customers(jsonb, text), public.import_products(jsonb, text), public.norm_phone(text) to authenticated;

-- تم ✔
