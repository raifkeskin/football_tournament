-- Kullanıcılar kendi profil fotoğrafını ekleyemez (fotoğrafı takım /
-- turnuva sorumlusu ya da admin ekler). Sunucuda engellenir: eski
-- sürümler de etkilenir. Kaldırmak (foto silmek) serbest.
-- Muaf: admin, turnuva kurucusu, bölge sorumlusu.
-- Yeniden açmak:
--   update app_settings set value = 'true' where key = 'self_photo_upload_enabled';

insert into public.app_settings (key, value)
values ('self_photo_upload_enabled', 'false'::jsonb)
on conflict (key) do update set value = 'false'::jsonb;

create or replace function public.self_photo_allowed()
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce((select value from public.app_settings
                    where key = 'self_photo_upload_enabled'), 'true'::jsonb) = 'true'::jsonb
      or public.is_admin()
      or exists (select 1 from public.league_owners o where o.user_id = auth.uid())
      or exists (select 1 from public.region_owners r where r.user_id = auth.uid());
$$;
revoke all on function public.self_photo_allowed() from public, anon;
grant execute on function public.self_photo_allowed() to authenticated;

CREATE OR REPLACE FUNCTION public.submit_profile_change(p_changes jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_player uuid;
  v_current jsonb;
  v_clean jsonb := '{}'::jsonb;
  v_prev jsonb := '{}'::jsonb;
  v_key text;
  v_val jsonb;
  v_locked text[];
  v_photo_prefix text;
  v_id uuid;
  v_int int;
  v_date date;
  v_main text;
  v_sub text;
  v_name text;
  v_surname text;
  v_txt text;
  v_verified boolean;
  v_req jsonb := '{}'::jsonb;
  v_req_prev jsonb := '{}'::jsonb;
begin
  if v_uid is null then
    raise exception 'Giriş yapmalısınız.';
  end if;
  if p_changes is null or jsonb_typeof(p_changes) <> 'object' then
    raise exception 'Geçersiz talep.';
  end if;
  if p_changes ? 'photo_url' and not public.self_photo_allowed() then
    raise exception 'Profil fotoğrafını kendin ekleyemezsin. Fotoğrafını turnuva sorumlusu ekler.'
      using errcode = '42501';
  end if;

  select id into v_player from public.players where auth_uid = v_uid limit 1;
  if v_player is null then
    raise exception 'Hesabınıza bağlı oyuncu kaydı yok.';
  end if;

  v_current := public.player_profile_values(v_player);
  v_verified := exists (select 1 from public.player_verifications v
                         where v.player_id = v_player);
  v_photo_prefix := '/storage/v1/object/public/media/profile_requests/'
    || v_uid::text || '/';

  for v_key, v_val in select * from jsonb_each(p_changes) loop
    if v_key = 'birth_date' then
      raise exception 'Doğum tarihi uygulamadan değiştirilemez.';
    end if;
    if v_key not in ('photo_url', 'height', 'weight', 'main_position',
                     'sub_position', 'birth_date', 'name', 'surname') then
      raise exception 'Bu alan değiştirilemez: %', v_key;
    end if;

    if jsonb_typeof(v_val) = 'null' then
      raise exception 'Alan boş bırakılamaz: %', v_key;
    end if;

    case v_key
      when 'photo_url' then
        if position(v_photo_prefix in (v_val #>> '{}')) = 0 then
          raise exception 'Fotoğraf geçersiz.';
        end if;
      when 'height' then
        v_int := (v_val #>> '{}')::int;
        if v_int < 120 or v_int > 230 then
          raise exception 'Boy 120-230 cm arasında olmalı.';
        end if;
        v_val := to_jsonb(v_int);
      when 'weight' then
        v_int := (v_val #>> '{}')::int;
        if v_int < 35 or v_int > 200 then
          raise exception 'Kilo 35-200 kg arasında olmalı.';
        end if;
        v_val := to_jsonb(v_int);
      when 'main_position' then
        if (v_val #>> '{}') not in ('Kaleci', 'Defans', 'Orta Saha', 'Forvet') then
          raise exception 'Mevki geçersiz.';
        end if;
      when 'sub_position' then
        -- Boş = alt mevki yok (kaleci).
        if (v_val #>> '{}') not in ('', 'Stoper', 'Sol Bek', 'Sağ Bek',
            'Defansif', 'Merkez', 'Ofansif', 'Sol Kanat', 'Sağ Kanat',
            'Santrfor', 'Sol Kanat Forvet', 'Sağ Kanat Forvet') then
          raise exception 'Alt mevki geçersiz.';
        end if;
      when 'name', 'surname' then
        -- Kimliği onaylı profilde ad soyadda yalnız Türkçe harfler
        -- düzeltilebilir ("Bılge" → "Bilge"); onaysız profilde ad soyad
        -- değişebilir ama onaya gider.
        v_txt := btrim(regexp_replace(v_val #>> '{}', '\s+', ' ', 'g'));
        if v_txt = '' then
          raise exception 'Ad soyad boş bırakılamaz.';
        end if;
        if v_verified and public._id_fold(v_txt) is distinct from public._id_fold(
             (select case when v_key = 'name' then p.name else p.surname end
                from public.players p where p.id = v_player)) then
          raise exception 'Ad soyadda yalnız Türkçe harfler (ı, ğ, ş, ü, ö, ç) düzeltilebilir.';
        end if;
        v_val := to_jsonb(v_txt);
      when 'birth_date' then
        v_date := (v_val #>> '{}')::date;
        if v_date < date '1940-01-01'
           or v_date > (current_date - interval '10 years')::date then
          raise exception 'Doğum tarihi geçersiz.';
        end if;
        v_val := to_jsonb(v_date);
    end case;

    -- Değişmeyen alan talebe girmez.
    if (v_current -> v_key) is distinct from v_val then
      v_clean := v_clean || jsonb_build_object(v_key, v_val);
      v_prev := v_prev || jsonb_build_object(v_key, v_current -> v_key);
    end if;
  end loop;

  if v_clean = '{}'::jsonb then
    raise exception 'Değişiklik yok.';
  end if;

  -- Onaysız profilde ad soyad onaya gider; kalan her şey doğrudan yazılır
  -- (fotoğraf, boy, kilo, mevki; onaylı profilde Türkçe harf düzeltmesi).
  if not v_verified and (v_clean ? 'name' or v_clean ? 'surname') then
    select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) into v_req
      from jsonb_each(v_clean) e(k, v) where k in ('name', 'surname');
    select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) into v_req_prev
      from jsonb_each(v_prev) e(k, v) where k in ('name', 'surname');
    v_clean := v_clean - 'name' - 'surname';
    if exists (select 1 from public.profile_change_requests r
                where r.player_id = v_player and r.status = 'pending'
                  and (r.changes ? 'name' or r.changes ? 'surname')) then
      raise exception 'Ad soyad için onay bekleyen talebin var.';
    end if;
  end if;

  v_main := coalesce(v_clean ->> 'main_position', v_current ->> 'main_position');
  v_sub := coalesce(v_clean ->> 'sub_position', v_current ->> 'sub_position');
  if v_main = 'Kaleci' or v_sub = '' then
    v_sub := null;
  end if;
  update public.players p
     set photo_url = coalesce(v_clean ->> 'photo_url', p.photo_url),
         height = coalesce((v_clean ->> 'height')::int, p.height),
         weight = coalesce((v_clean ->> 'weight')::int, p.weight),
         main_position = v_main,
         sub_position = v_sub,
         other_positions = case
           when (v_clean ? 'main_position' or v_clean ? 'sub_position')
                and v_sub is not null
             then array_remove(p.other_positions, v_sub)
           else p.other_positions end,
         name = coalesce(v_clean ->> 'name', p.name),
         surname = coalesce(v_clean ->> 'surname', p.surname)
   where p.id = v_player;

  if v_req <> '{}'::jsonb then
    insert into public.profile_change_requests (player_id, requested_by, changes, previous)
    values (v_player, v_uid, v_req, v_req_prev)
    returning id into v_id;
  end if;
  return v_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_my_photo(p_url text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_raw text := split_part(coalesce(auth.jwt() ->> 'email', ''), '@', 1);
  v_url text := nullif(trim(coalesce(p_url, '')), '');
begin
  if v_uid is null then
    raise exception 'Giriş yapmalısınız.' using errcode = '42501';
  end if;
  if v_url is not null and not public.self_photo_allowed() then
    raise exception 'Profil fotoğrafını kendin ekleyemezsin. Fotoğrafını turnuva sorumlusu ekler.'
      using errcode = '42501';
  end if;
  if v_url is not null and v_url not like '%/storage/v1/object/public/media/staff/' || v_uid::text || '/%' then
    raise exception 'Geçersiz fotoğraf adresi.';
  end if;
  update public.app_users set photo_url = v_url where auth_uid = v_uid::text;
  if not found and v_raw ~ '^5[0-9]{9}$' then
    insert into public.app_users (phone, auth_uid, role, photo_url)
    values (v_raw, v_uid::text, 'player', v_url)
    on conflict (phone) do update
      set auth_uid = excluded.auth_uid, photo_url = excluded.photo_url;
  end if;
end;
$function$;
