-- Üyelik Yönetimi › Deneme listesi (app_settings.iap_preview_users).
-- Admin telefon numarasıyla hesap ekler / çıkarır; liste ad + maskeli
-- telefonla döner. Listedekiler ödeme anahtarları pasifken de ödeme
-- ekranlarını ve premium kilitlerini görür (IapGate + iap-verify).
-- Yalnız admin. Yeni fonksiyonlar; eski sürümleri etkilemez.
-- Geri alma: supabase/manual/rollback_20261129100000_iap_preview_admin.sql

create or replace function public.admin_iap_preview_list()
returns table (user_id uuid, full_name text, phone_masked text)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  return query
  with ids as (
    select (t.x #>> '{}')::uuid as id, t.ord
    from public.app_settings s,
         jsonb_array_elements(
           case when jsonb_typeof(s.value) = 'array' then s.value
                else '[]'::jsonb end
         ) with ordinality as t(x, ord)
    where s.key = 'iap_preview_users'
      and (t.x #>> '{}') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  ),
  acc as (
    select i.id, i.ord, split_part(u.email, '@', 1) as raw10
    from ids i
    left join auth.users u on u.id = i.id
  )
  select a.id,
         coalesce(
           (select nullif(trim(f.full_name), '')
              from public.person_name_for_phone(a.raw10) f
             limit 1),
           (select coalesce(nullif(trim(au.display_name), ''),
                            nullif(trim(au.name), ''))
              from public.app_users au
             where au.auth_uid = a.id::text
             limit 1),
           'Adsız hesap'
         ),
         case when a.raw10 ~ '^5[0-9]{9}$' then public._phone_mask(a.raw10) end
  from acc a
  order by a.ord;
end;
$$;

create or replace function public.admin_iap_preview_add(p_phone text)
returns table (user_id uuid, full_name text, phone_masked text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_uid uuid;
  v_item jsonb;
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    raise exception 'Geçerli bir telefon numarası girin.' using errcode = '22023';
  end if;
  v_uid := public.account_uid_for_phone(v_raw);
  if v_uid is null then
    raise exception 'Bu numarayla kayıtlı hesap yok.' using errcode = 'P0002';
  end if;
  v_item := jsonb_build_array(v_uid::text);
  insert into public.app_settings (key, value, updated_at)
  values ('iap_preview_users', v_item, now())
  on conflict (key) do update
    set value = case
                  when jsonb_typeof(public.app_settings.value) <> 'array' then v_item
                  when public.app_settings.value @> v_item then public.app_settings.value
                  else public.app_settings.value || v_item
                end,
        updated_at = now();
  return query select * from public.admin_iap_preview_list();
end;
$$;

create or replace function public.admin_iap_preview_remove(p_uid uuid)
returns table (user_id uuid, full_name text, phone_masked text)
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  update public.app_settings s
     set value = coalesce(
           (select jsonb_agg(t.x order by t.ord)
              from jsonb_array_elements(
                     case when jsonb_typeof(s.value) = 'array' then s.value
                          else '[]'::jsonb end
                   ) with ordinality as t(x, ord)
             where (t.x #>> '{}') <> p_uid::text),
           '[]'::jsonb),
         updated_at = now()
   where s.key = 'iap_preview_users';
  return query select * from public.admin_iap_preview_list();
end;
$$;

revoke all on function public.admin_iap_preview_list() from public, anon;
revoke all on function public.admin_iap_preview_add(text) from public, anon;
revoke all on function public.admin_iap_preview_remove(uuid) from public, anon;
grant execute on function public.admin_iap_preview_list() to authenticated;
grant execute on function public.admin_iap_preview_add(text) to authenticated;
grant execute on function public.admin_iap_preview_remove(uuid) to authenticated;
