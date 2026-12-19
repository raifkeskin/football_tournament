-- Taraftar → Futbolcu Ol (2026-12-19).
--
-- Taraftar hesabı kimlik çipini okutarak futbolcu olur; yeniden kayıt yok.
--  * Eşleşen profil yoksa: çipteki bilgilerle onaylı (nfc) profil açılır,
--    hesap bu profile bağlanır, rol fan → player.
--  * Eşleşen profil hesabı olmayan, onaysız ve ibrazsız bir profilse
--    (telefonu boş ya da taraftarın numarası): onay beklemeden bağlanır.
--  * Diğer eşleşmeler (ör. ibrazla onaylı profil, profilde başka numara):
--    bağlama talebi açılır; profilin turnuvalarından herhangi birinin
--    sahibi (ya da admin) Yönetim Paneli'nden onaylar.
--  * Kayıt Ol → Futbolcu'da numarada taraftar hesabı varsa (yeni sürüm,
--    p_kind = 'player_fan'): kod doğrulanınca aynı hesap çevrilir, şifre
--    yenilenir (register_player_v2).
-- Eski sürümler: fan_link_request / register_player / register_otp_send
-- 'player' davranışı değişmez.

alter table public.fan_link_requests
  drop constraint if exists fan_link_requests_matched_by_check;
alter table public.fan_link_requests
  add constraint fan_link_requests_matched_by_check
  check (matched_by = any (array['tc', 'tc_pending', 'phone', 'name_birth']));

-- Bağlama talebini kim onaylar: admin ya da profilin aktif kadrosunda olduğu
-- turnuvalardan birinin sahibi; profil hiçbir kadroda değilse herhangi bir
-- turnuva sahibi.
create or replace function public._fan_link_can_decide(p_player uuid)
returns boolean
language sql
stable security definer
set search_path to ''
as $$
  select auth.uid() is not null and (
    public.is_admin()
    or exists (
      select 1 from public.season_team_players stp
        join public.seasons s on s.id = stp.season_id
       where stp.player_id = p_player and coalesce(stp.is_active, true)
         and public.owns_league(s.league_id))
    or (not exists (select 1 from public.season_team_players x
                     where x.player_id = p_player and coalesce(x.is_active, true))
        and exists (select 1 from public.leagues l where public.owns_league(l.id)))
  )
$$;
revoke all on function public._fan_link_can_decide(uuid) from public, anon;

-- Ortak çekirdek: taraftar hesabı (p_uid) → futbolcu.
-- Dönüş: created | linked | pending | already_linked | not_fan | too_many |
--        invalid_tc | invalid_data | ambiguous | profile_has_account |
--        profile_other_id | id_on_other_profile | phone_taken | already_pending
create or replace function public._fan_become_player(
  p_uid uuid, p_first text, p_last text, p_birth date, p_tc text,
  p_main text default null, p_sub text default null, p_foot text default null,
  p_height integer default null, p_weight integer default null)
returns text
language plpgsql
security definer
set search_path to ''
as $function$
declare
  f public.fan_members%rowtype;
  v_first text := coalesce(public.tr_name_fix(p_first), '');
  v_last text := coalesce(public.tr_name_fix(p_last), '');
  v_hash text;
  v_player uuid;
  v_by text;
  v_count int;
  v_reason text;
  v_p public.players%rowtype;
  v_auto boolean := false;
  v_id uuid;
  v_text text;
  v_new_first text;
  v_new_last text;
  v_new_birth date;
