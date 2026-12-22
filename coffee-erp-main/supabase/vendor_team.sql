-- =====================================================================
--  فريق hacket: أكتر من شخص يدخل لوحة المزوّد، كل واحد بصلاحية
--  يتشغّل في مشروعك إنت بس (مشروع لوحة hacket)، بعد vendor_hub.sql و landing.sql
--  آمن تشغّله أكتر من مرة
--
--  الأدوار:
--    owner   = صاحب الشغل: كل حاجة + إدارة الفريق
--    admin   = كل حاجة ماعدا إدارة الفريق
--    support = دعم فني: يشوف الشركات، يدخل كأدمن، يدير يوزرات الشركات. مايعدّلش الاشتراك ولا الدفعات
--    sales   = مبيعات: الديمو وطلبات التواصل بس
-- =====================================================================

alter table public.vendor_admins add column if not exists role text;
alter table public.vendor_admins add column if not exists name text;
alter table public.vendor_admins add column if not exists created_at timestamptz not null default now();
-- اللي موجودين قبل كده (إنت) يبقوا owner
update public.vendor_admins set role = 'owner' where role is null;
alter table public.vendor_admins alter column role set default 'support';
alter table public.vendor_admins alter column role set not null;
alter table public.vendor_admins drop constraint if exists vendor_admins_role_check;
alter table public.vendor_admins add constraint vendor_admins_role_check check (role in ('owner', 'admin', 'support', 'sales'));

-- شركة ديمو (المبيعات تشوف شركات الديمو بس)
alter table public.vendor_clients add column if not exists is_demo boolean not null default false;

create or replace function public.vendor_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.vendor_admins where user_id = auth.uid();
$$;
create or replace function public.vendor_can(p_what text) returns boolean
language sql stable security definer set search_path = public as $$
  select case p_what
    when 'team'    then public.vendor_role() = 'owner'
    when 'manage'  then public.vendor_role() in ('owner', 'admin')
    when 'support' then public.vendor_role() in ('owner', 'admin', 'support')
    when 'demo'    then public.vendor_role() in ('owner', 'admin', 'support', 'sales')
    else false end;
$$;
revoke all on function public.vendor_role(), public.vendor_can(text) from public, anon;
grant execute on function public.vendor_role(), public.vendor_can(text) to authenticated;

-- الفريق: كل عضو يشوف الأعضاء، والتعديل من الدوال تحت بس
drop policy if exists vendor_admins_self on public.vendor_admins;
drop policy if exists vendor_admins_team on public.vendor_admins;
create policy vendor_admins_team on public.vendor_admins for select to authenticated using (public.is_vendor());
revoke insert, update, delete on public.vendor_admins from authenticated;

-- الشركات: مشتركة بين الفريق
drop policy if exists vendor_clients_own on public.vendor_clients;
drop policy if exists vendor_clients_read on public.vendor_clients;
drop policy if exists vendor_clients_write on public.vendor_clients;
drop policy if exists vendor_clients_update on public.vendor_clients;
drop policy if exists vendor_clients_delete on public.vendor_clients;
create policy vendor_clients_read on public.vendor_clients for select to authenticated
  using (public.vendor_can('support') or (public.vendor_can('demo') and is_demo));
create policy vendor_clients_write on public.vendor_clients for insert to authenticated with check (public.vendor_can('manage'));
create policy vendor_clients_update on public.vendor_clients for update to authenticated using (public.vendor_can('manage')) with check (public.vendor_can('manage'));
create policy vendor_clients_delete on public.vendor_clients for delete to authenticated using (public.vendor_can('manage'));

-- الدفعات: owner و admin بس
drop policy if exists vendor_payments_own on public.vendor_payments;
drop policy if exists vendor_payments_team on public.vendor_payments;
create policy vendor_payments_team on public.vendor_payments for all to authenticated
  using (public.vendor_can('manage')) with check (public.vendor_can('manage'));

-- صفحة الموقع: owner و admin. طلبات التواصل: الكل يشوف ويحدّث، والمسح owner و admin
do $$ begin
  if to_regclass('public.landing_page') is not null then
    execute 'drop policy if exists landing_page_vendor on public.landing_page';
    execute 'drop policy if exists landing_page_read on public.landing_page';
    execute 'drop policy if exists landing_page_edit on public.landing_page';
    execute 'create policy landing_page_read on public.landing_page for select to authenticated using (public.is_vendor())';
    execute 'create policy landing_page_edit on public.landing_page for update to authenticated using (public.vendor_can(''manage'')) with check (public.vendor_can(''manage''))';
  end if;
  if to_regclass('public.landing_leads') is not null then
    execute 'drop policy if exists landing_leads_vendor on public.landing_leads';
    execute 'drop policy if exists landing_leads_read on public.landing_leads';
    execute 'drop policy if exists landing_leads_update on public.landing_leads';
    execute 'drop policy if exists landing_leads_delete on public.landing_leads';
    execute 'create policy landing_leads_read on public.landing_leads for select to authenticated using (public.is_vendor())';
    execute 'create policy landing_leads_update on public.landing_leads for update to authenticated using (public.is_vendor()) with check (public.is_vendor())';
    execute 'create policy landing_leads_delete on public.landing_leads for delete to authenticated using (public.vendor_can(''manage''))';
  end if;
