-- 18_security.sql — تقوية الأمان (آمن تشغّله أكتر من مرة)
-- 1) الزائر (anon) مايلمسش أي جدول خالص — بيستعمل الدوال العامة بس
-- 2) الزائر مايشغّلش غير الدوال العامة المقصودة
-- 3) تكلفة البضاعة (stock_value / unit_cost_piece) مش متاحة للمندوب
-- 4) شعار الشركة: صور بس (من غير SVG)

-- 1) الجداول
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on sequences from anon;

-- 2) الدوال: نشيل التشغيل من anon و public، ونرجّعه للمستخدم المسجّل لو كان عنده
do $$
declare f record; v_auth boolean;
  v_public text[] := array['get_public_info','get_maintenance','get_landing','submit_lead',
    'vendor_status','vendor_update','vendor_backup','vendor_change_secret','vendor_set_user_active','vendor_support_login'];
begin
  for f in select p.oid, p.oid::regprocedure::text sig, p.proname from pg_proc p
           where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' loop
    v_auth := has_function_privilege('authenticated', f.oid, 'execute');
    if f.proname = any (v_public) then
      execute format('grant execute on function %s to anon, authenticated', f.sig);
    else
      execute format('revoke all on function %s from public, anon', f.sig);
      if v_auth then execute format('grant execute on function %s to authenticated', f.sig); end if;
    end if;
  end loop;
end $$;
alter default privileges in schema public revoke execute on functions from public, anon;

-- 3) التكلفة: بتتحسب جوه الدوال بس، مش من الموبايل
do $$ begin
  if to_regprocedure('public.stock_value()') is not null then
    revoke all on function public.stock_value() from public, anon, authenticated; end if;
  if to_regprocedure('public.unit_cost_piece(text)') is not null then
    revoke all on function public.unit_cost_piece(text) from public, anon, authenticated; end if;
end $$;

-- 4) الشعار
update storage.buckets set allowed_mime_types = array['image/png','image/jpeg','image/webp'] where id = 'branding';