begin
  select * into f from public.fan_members where user_id = p_uid for update;
  if not found then
    return 'not_fan';
  end if;
  if exists (select 1 from public.players where auth_uid = p_uid) then
    return 'already_linked';
  end if;
  if not public.tc_valid(p_tc) then
    return 'invalid_tc';
  end if;
  if length(v_first) < 2 or length(v_last) < 2
     or p_birth is null or p_birth < date '1940-01-01'
     or p_birth > (current_date - interval '10 years')::date
     or (p_main is not null and p_main not in ('Kaleci', 'Defans', 'Orta Saha', 'Forvet'))
     or (p_foot is not null and p_foot not in ('Sağ', 'Sol', 'Her İkisi'))
     or (p_height is not null and p_height not between 120 and 230)
     or (p_weight is not null and p_weight not between 35 and 200) then
    return 'invalid_data';
  end if;
  if exists (select 1 from public.fan_link_requests
              where fan_user_id = p_uid and result = 'pending') then
    return 'already_pending';
  end if;
  if (select count(*) from public.identity_events
       where user_id = p_uid and action like 'fan_become%'
         and created_at > now() - interval '24 hours') >= 5 then
    return 'too_many';
  end if;

  v_hash := public._identity_hash(p_tc);

  -- Eşleşme sırası Kayıt Ol → Futbolcu ile aynı: TC onayı, TC bekleyen,
  -- taraftarın numarası, ad + soyad + doğum tarihi.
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
    select p.id into v_player from public.players p
     where p.phone = f.phone_raw10 and p.auth_uid is null
       and not exists (select 1 from public.player_verifications v
                        where v.player_id = p.id);
    if v_player is not null then
      v_by := 'phone';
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
    end if;
  end if;

  if v_player is not null then
    select p.* into v_p from public.players p where p.id = v_player for update;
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
    -- Onaysız bağlama: hesabı yok, onay/ibraz kaydı yok, profildeki numara
    -- boş ya da taraftarınki, başka bir TC beklemiyor.
    v_auto := v_reason is null
      and not exists (select 1 from public.player_verifications v
                       where v.player_id = v_player)
      and coalesce(v_p.phone, '') in ('', f.phone_raw10)
      and not exists (select 1 from public.player_tc_pending d
                       where d.player_id = v_player and d.tc_hash <> v_hash);
  elsif v_reason is null then
    -- Eşleşen profil yok: aynı ad + soyad + doğum tarihinde onaylı başka
    -- bir profil varsa yeni profil açılamaz (players_identity_uq).
    if exists (select 1 from public.players o
                where public.norm_person_name(o.name::text) = public.norm_person_name(v_first)
                  and public.norm_person_name(o.surname) = public.norm_person_name(v_last)
                  and o.birth_date = p_birth) then
      v_reason := 'ambiguous';
    elsif exists (select 1 from public.players o where o.phone = f.phone_raw10) then
      v_reason := 'phone_taken';
    end if;
  end if;

  v_text := 'Taraftar: ' || f.first_name || ' ' || f.last_name || ' · '
    || public._phone_mask(f.phone_raw10) || E'\n'
    || 'Kimlik (çip): ' || v_first || ' ' || v_last || ' · '
    || to_char(p_birth, 'DD.MM.YYYY');

  -- Bağlanamaz: kayıt düşülür, adminlere bilgi gider.
  if v_reason is not null then
    insert into public.fan_link_requests (
      fan_user_id, player_id, result, reason, first_name, last_name,
      birth_date, tc_hash, matched_by
    ) values (
      p_uid, v_player, 'blocked', v_reason, v_first, v_last, p_birth, v_hash, v_by);
    insert into public.identity_events (player_id, action, user_id)
    values (v_player, 'fan_become: ' || v_reason, p_uid);
    perform public.telegram_notify(
      public._fan_admin_ids(),
      'ℹ️ Futbolcu Ol tamamlanamadı' || E'\n' || v_text || E'\n'
        || 'Sebep: ' || case v_reason
             when 'ambiguous' then 'birden fazla profil tutuyor'
             when 'profile_has_account' then 'profilin zaten hesabı var'
             when 'profile_other_id' then 'profil başka bir kimlikle onaylı'
             when 'id_on_other_profile' then 'bu kimlik başka bir profile onaylı'
             when 'phone_taken' then 'taraftarın numarası başka bir profilde'
             else v_reason end
        || case when v_player is not null
             then E'\nProfil: ' || coalesce(v_p.name, '') || ' ' || coalesce(v_p.surname, '')
                  || ' · ' || public._player_team_line(v_player)
             else '' end);
    return v_reason;
  end if;

  -- Onay gerekiyor: talep açılır.
  if v_player is not null and not v_auto then
    insert into public.fan_link_requests (
      fan_user_id, player_id, result, first_name, last_name,
      birth_date, tc_hash, matched_by, profile_phone
    ) values (
      p_uid, v_player, 'pending', v_first, v_last, p_birth, v_hash, v_by,
      case when coalesce(v_p.phone, '') <> '' and v_p.phone <> f.phone_raw10
           then v_p.phone end
    ) returning id into v_id;
    insert into public.identity_events (player_id, action, user_id)
    values (v_player, 'fan_become: pending', p_uid);
    perform public.telegram_notify(
      public._fan_admin_ids(),
      '🔗 Profil bağlama onayı bekliyor' || E'\n' || v_text || E'\n'
        || 'Profil: ' || coalesce(v_p.name, '') || ' ' || coalesce(v_p.surname, '')
        || ' · ' || coalesce(to_char(v_p.birth_date, 'DD.MM.YYYY'), '-') || E'\n'
        || public._player_team_line(v_player)
        || case when coalesce(v_p.phone, '') <> '' and v_p.phone <> f.phone_raw10
             then E'\n⚠️ Profilde farklı numara var: ' || public._phone_mask(v_p.phone)
             else '' end,
      jsonb_build_array(jsonb_build_array(
        jsonb_build_object('text', '✅ Bağla', 'callback_data', 'fanl_ok:' || v_id),
        jsonb_build_object('text', '❌ Reddet', 'callback_data', 'fanl_no:' || v_id))));
    return 'pending';
  end if;

  if v_player is null then
    insert into public.players (
      name, surname, birth_date, phone, main_position, sub_position,
      preferred_foot, height, weight, auth_uid
    ) values (
      v_first, v_last, p_birth, f.phone_raw10, p_main,
      case when p_main = 'Kaleci' then null else p_sub end,
      p_foot, p_height, p_weight, p_uid
    ) returning id into v_player;
  else
    v_new_first := case when public._id_fold(v_p.name) = public._id_fold(v_first)
                        then v_p.name else v_first end;
    v_new_last := case when public._id_fold(v_p.surname) = public._id_fold(v_last)
                       then v_p.surname else v_last end;
    v_new_birth := p_birth;
    if exists (select 1 from public.players o
                where o.id <> v_player
                  and public.norm_person_name(o.name::text) = public.norm_person_name(v_new_first)
                  and public.norm_person_name(o.surname) = public.norm_person_name(v_new_last)
                  and o.birth_date = p_birth) then
      v_new_first := v_p.name;
      v_new_last := v_p.surname;
      v_new_birth := v_p.birth_date;
    end if;
    update public.players
       set phone = f.phone_raw10,
           name = v_new_first,
           surname = v_new_last,
           birth_date = v_new_birth,
           main_position = coalesce(p_main, main_position),
           sub_position = case when p_main = 'Kaleci' then null
                               else coalesce(p_sub, sub_position) end,
           preferred_foot = coalesce(p_foot, preferred_foot),
           height = coalesce(p_height, height),
           weight = coalesce(p_weight, weight),
           auth_uid = p_uid
     where id = v_player;
  end if;

  insert into public.player_verifications (player_id, tc_hash, method, verified_by)
  values (v_player, v_hash, 'nfc', p_uid)
  on conflict (player_id) do update
     set method = excluded.method, verified_at = now(), verified_by = excluded.verified_by
   where public.player_verifications.method = 'ibraz';
  delete from public.player_tc_pending where player_id = v_player and tc_hash = v_hash;

  insert into public.identity_events (player_id, action, user_id)
  values (v_player,
          'fan_become: ' || case when v_by is null then 'created' else 'linked ' || v_by end,
          p_uid);

  update public.app_users set role = 'player'
   where auth_uid = p_uid::text and role = 'fan';
  update public.fan_members
     set linked_player_id = v_player, linked_at = now()
   where user_id = p_uid;
  update public.fan_player_matches
     set status = 'linked', decided_at = now()
   where fan_user_id = p_uid and status = 'open';
  update public.fan_link_requests
     set result = 'rejected', reason = 'other_approved', decided_at = now()
   where player_id = v_player and result = 'pending';

  return case when v_by is null then 'created' else 'linked' end;
