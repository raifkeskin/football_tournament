-- Taraftar ↔ futbolcu profili: çift kayıt önlemi ve admin onaylı bağlama.
--
--  * Taraftar kaydında ad soyad bir futbolcu profiliyle (hesapsız, kadrosu
--    olan) eşleşirse uygulama "Turnuvada futbolcu olarak oynuyor musunuz?"
--    diye sorar (fan_signup_player_check). Evet → futbolcu kaydı; Hayır →
--    taraftar kaydı. Kayıt hiçbir zaman engellenmez.
--  * register_fan her kayıtta (eski sürümler dahil) eşleşmeleri
--    fan_player_matches'e yazar, adminlere Telegram'dan haber verir.
--  * Taraftar hesabı sonradan menüden kimliğini (yalnız NFC çip) okutup
--    futbolcu profiline bağlanma TALEBİ açar (fan_link_request). Sunucu
--    kimliğin karttan okunduğunu doğrulayamadığı için bağlama OTOMATİK
--    DEĞİL: admin Telegram'dan ya da uygulamadan onaylar (fan_link_decide).
--    Onayda tüm koşullar yeniden denetlenir.
--  * Kapı: app_settings fan_link_enabled (false) → yalnız admin ve
--    fan_link_test_phones listesindeki taraftar numaraları.
--  * Tablolara doğrudan erişim yok; yalnız SECURITY DEFINER fonksiyonlar.

insert into public.app_settings (key, value) values
  ('fan_link_enabled', 'false'::jsonb),
  ('fan_link_test_phones', '[]'::jsonb)
on conflict (key) do nothing;

alter table public.fan_members
  add column if not exists linked_player_id uuid
    references public.players(id) on delete set null,
  add column if not exists linked_at timestamptz;

create table if not exists public.fan_player_matches (
  id uuid primary key default gen_random_uuid(),
  fan_user_id uuid not null references auth.users(id) on delete cascade,
  player_id uuid not null references public.players(id) on delete cascade,
  -- yes / no: kayıtta sorulan sorunun cevabı; null: soru gösterilmedi
  -- (eski sürüm ya da bu özellikten önceki kayıt).
  answer text check (answer in ('yes', 'no')),
  source text not null default 'signup' check (source in ('signup', 'backfill')),
  status text not null default 'open'
    check (status in ('open', 'dismissed', 'linked')),
  created_at timestamptz not null default now(),
  decided_by uuid,
  decided_at timestamptz,
  unique (fan_user_id, player_id)
);

create table if not exists public.fan_link_requests (
  id uuid primary key default gen_random_uuid(),
  fan_user_id uuid not null references auth.users(id) on delete cascade,
  player_id uuid references public.players(id) on delete cascade,
  -- pending: admin onayı bekliyor; blocked: sistem reddetti (reason);
  -- approved / rejected: admin kararı.
  result text not null
    check (result in ('pending', 'approved', 'rejected', 'blocked')),
  reason text,
  first_name text not null,
  last_name text not null,
  birth_date date not null,
  tc_hash text not null,
  matched_by text check (matched_by in ('tc', 'tc_pending', 'name_birth')),
  -- Profilde taraftarınkinden farklı bir numara vardı (onay kartında uyarı).
  profile_phone text,
  created_at timestamptz not null default now(),
  decided_by uuid,
  decided_at timestamptz
);

create unique index if not exists fan_link_requests_one_pending
  on public.fan_link_requests (fan_user_id) where result = 'pending';
create index if not exists fan_link_requests_player_idx
  on public.fan_link_requests (player_id);
create index if not exists fan_player_matches_player_idx
  on public.fan_player_matches (player_id);

alter table public.fan_player_matches enable row level security;
alter table public.fan_link_requests enable row level security;
revoke all on public.fan_player_matches from anon, authenticated;
revoke all on public.fan_link_requests from anon, authenticated;

-- ------------------------------------------------------------- yardımcılar

