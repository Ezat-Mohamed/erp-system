-- =====================================================================
--  تحديث: وضع الصيانة (الأدمن يقفل التطبيق على الموظفين ويفتحه في أي وقت)
--  شغّله مرة واحدة في Supabase → SQL Editor → New query → Run
--  آمن: مش بيمسح أي بيانات، وينفع يتشغل أكتر من مرة. محتاج ملف 04 يكون اتشغل قبله.
-- =====================================================================

alter table public.app_settings
  add column if not exists maintenance         boolean not null default false,
  add column if not exists maintenance_message text,
  add column if not exists maintenance_phone   text,
  add column if not exists maintenance_until   timestamptz;

-- حالة الصيانة: بتتقري حتى قبل تسجيل الدخول (عشان صفحة الدخول تعرض رسالة الصيانة)
create or replace function public.get_maintenance()
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('on', maintenance, 'message', maintenance_message, 'phone', maintenance_phone, 'until', maintenance_until)
    from public.app_settings where id = 1;
$$;
revoke all on function public.get_maintenance() from public;
grant execute on function public.get_maintenance() to anon, authenticated;

-- وقت الصيانة: أي حد غير الأدمن مايقدرش يبيع أو يبدأ شغل أو يطلب تحميل أو يضيف عميل
create or replace function public.block_in_maintenance()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce((select maintenance from public.app_settings where id = 1), false) and not public.is_admin() then
    raise exception 'التطبيق في الصيانة دلوقتي، جرّب بعد شوية';
  end if;
  return new;
end $$;

drop trigger if exists maintenance_guard on public.invoices;
create trigger maintenance_guard before insert on public.invoices for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.shifts;
create trigger maintenance_guard before insert on public.shifts for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.load_requests;
create trigger maintenance_guard before insert on public.load_requests for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.customers;
create trigger maintenance_guard before insert on public.customers for each row execute function public.block_in_maintenance();
drop trigger if exists maintenance_guard on public.invoice_edit_requests;
create trigger maintenance_guard before insert on public.invoice_edit_requests for each row execute function public.block_in_maintenance();

-- تم ✔