end;
$function$;
revoke all on function public._fan_become_player(uuid, text, text, date, text, text, text, text, integer, integer) from public, anon, authenticated;

-- Uygulama içinden (giriş yapmış taraftar).
create or replace function public.fan_become_player(
  p_first text, p_last text, p_birth date, p_tc text,
  p_main text default null, p_sub text default null, p_foot text default null,
  p_height integer default null, p_weight integer default null)
returns text
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if auth.uid() is null
     or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    return 'not_fan';
  end if;
  return public._fan_become_player(auth.uid(), p_first, p_last, p_birth, p_tc,
                                   p_main, p_sub, p_foot, p_height, p_weight);
end;
$function$;
revoke all on function public.fan_become_player(text, text, date, text, text, text, text, integer, integer) from public, anon;
grant execute on function public.fan_become_player(text, text, date, text, text, text, text, integer, integer) to authenticated;

-- Kayıt Ol → Futbolcu: numarada taraftar hesabı varsa yeni sürüm kod
-- isteyebilir (p_kind = 'player_fan'). Diğer her durumda eski davranış.
create or replace function public.register_otp_send(p_phone text, p_kind text, p_name text default null)
returns text
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_uid uuid;
begin
  if not public.self_registration_enabled() then
    return 'disabled';
  end if;
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return 'invalid_phone';
  end if;
  select id into v_uid from auth.users where email = v_raw || '@masterclass.com';
  if v_uid is not null then
    if p_kind is distinct from 'player_fan'
       or not exists (select 1 from public.fan_members where user_id = v_uid)
       or exists (select 1 from public.players where auth_uid = v_uid) then
      return 'has_account';
    end if;
  end if;
  return public._otp_issue(
    v_raw, 'register',
    case when p_kind in ('player', 'player_fan') then 'Futbolcu kaydı'
         else 'Turnuva sorumlusu kaydı' end
      || coalesce(' · ' || nullif(left(coalesce(public.tr_name_fix(p_name), ''), 60), ''), '')
  );