create or replace function public._phone_mask(p_raw10 text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when coalesce(p_raw10, '') ~ '^[0-9]{10}$'
    then '0' || substr(p_raw10, 1, 3) || ' *** ** ' || substr(p_raw10, 9, 2)
    else coalesce(p_raw10, '') end
$$;

create or replace function public._fan_link_open_for(p_raw10 text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select value = 'true'::jsonb from public.app_settings
                    where key = 'fan_link_enabled'), false)
      or exists (select 1 from public.app_settings
                  where key = 'fan_link_test_phones'
                    and jsonb_typeof(value) = 'array'
                    and value ? coalesce(p_raw10, ''))
$$;

-- Ad soyadı (kelime bazlı, Türkçe harf katlamalı) tutan, hesabı olmayan ve
-- en az bir kadroda bulunan futbolcu profilleri.
create or replace function public._fan_name_candidates(p_first text, p_last text)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select p.id
    from public.players p
   where p.auth_uid is null
     and length(btrim(coalesce(p_first, ''))) >= 2
     and length(btrim(coalesce(p_last, ''))) >= 2
     and (' ' || public._id_fold(p_last) || ' ' like '% ' || public._id_fold(p.surname) || ' %'
          or ' ' || public._id_fold(p.surname) || ' ' like '% ' || public._id_fold(p_last) || ' %')
     and (' ' || public._id_fold(p_first) || ' ' like '% ' || public._id_fold(p.name) || ' %'
          or ' ' || public._id_fold(p.name) || ' ' like '% ' || public._id_fold(p_first) || ' %')
     and exists (select 1 from public.season_team_players s where s.player_id = p.id)
$$;

-- Profilin güncel takımı ve turnuvası (Telegram / liste metni).
create or replace function public._player_team_line(p_player uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select t.name || ' · ' || l.name
      from public.season_team_players s
      join public.teams t on t.id = s.team_id
      join public.seasons se on se.id = s.season_id
      join public.leagues l on l.id = se.league_id
     where s.player_id = p_player
     order by s.is_active desc, s.created_at desc nulls last
     limit 1), 'kadro yok')
$$;

create or replace function public._fan_admin_ids()
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(user_id), '{}') from public.admins where user_id is not null
$$;