end $$;

-- ===================== إدارة الفريق (owner بس) =====================
create or replace function public.vendor_team()
returns jsonb language sql stable security definer set search_path = public as $$
  select case when not public.is_vendor() then '[]'::jsonb else
    coalesce((select jsonb_agg(jsonb_build_object('id', a.user_id, 'email', u.email, 'name', a.name, 'role', a.role,
      'lastSignIn', u.last_sign_in_at, 'createdAt', a.created_at, 'me', a.user_id = auth.uid())
      order by case a.role when 'owner' then 0 when 'admin' then 1 when 'support' then 2 else 3 end, a.created_at)
      from public.vendor_admins a join auth.users u on u.id = a.user_id), '[]'::jsonb) end;
$$;

create or replace function public.vendor_team_save(p_email text, p_name text, p_role text, p_password text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_email text := lower(btrim(coalesce(p_email, ''))); v_id uuid; v_old text;
begin
  if not public.vendor_can('team') then raise exception 'إدارة الفريق لصاحب الحساب بس'; end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'الإيميل غير صحيح'; end if;
  if v_email ~ '@coffee\.local$' then raise exception 'ده حساب موظف في السيستم، استعمل إيميل حقيقي'; end if;
  if p_role not in ('owner', 'admin', 'support', 'sales') then raise exception 'الصلاحية غير صحيحة'; end if;
  if p_password is not null and p_password <> '' and length(p_password) < 10 then raise exception 'كلمة السر لازم تكون 10 حروف على الأقل'; end if;
  select id into v_id from auth.users where lower(email) = v_email;
  if v_id is null then
    if coalesce(p_password, '') = '' then raise exception 'اكتب كلمة سر للعضو الجديد'; end if;
    v_id := gen_random_uuid();
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change,
      email_change_token_current, phone_change, phone_change_token, reauthentication_token)
    values ('00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', v_email,
      extensions.crypt(p_password, extensions.gen_salt('bf')), now(),
      '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', '', '', '', '', '');
    insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (gen_random_uuid(), v_id, v_id::text, jsonb_build_object('sub', v_id::text, 'email', v_email, 'email_verified', true),
      'email', now(), now(), now());
  elsif coalesce(p_password, '') <> '' then
    update auth.users set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')), updated_at = now() where id = v_id;
    begin delete from auth.refresh_tokens where user_id = v_id::text; exception when others then null; end;
  end if;
  select role into v_old from public.vendor_admins where user_id = v_id;
  if v_old = 'owner' and p_role <> 'owner' and (select count(*) from public.vendor_admins where role = 'owner' and user_id <> v_id) = 0 then
    raise exception 'لازم يفضل owner واحد على الأقل';
  end if;
  insert into public.vendor_admins (user_id, role, name) values (v_id, p_role, nullif(btrim(p_name), ''))
  on conflict (user_id) do update set role = excluded.role, name = coalesce(excluded.name, public.vendor_admins.name);
  return public.vendor_team();
end $$;

create or replace function public.vendor_team_remove(p_user uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.vendor_can('team') then raise exception 'إدارة الفريق لصاحب الحساب بس'; end if;
  if p_user = auth.uid() then raise exception 'مينفعش تشيل نفسك'; end if;
  if (select role from public.vendor_admins where user_id = p_user) = 'owner'
     and (select count(*) from public.vendor_admins where role = 'owner' and user_id <> p_user) = 0 then
    raise exception 'لازم يفضل owner واحد على الأقل';
  end if;
  delete from public.vendor_admins where user_id = p_user;
  begin delete from auth.refresh_tokens where user_id = p_user::text; exception when others then null; end;
  return public.vendor_team();
end $$;

revoke all on function public.vendor_team(), public.vendor_team_save(text, text, text, text), public.vendor_team_remove(uuid) from public, anon;
grant execute on function public.vendor_team(), public.vendor_team_save(text, text, text, text), public.vendor_team_remove(uuid) to authenticated;

-- تم ✔