end;
$function$;

-- Kayıt Ol → Futbolcu (yeni sürüm): numarada taraftar hesabı varsa kod
-- doğrulanınca şifre yenilenir ve hesap futbolcuya çevrilir; yoksa
-- register_player. Dönüş: ok | link_pending | register_player kodları.
create or replace function public.register_player_v2(
  p_phone text, p_code text, p_password text, p_first text, p_last text,
  p_birth date, p_tc text, p_main text, p_sub text, p_foot text,
  p_height integer, p_weight integer, p_terms_version text default null)
returns text
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_uid uuid;
  v_res text;
begin
  if not public.self_registration_enabled() then
    return 'disabled';
  end if;
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return 'invalid_phone';
  end if;
  select id into v_uid from auth.users where email = v_raw || '@masterclass.com';
  if v_uid is null then
    return public.register_player(p_phone, p_code, p_password, p_first, p_last,
      p_birth, p_tc, p_main, p_sub, p_foot, p_height, p_weight, false, p_terms_version);
  end if;
  if not exists (select 1 from public.fan_members where user_id = v_uid)
     or exists (select 1 from public.players where auth_uid = v_uid) then
    return 'has_account';
  end if;
  if p_password is null or length(p_password) not between 6 and 10
     or p_password !~ '[^A-Za-z]' then
    return 'weak_password';
  end if;
  if not public.tc_valid(p_tc) then
    return 'invalid_tc';
  end if;
  if coalesce(p_main, '') not in ('Kaleci', 'Defans', 'Orta Saha', 'Forvet') then
    return 'invalid_data';
  end if;

  v_res := public._otp_consume(v_raw, p_code);
  if v_res <> 'ok' then
    return v_res;
  end if;

  v_res := public._fan_become_player(v_uid, p_first, p_last, p_birth, p_tc,
                                     p_main, p_sub, p_foot, p_height, p_weight);
  if v_res not in ('created', 'linked', 'pending', 'already_pending') then
    return v_res;
  end if;
  -- Kod doğrulandı: şifre yenilenir (Şifremi Unuttum ile aynı güvence).
  perform public.set_phone_account_password(v_raw, p_password, false, null);
  if coalesce(p_terms_version, '') <> '' and v_res in ('created', 'linked') then
    insert into public.terms_acceptances (user_id, doc, version)
    values (v_uid, 'player_membership', p_terms_version)
    on conflict do nothing;
  end if;
  return case when v_res in ('created', 'linked') then 'ok' else 'link_pending' end;