-- Kayıtta eşleşmeleri yazar, Telegram'a haber verir. Hata kaydı bozmaz.
create or replace function public._fan_record_matches(
  p_fan uuid, p_first text, p_last text, p_answer text, p_phone text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_player uuid;
  v_id uuid;
  v_p public.players%rowtype;
begin
  for v_player in select * from public._fan_name_candidates(p_first, p_last)
  loop
    insert into public.fan_player_matches (fan_user_id, player_id, answer)
    values (p_fan, v_player, case when p_answer in ('yes', 'no') then p_answer end)
    on conflict (fan_user_id, player_id) do nothing
    returning id into v_id;
    if v_id is null then
      continue;
    end if;
    select p.* into v_p from public.players p where p.id = v_player;
    perform public.telegram_notify(
      public._fan_admin_ids(),
      '👥 Olası çift kayıt (taraftar)' || E'\n'
        || 'Taraftar: ' || p_first || ' ' || p_last || ' · '
        || public._phone_mask(p_phone) || E'\n'
        || 'Futbolcu: ' || coalesce(v_p.name, '') || ' ' || coalesce(v_p.surname, '')
        || ' · ' || public._player_team_line(v_player) || E'\n'
        || 'Soru: ' || case p_answer
             when 'no' then '"Futbolcu değilim" dedi'
             else 'gösterilmedi (eski sürüm)' end || E'\n'
        || 'Hesaplar bağlanmadı. Kişi futbolcuysa menüden kimliğini okutup '
        || 'bağlama talebi açabilir.',
      jsonb_build_array(jsonb_build_array(
        jsonb_build_object('text', '❌ Farklı kişi', 'callback_data', 'fanm_no:' || v_id)
      ))
    );
  end loop;
exception when others then
  raise warning '_fan_record_matches: %', sqlerrm;
end;
$$;

-- --------------------------------------------------------- kayıt sorusu

create or replace function public.fan_signup_player_check(
  p_phone text, p_first text, p_last text
)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public._fan_link_open_for(public.phone_raw10(p_phone)) then
    return false;
  end if;
  return exists (select 1 from public._fan_name_candidates(
    btrim(coalesce(p_first, '')), btrim(coalesce(p_last, ''))));
end;
$$;

revoke all on function public.fan_signup_player_check(text, text, text) from public;
grant execute on function public.fan_signup_player_check(text, text, text) to anon, authenticated;

-- register_fan: + p_player_answer (eski sürüm göndermez → null).
drop function if exists public.register_fan(text, text, text, text, text, integer, integer, text, boolean);

create or replace function public.register_fan(
  p_phone text, p_code text, p_password text, p_first text, p_last text,
  p_province_id integer, p_district_id integer, p_terms_version text,
  p_terms_accepted boolean, p_player_answer text default null
)
 returns text
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_first text := btrim(coalesce(p_first, ''));
  v_last text := btrim(coalesce(p_last, ''));
  v_uid uuid;
  v_otp text;
begin
  if not public.self_registration_enabled() then
    return 'disabled';
  end if;
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return 'invalid_phone';
  end if;
  if length(v_first) < 2 or length(v_last) < 2
     or length(v_first) > 40 or length(v_last) > 40 then
    return 'invalid_name';
  end if;
  if p_password is null or length(p_password) not between 6 and 10
     or p_password !~ '[^A-Za-z]' then
    return 'weak_password';
  end if;
  if not coalesce(p_terms_accepted, false)
     or coalesce(p_terms_version, '') <> '2026-11-v1' then
    return 'terms_required';
  end if;
  if (p_province_id is null) <> (p_district_id is null)
     or (p_province_id is not null and not exists (
       select 1 from public.turkey_districts
        where id = p_district_id and province_id = p_province_id)) then
    return 'invalid_location';
  end if;
  if exists (
    select 1 from auth.users where email = v_raw || '@masterclass.com'
  ) then
    return 'has_account';
  end if;
  v_otp := public._otp_consume(v_raw, p_code);
  if v_otp <> 'ok' then
    return v_otp;
  end if;
  v_uid := public.set_phone_account_password(
    v_raw, p_password, false, v_first || ' ' || v_last
  );
  update public.app_users
     set role = 'fan'
   where auth_uid = v_uid::text;
  insert into public.fan_members (
    user_id, phone_raw10, first_name, last_name, province_id, district_id,
    terms_version, terms_accepted_at
  ) values (
    v_uid, v_raw, v_first, v_last, p_province_id, p_district_id,
    p_terms_version, now()
  );
  perform public._fan_record_matches(v_uid, v_first, v_last, p_player_answer, v_raw);
  return 'ok';
end;
$function$;

revoke all on function public.register_fan(text, text, text, text, text, integer, integer, text, boolean, text) from public;
grant execute on function public.register_fan(text, text, text, text, text, integer, integer, text, boolean, text) to anon, authenticated;

-- ------------------------------------------------------- bağlama talebi

-- Menü için: taraftar mı, kapı açık mı, bağlı mı, bekleyen talep var mı.
create or replace function public.fan_link_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  f public.fan_members%rowtype;
  r public.fan_link_requests%rowtype;
begin
  if v_uid is null then
    return jsonb_build_object('fan', false);
  end if;
  select * into f from public.fan_members where user_id = v_uid;
  if not found then
    return jsonb_build_object('fan', false);
  end if;
  select * into r from public.fan_link_requests
   where fan_user_id = v_uid order by created_at desc limit 1;
  return jsonb_build_object(
    'fan', true,
    'allowed', public.is_admin() or public._fan_link_open_for(f.phone_raw10),
    'linked', exists (select 1 from public.players where auth_uid = v_uid),
    'pending', coalesce(r.result = 'pending', false),
    'last_result', r.result,
    'last_reason', r.reason
  );
end;
$$;

revoke all on function public.fan_link_status() from public;
grant execute on function public.fan_link_status() to authenticated;

create or replace function public.fan_link_request(
  p_first text, p_last text, p_birth date, p_tc text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  f public.fan_members%rowtype;
  v_first text := coalesce(public.tr_name_fix(p_first), '');
  v_last text := coalesce(public.tr_name_fix(p_last), '');
  v_hash text;
  v_player uuid;
  v_by text;
  v_count int;
  v_reason text;
  v_p public.players%rowtype;
  v_other_pending int;
  v_id uuid;
  v_text text;
begin
  if v_uid is null
     or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    return 'not_fan';
  end if;
  select * into f from public.fan_members where user_id = v_uid;
  if not found then
    return 'not_fan';
  end if;
  if exists (select 1 from public.players where auth_uid = v_uid) then
    return 'already_linked';
  end if;
  if not (public.is_admin() or public._fan_link_open_for(f.phone_raw10)) then
    return 'disabled';
  end if;
  if not public.tc_valid(p_tc) then
    return 'invalid_tc';
  end if;
  if length(v_first) < 2 or length(v_last) < 2
     or p_birth is null or p_birth < date '1940-01-01'
     or p_birth > (current_date - interval '10 years')::date then
    return 'invalid_data';
  end if;
  if exists (select 1 from public.fan_link_requests
              where fan_user_id = v_uid and result = 'pending') then
    return 'already_pending';
  end if;
  if (select count(*) from public.fan_link_requests
       where fan_user_id = v_uid
         and created_at > now() - interval '24 hours') >= 5 then
    return 'too_many';
  end if;

  v_hash := public._identity_hash(p_tc);

  -- Eşleşme sırası Kayıt Ol → Futbolcu ile aynı (TC onayı, TC bekleyen,
  -- ad + soyad + doğum tarihi; yalnız yılı bilinen profilde yıl).
  select v.player_id into v_player
    from public.player_verifications v where v.tc_hash = v_hash;
  if v_player is not null then
    v_by := 'tc';
  else
    select d.player_id into v_player
      from public.player_tc_pending d
     where d.tc_hash = v_hash
       and not exists (select 1 from public.player_verifications v
                        where v.player_id = d.player_id);
    if v_player is not null then
      v_by := 'tc_pending';
    end if;
  end if;
  if v_player is null then
    select count(*), min(p.id::text)::uuid into v_count, v_player
      from public.players p
     where (p.birth_date = p_birth
            or (to_char(p.birth_date, 'MM-DD') = '01-01'
                and extract(year from p.birth_date) = extract(year from p_birth)))
       and (' ' || public._id_fold(v_last) || ' ' like '% ' || public._id_fold(p.surname) || ' %'
            or ' ' || public._id_fold(p.surname) || ' ' like '% ' || public._id_fold(v_last) || ' %')
       and (' ' || public._id_fold(v_first) || ' ' like '% ' || public._id_fold(p.name) || ' %'
            or ' ' || public._id_fold(p.name) || ' ' like '% ' || public._id_fold(v_first) || ' %')
       and not exists (select 1 from public.player_verifications v
                        where v.player_id = p.id);
    if v_count > 1 then
      v_player := null;
      v_reason := 'ambiguous';
    elsif v_player is not null then
      v_by := 'name_birth';
    else
      v_reason := 'not_found';
    end if;
  end if;

  if v_player is not null then
    select p.* into v_p from public.players p where p.id = v_player;
    if v_p.auth_uid is not null then
      v_reason := 'profile_has_account';
    elsif exists (select 1 from public.player_verifications v
                   where v.player_id = v_player and v.tc_hash <> v_hash) then
      v_reason := 'profile_other_id';
    elsif exists (select 1 from public.player_verifications v
                   where v.tc_hash = v_hash and v.player_id <> v_player) then
      v_reason := 'id_on_other_profile';
    elsif exists (select 1 from public.players o
                   where o.phone = f.phone_raw10 and o.id <> v_player) then
      v_reason := 'phone_taken';
    end if;
  end if;

  insert into public.fan_link_requests (
    fan_user_id, player_id, result, reason, first_name, last_name,
    birth_date, tc_hash, matched_by, profile_phone
  ) values (
    v_uid, v_player,
    case when v_reason is null then 'pending' else 'blocked' end,
    v_reason, v_first, v_last, p_birth, v_hash, v_by,
    case when v_reason is null and coalesce(v_p.phone, '') <> ''
              and v_p.phone <> f.phone_raw10 then v_p.phone end
  ) returning id into v_id;

  insert into public.identity_events (player_id, action, user_id)
  values (v_player, 'fan_link_request: ' || coalesce(v_reason, 'pending'), v_uid);

  v_text := 'Taraftar: ' || f.first_name || ' ' || f.last_name || ' · '
    || public._phone_mask(f.phone_raw10) || E'\n'
    || 'Kimlik (çip): ' || v_first || ' ' || v_last || ' · '
    || to_char(p_birth, 'DD.MM.YYYY');

  if v_reason is null then
    select count(*) into v_other_pending from public.fan_link_requests
     where player_id = v_player and result = 'pending' and id <> v_id;
    perform public.telegram_notify(
      public._fan_admin_ids(),
      '🔗 Futbolcu profili bağlama talebi' || E'\n' || v_text || E'\n'
        || 'Profil: ' || coalesce(v_p.name, '') || ' ' || coalesce(v_p.surname, '')
        || ' · ' || coalesce(to_char(v_p.birth_date, 'DD.MM.YYYY'), '-') || E'\n'
        || public._player_team_line(v_player) || E'\n'
        || 'Eşleşme: ' || case v_by
             when 'tc' then 'bu kimlikle onaylı profil'
             when 'tc_pending' then 'Lisans Yönetimi''ndeki TC'
             else 'ad soyad + doğum tarihi' end
        || case when coalesce(v_p.phone, '') <> '' and v_p.phone <> f.phone_raw10
             then E'\n⚠️ Profilde farklı numara var: ' || public._phone_mask(v_p.phone)
                  || ' (onaylarsan taraftarın numarası yazılır)'
             else '' end
        || case when v_other_pending > 0
             then E'\n⚠️ Bu profil için başka bekleyen talep de var.'
             else '' end,
      jsonb_build_array(jsonb_build_array(
        jsonb_build_object('text', '✅ Bağla', 'callback_data', 'fanl_ok:' || v_id),
        jsonb_build_object('text', '❌ Reddet', 'callback_data', 'fanl_no:' || v_id)
      ))
    );
    return 'pending';
  end if;

  perform public.telegram_notify(
    public._fan_admin_ids(),
    'ℹ️ Futbolcu profili bağlanamadı' || E'\n' || v_text || E'\n'
      || 'Sebep: ' || case v_reason
           when 'not_found' then 'eşleşen profil yok'
           when 'ambiguous' then 'birden fazla profil tutuyor'
           when 'profile_has_account' then 'profilin zaten hesabı var'
           when 'profile_other_id' then 'profil başka bir kimlikle onaylı'
           when 'id_on_other_profile' then 'bu kimlik başka bir profile onaylı'
           when 'phone_taken' then 'taraftarın numarası başka bir profilde'
           else v_reason end
      || case when v_player is not null
           then E'\nProfil: ' || coalesce(v_p.name, '') || ' ' || coalesce(v_p.surname, '')
                || ' · ' || public._player_team_line(v_player)
           else '' end
  );
  return v_reason;
end;
$$;

revoke all on function public.fan_link_request(text, text, date, text) from public;
grant execute on function public.fan_link_request(text, text, date, text) to authenticated;

-- ------------------------------------------------------------ admin kararı

create or replace function public.fan_link_decide(p_id uuid, p_approve boolean)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_admin uuid := auth.uid();
  r public.fan_link_requests%rowtype;
  f public.fan_members%rowtype;
  p public.players%rowtype;
  v_first text;
  v_last text;
  v_birth date;
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.';
  end if;
  select * into r from public.fan_link_requests where id = p_id for update;
  if not found then
    raise exception 'Talep bulunamadı.';
  end if;
  if r.result <> 'pending' then
    raise exception 'Bu talep zaten sonuçlanmış.';
  end if;

  if not p_approve then
    update public.fan_link_requests
       set result = 'rejected', decided_by = v_admin, decided_at = now()
     where id = p_id;
    perform public.push_send(
      array[r.fan_user_id],
      'Futbolcu profili',
      'Profil bağlama talebin onaylanmadı. Takım sorumluna başvurabilirsin.',
      '/', 'fanlink-' || p_id, true);
    return 'rejected';
  end if;

  -- Onay: talepten bu yana değişen bir şey var mı, hepsi yeniden denetlenir.
  select * into f from public.fan_members where user_id = r.fan_user_id for update;
  if not found then
    raise exception 'Taraftar hesabı artık yok.';
  end if;
  if exists (select 1 from public.players where auth_uid = r.fan_user_id) then
    raise exception 'Bu hesap zaten bir futbolcu profiline bağlı.';
  end if;
  select * into p from public.players where id = r.player_id for update;
  if not found then
    raise exception 'Futbolcu profili artık yok.';
  end if;
  if p.auth_uid is not null then
    raise exception 'Profilin bu arada başka bir hesabı olmuş; bağlanamaz.';
  end if;
  if exists (select 1 from public.player_verifications v
              where v.player_id = p.id and v.tc_hash <> r.tc_hash) then
    raise exception 'Profil başka bir kimlikle onaylı; bağlanamaz.';
  end if;
  if exists (select 1 from public.player_verifications v
              where v.tc_hash = r.tc_hash and v.player_id <> p.id) then
    raise exception 'Bu kimlik başka bir profile onaylı; bağlanamaz.';
  end if;
  if exists (select 1 from public.players o
              where o.phone = f.phone_raw10 and o.id <> p.id) then
    raise exception 'Taraftarın numarası başka bir profilde; bağlanamaz.';
  end if;

  -- Ad, soyad, doğum tarihi çipteki bilgiyle (Kayıt Ol ile aynı kural).
  v_first := case when public._id_fold(p.name) = public._id_fold(r.first_name)
                  then p.name else r.first_name end;
  v_last := case when public._id_fold(p.surname) = public._id_fold(r.last_name)
                 then p.surname else r.last_name end;
  v_birth := r.birth_date;
  if exists (select 1 from public.players o
              where o.id <> p.id
                and public.norm_person_name(o.name::text) = public.norm_person_name(v_first)
                and public.norm_person_name(o.surname) = public.norm_person_name(v_last)
                and o.birth_date = v_birth) then
    v_first := p.name;
    v_last := p.surname;
    v_birth := p.birth_date;
  end if;

  update public.players
     set phone = f.phone_raw10,
         name = v_first,
         surname = v_last,
         birth_date = v_birth,
         auth_uid = r.fan_user_id
   where id = p.id;

  insert into public.player_verifications (player_id, tc_hash, method, verified_by)
  values (p.id, r.tc_hash, 'nfc', r.fan_user_id)
  on conflict (player_id) do update
     set method = excluded.method, verified_at = now(), verified_by = excluded.verified_by
   where public.player_verifications.method = 'ibraz';

  insert into public.identity_events (player_id, action, user_id)
  values (p.id, 'fan_link: ' || r.fan_user_id, v_admin);

  update public.app_users set role = 'player'
   where auth_uid = r.fan_user_id::text and role = 'fan';
  update public.fan_members
     set linked_player_id = p.id, linked_at = now()
   where user_id = r.fan_user_id;
  update public.fan_player_matches
     set status = 'linked', decided_by = v_admin, decided_at = now()
   where fan_user_id = r.fan_user_id and status = 'open';

  update public.fan_link_requests
     set result = 'approved', decided_by = v_admin, decided_at = now()
   where id = p_id;
  -- Aynı profil için başka bekleyen talepler düşer.
  update public.fan_link_requests
     set result = 'rejected', reason = 'other_approved',
         decided_by = v_admin, decided_at = now()
   where player_id = p.id and result = 'pending' and id <> p_id;

  perform public.push_send(
    array[r.fan_user_id],
    'Futbolcu profilin bağlandı',
    'Hesabın artık ' || v_first || ' ' || v_last || ' futbolcu profiline bağlı. '
      || 'Uygulamayı yeniden açınca profilin görünür.',
    '/', 'fanlink-' || p_id, true);
  return 'approved';
end;
$$;

revoke all on function public.fan_link_decide(uuid, boolean) from public;
grant execute on function public.fan_link_decide(uuid, boolean) to authenticated;

create or replace function public.fan_match_dismiss(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.';
  end if;
  update public.fan_player_matches
     set status = 'dismissed', decided_by = auth.uid(), decided_at = now()
   where id = p_id and status = 'open';
  if not found then
    raise exception 'Bu eşleşme zaten kapanmış.';
  end if;
end;
$$;

revoke all on function public.fan_match_dismiss(uuid) from public;
grant execute on function public.fan_match_dismiss(uuid) to authenticated;

-- Admin listesi: bağlama talepleri (bekleyenler önce, son 60) ve açık
-- olası çift kayıtlar.
create or replace function public.admin_fan_links()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.';
  end if;
  return jsonb_build_object(
    'requests', coalesce((
      select jsonb_agg(x order by (x->>'result') <> 'pending', x->>'created_at' desc)
        from (
          select jsonb_build_object(
                   'id', r.id, 'result', r.result, 'reason', r.reason,
                   'created_at', r.created_at, 'decided_at', r.decided_at,
                   'matched_by', r.matched_by,
                   'chip_name', r.first_name || ' ' || r.last_name,
                   'chip_birth', r.birth_date,
                   'fan_name', f.first_name || ' ' || f.last_name,
                   'fan_phone', f.phone_raw10,
                   'profile_phone', r.profile_phone,
                   'player_id', r.player_id,
                   'player_name', nullif(btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
                   'player_birth', p.birth_date,
                   'team', case when r.player_id is not null
                             then public._player_team_line(r.player_id) end,
                   'other_pending', (select count(*) from public.fan_link_requests o
                                      where o.player_id = r.player_id and o.result = 'pending'
                                        and o.id <> r.id)
                 ) as x
            from public.fan_link_requests r
            left join public.fan_members f on f.user_id = r.fan_user_id
            left join public.players p on p.id = r.player_id
           order by (r.result <> 'pending'), r.created_at desc
           limit 60
        ) q), '[]'::jsonb),
    'matches', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', m.id, 'answer', m.answer, 'source', m.source,
               'created_at', m.created_at,
               'fan_name', f.first_name || ' ' || f.last_name,
               'fan_phone', f.phone_raw10,
               'player_name', btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
               'player_birth', p.birth_date,
               'team', public._player_team_line(m.player_id))
             order by m.created_at desc)
        from public.fan_player_matches m
        join public.fan_members f on f.user_id = m.fan_user_id
        join public.players p on p.id = m.player_id
       where m.status = 'open'), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.admin_fan_links() from public;
grant execute on function public.admin_fan_links() to authenticated;

-- Supabase yeni fonksiyonlara varsayılan olarak anon yetkisi verir:
-- giriş gerektirenlerden açıkça geri alınır.
revoke execute on function public.fan_link_status() from anon;
revoke execute on function public.fan_link_request(text, text, date, text) from anon;
revoke execute on function public.fan_link_decide(uuid, boolean) from anon;
revoke execute on function public.fan_match_dismiss(uuid) from anon;
revoke execute on function public.admin_fan_links() from anon;
revoke all on function public._phone_mask(text) from public, anon, authenticated;

-- Yardımcılar dışarıya kapalı.
revoke all on function public._fan_link_open_for(text) from public, anon, authenticated;
revoke all on function public._fan_name_candidates(text, text) from public, anon, authenticated;
revoke all on function public._player_team_line(uuid) from public, anon, authenticated;
revoke all on function public._fan_admin_ids() from public, anon, authenticated;
revoke all on function public._fan_record_matches(uuid, text, text, text, text) from public, anon, authenticated;

-- ------------------------------------------------------------- Telegram

create or replace function public.telegram_act(p_chat_id bigint, p_action text, p_id uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_user uuid;
  v_status text;
  v_grant jsonb;
  r public.profile_change_requests%rowtype;
  s public.player_merge_suggestions%rowtype;
begin
  select user_id into v_user from public.telegram_links where chat_id = p_chat_id;
  if v_user is null then
    raise exception 'Bu Telegram hesabı bir kullanıcıya bağlı değil.';
  end if;
  perform set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_user, 'role', 'authenticated')::text,
    true
  );

  if p_action in ('acc_ok', 'acc_no') then
    if not public.is_admin() then
      raise exception 'Bu talebi inceleme yetkiniz yok.';
    end if;
    select status into v_status from public.account_requests where id = p_id for update;
    if v_status is null then
      raise exception 'Talep bulunamadı.';
    end if;
    if v_status <> 'pending' then
      raise exception 'Talep zaten sonuçlanmış.';
    end if;
    if p_action = 'acc_ok' then
      v_grant := public.approve_account_request(p_id);
      return v_grant || jsonb_build_object('status', 'approved');
    end if;
    update public.account_requests
    set status = 'rejected', reviewed_by = v_user, reviewed_at = now()
    where id = p_id;
    return jsonb_build_object('status', 'rejected');
  end if;

  if p_action in ('prof_ok', 'prof_no') then
    perform public.review_profile_change(p_id, p_action = 'prof_ok', null);
    select * into r from public.profile_change_requests where id = p_id;
    return jsonb_build_object(
      'status', r.status,
      'delete_photo', case
        when r.status = 'rejected' then r.changes ->> 'photo_url'
        when r.status = 'approved' and r.changes ? 'photo_url'
             and (r.previous ->> 'photo_url') like '%/media/profile_requests/%'
          then r.previous ->> 'photo_url'
      end
    );
  end if;

  -- Kadroda okutulan kimlik profille tam tutmadı: onayla / reddet.
  if p_action in ('idv_ok', 'idv_no') then
    perform public.review_identity_request(p_id, p_action = 'idv_ok');
    return jsonb_build_object(
      'status', case when p_action = 'idv_ok' then 'approved' else 'rejected' end);
  end if;

  -- Geçici kod iletildi: hatırlatma durur (mesaja "✅ Onaylandı" eklenir).
  if p_action = 'otp_ack' then
    if not public.is_admin() then
      raise exception 'Yetkiniz yok.';
    end if;
    update public.otp_telegram_reminders
       set done_at = coalesce(done_at, now()), code = null
     where otp_id = p_id;
    return jsonb_build_object('status', 'approved');
  end if;

  -- Olası çift kayıt: birleştir / ayrı kişi.
  if p_action in ('dup_ok', 'dup_no') then
    if not public.is_admin() then
      raise exception 'Yetkiniz yok.';
    end if;
    select * into s from public.player_merge_suggestions where id = p_id for update;
    if s.id is null then
      raise exception 'Öneri bulunamadı.';
    end if;
    if s.status <> 'pending' then
      raise exception 'Bu öneri zaten sonuçlanmış.';
    end if;
    if p_action = 'dup_ok' then
      perform public.merge_players(s.keep_id, s.drop_id);
    end if;
    update public.player_merge_suggestions
       set status = case when p_action = 'dup_ok' then 'merged' else 'rejected' end,
           decided_by = v_user, decided_at = now()
     where id = p_id;
    return jsonb_build_object(
      'status', case when p_action = 'dup_ok' then 'approved' else 'rejected' end);
  end if;

  -- Taraftar → futbolcu profili bağlama talebi: bağla / reddet.
  if p_action in ('fanl_ok', 'fanl_no') then
    return jsonb_build_object(
      'status', public.fan_link_decide(p_id, p_action = 'fanl_ok'));
  end if;

  -- Taraftar ↔ futbolcu olası çift kayıt: farklı kişi.
  if p_action = 'fanm_no' then
    perform public.fan_match_dismiss(p_id);
    return jsonb_build_object('status', 'rejected');
  end if;

  raise exception 'Bilinmeyen işlem.';
end;
$function$;

-- ------------------------------------------------------- mevcut kayıtlar

insert into public.fan_player_matches (fan_user_id, player_id, answer, source)
select f.user_id, c, null, 'backfill'
  from public.fan_members f
  cross join lateral public._fan_name_candidates(f.first_name, f.last_name) c
 where not exists (select 1 from public.players p where p.auth_uid = f.user_id)
on conflict (fan_user_id, player_id) do nothing;