end;
$function$;
revoke all on function public.register_player_v2(text, text, text, text, text, date, text, text, text, text, integer, integer, text) from public;
grant execute on function public.register_player_v2(text, text, text, text, text, date, text, text, text, text, integer, integer, text) to anon, authenticated;

-- Yönetim Paneli: kişinin onaylayabileceği bekleyen bağlama talepleri
-- (p_league verilirse profili o turnuvanın kadrosunda olanlar).
create or replace function public.fan_link_pending(p_league uuid default null)
returns jsonb
language plpgsql
stable security definer
set search_path to ''
as $function$
begin
  if auth.uid() is null then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', r.id, 'created_at', r.created_at, 'matched_by', r.matched_by,
             'chip_name', r.first_name || ' ' || r.last_name,
             'chip_birth', r.birth_date,
             'fan_name', f.first_name || ' ' || f.last_name,
             'fan_phone', public._phone_mask(f.phone_raw10),
             'profile_phone', case when r.profile_phone is not null
                                then public._phone_mask(r.profile_phone) end,
             'player_id', r.player_id,
             'player_name', btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
             'player_birth', p.birth_date,
             'verified', exists (select 1 from public.player_verifications v
                                  where v.player_id = r.player_id),
             'team', public._player_team_line(r.player_id))
           order by r.created_at)
      from public.fan_link_requests r
      join public.fan_members f on f.user_id = r.fan_user_id
      join public.players p on p.id = r.player_id
     where r.result = 'pending'
       and public._fan_link_can_decide(r.player_id)
       and (p_league is null or exists (
             select 1 from public.season_team_players stp
               join public.seasons s on s.id = stp.season_id
              where stp.player_id = r.player_id and coalesce(stp.is_active, true)
                and s.league_id = p_league))), '[]'::jsonb);
end;
$function$;
revoke all on function public.fan_link_pending(uuid) from public, anon;
grant execute on function public.fan_link_pending(uuid) to authenticated;

-- Bağlama onayı: admin + profilin turnuva sahipleri.
CREATE OR REPLACE FUNCTION public.fan_link_decide(p_id uuid, p_approve boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_admin uuid := auth.uid();
  r public.fan_link_requests%rowtype;
  f public.fan_members%rowtype;
  p public.players%rowtype;
  v_first text;
  v_last text;
  v_birth date;
begin
  select * into r from public.fan_link_requests where id = p_id for update;
  if not found then
    raise exception 'Talep bulunamadı.';
  end if;
  -- Admin ya da profilin turnuvalarından birinin sahibi (2026-12-19).
  if not (public.is_admin() or public._fan_link_can_decide(r.player_id)) then
    raise exception 'Yetkiniz yok.';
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
$function$;
