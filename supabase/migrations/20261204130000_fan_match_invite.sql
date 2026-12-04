-- Not 40: Taraftar Eşleşmeleri'nden bildirimle profile yönlendirme.
--
-- * fan_player_matches: invited_at / invited_by / invite_count, fan_reply
--   ('yes' | 'no') + fan_reply_at.
-- * fan_match_invite(id, send): admin önizler (send=false) ya da gönderir.
--   Başlık "<Takım>'da oynuyor musun?"; push_players_only bu bildirimi
--   engellemez (p_force). Etiket fanmatch-<id>: yeni sürümde kart açılır.
-- * fan_match_invite_info(id) / fan_match_reply(id, yes): taraftarın kendisi.
--   Hayır → eşleşme kapanır (farklı kişi). Evet → kimlik okutma (mevcut
--   fan_link_request: çip + ad/soyad/doğum tarihi ya da TC eşleşmesi) ve
--   admin onayı. Davet edilen kişi, fan_link_enabled kapalı olsa da talep
--   açabilir (_fan_invited).
-- Geri alma: supabase/manual/rollback_20261204130000_fan_match_invite.sql

begin;

CREATE OR REPLACE FUNCTION public.tr_ek(p_name text, p_kind text)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  raw text := regexp_replace(btrim(coalesce(p_name, '')), '^.*\s', '');
  w text;
  s text;
  n bigint;
  last_v text;
  back boolean;
  ends_v boolean;
  hard boolean;
  letters constant jsonb := '{"a":"a","b":"be","c":"ce","ç":"çe","d":"de",
    "e":"e","f":"fe","g":"ge","ğ":"ge","h":"he","ı":"ı","i":"i","j":"je",
    "k":"ka","l":"le","m":"me","n":"ne","o":"o","ö":"ö","p":"pe","q":"kü",
    "r":"re","s":"se","ş":"şe","t":"te","u":"u","ü":"ü","v":"ve","w":"ve",
    "x":"iks","y":"ye","z":"ze"}';
  ones constant text[] := array['bir','iki','üç','dört','beş','altı','yedi','sekiz','dokuz'];
  tens constant text[] := array['on','yirmi','otuz','kırk','elli','altmış','yetmiş','seksen','doksan'];
begin
  raw := regexp_replace(raw, '[^[:alnum:]çğıöşüÇĞİÖŞÜ]+$', '');
  if raw = '' then
    return '';
  end if;
  w := lower(translate(raw, 'İIÇŞĞÜÖ', 'iıçşğüö'));
  if raw ~ '[0-9]+$' then
    -- Sonu sayı: okunuşuna göre (1907 → yedi, U15 → beş, 2010 → on).
    n := substring(raw from '([0-9]+)$')::bigint;
    s := case
      when n % 10 <> 0 then ones[(n % 10)::int]
      when n % 100 <> 0 then tens[((n % 100) / 10)::int]
      when n % 1000 <> 0 then 'yüz'
      else 'bin' end;
  elsif raw = upper(raw) and raw !~ '[0-9]' and char_length(raw) <= 5 then
    -- Kısaltma harf harf okunur: FK → "ka", GOP → "pe".
    s := coalesce(letters ->> right(w, 1), w);
  elsif w ~ '[^aeıioöuü]y$' then
    -- City, Derby: sondaki y "i" okunur.
    s := left(w, -1) || 'i';
  else
    s := w;
  end if;
  last_v := substring(s from '([aeıioöuü])[^aeıioöuü]*$');
  back := coalesce(last_v, 'e') in ('a', 'ı', 'o', 'u');
  ends_v := right(s, 1) in ('a', 'e', 'ı', 'i', 'o', 'ö', 'u', 'ü');
  hard := right(s, 1) in ('f', 's', 't', 'k', 'ç', 'ş', 'h', 'p');
  if p_kind = 'de' then
    -- Bulunma: Masterlar'da, City'de, FK'da, 1907'de.
    return '''' || (case when hard then 't' else 'd' end)
                || (case when back then 'a' else 'e' end);
  end if;
  if p_kind = 'den' then
    return '''' || (case when hard then 't' else 'd' end)
                || (case when back then 'an' else 'en' end);
  end if;
  return '''' || (case when ends_v then 'y' else '' end)
              || (case when back then 'a' else 'e' end);
end;
$function$;

alter table public.fan_player_matches
  add column if not exists invited_at timestamptz,
  add column if not exists invited_by uuid references auth.users (id) on delete set null,
  add column if not exists invite_count integer not null default 0,
  add column if not exists fan_reply text,
  add column if not exists fan_reply_at timestamptz;
alter table public.fan_player_matches drop constraint if exists fan_player_matches_fan_reply_chk;
alter table public.fan_player_matches add constraint fan_player_matches_fan_reply_chk
  check (fan_reply is null or fan_reply in ('yes', 'no'));

-- Davet edilmiş ve açık eşleşmesi olan taraftar.
create or replace function public._fan_invited(p_uid uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select exists (select 1 from public.fan_player_matches m
                  where m.fan_user_id = p_uid and m.status = 'open'
                    and m.invited_at is not null)
$function$;

-- Davet metni: futbolcunun güncel takımı ve turnuvası.
create or replace function public._fan_invite_text(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $function$
  select jsonb_build_object(
    'title', coalesce(t.name || public.tr_ek(t.name, 'de')
                        || ' oynuyor musun?', 'Futbolcu profilin olabilir'),
    'body', coalesce(l.name || public.tr_ek(l.name, 'de') || ' ', '')
      || btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, ''))
      || ' adına bir futbolcu profili var. Senin profilinse kimliğini okut; '
      || 'maç videolarını, gol ve istatistiklerini, afişlerini uygulamada gör.',
    'player_name', btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
    'photo_url', p.photo_url,
    'team_name', t.name, 'team_logo', t.logo_url,
    'league_name', l.name,
    'fan_name', f.first_name || ' ' || f.last_name)
  from public.fan_player_matches m
  join public.players p on p.id = m.player_id
  join public.fan_members f on f.user_id = m.fan_user_id
  left join lateral (
    select s.team_id, se.league_id
      from public.season_team_players s
      join public.seasons se on se.id = s.season_id
     where s.player_id = p.id
     order by s.is_active desc, s.created_at desc nulls last
     limit 1) cur on true
  left join public.teams t on t.id = cur.team_id
  left join public.leagues l on l.id = cur.league_id
 where m.id = p_id
$function$;

create or replace function public.fan_match_invite(p_id uuid, p_send boolean default false)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  m public.fan_player_matches;
  v_text jsonb;
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  select * into m from public.fan_player_matches where id = p_id;
  if m.id is null or m.status <> 'open' then
    raise exception 'Bu eşleşme kapanmış.';
  end if;
  v_text := public._fan_invite_text(p_id);
  if not coalesce(p_send, false) then
    return v_text;
  end if;
  perform public.push_send(
    array[m.fan_user_id], v_text ->> 'title', v_text ->> 'body',
    '/', 'fanmatch-' || p_id, true);
  update public.fan_player_matches
     set invited_at = now(), invited_by = auth.uid(),
         invite_count = invite_count + 1,
         fan_reply = null, fan_reply_at = null
   where id = p_id;
  return v_text;
end;
$function$;

-- Taraftarın kendisi: kartın içeriği (yalnız kendi eşleşmesi).
create or replace function public.fan_match_invite_info(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  m public.fan_player_matches;
begin
  select * into m from public.fan_player_matches where id = p_id;
  if m.id is null or m.fan_user_id is distinct from auth.uid() then
    return null;
  end if;
  return public._fan_invite_text(p_id)
    || jsonb_build_object('status', m.status, 'fan_reply', m.fan_reply,
                          'linked', exists (select 1 from public.players
                                             where auth_uid = auth.uid()));
end;
$function$;

create or replace function public.fan_match_reply(p_id uuid, p_yes boolean)
returns text
language plpgsql
security definer
set search_path to ''
as $function$
declare
  m public.fan_player_matches;
begin
  select * into m from public.fan_player_matches where id = p_id for update;
  if m.id is null or m.fan_user_id is distinct from auth.uid() then
    raise exception 'Bu eşleşme bulunamadı.';
  end if;
  if m.status <> 'open' then
    return 'closed';
  end if;
  if coalesce(p_yes, false) then
    update public.fan_player_matches
       set fan_reply = 'yes', fan_reply_at = now() where id = p_id;
    return 'yes';
  end if;
  update public.fan_player_matches
     set fan_reply = 'no', fan_reply_at = now(), status = 'dismissed',
         decided_by = auth.uid(), decided_at = now()
   where id = p_id;
  return 'no';
end;
$function$;

grant execute on function public.fan_match_invite(uuid, boolean) to authenticated;
grant execute on function public.fan_match_invite_info(uuid) to authenticated;
grant execute on function public.fan_match_reply(uuid, boolean) to authenticated;
revoke all on function public._fan_invite_text(uuid) from public;

CREATE OR REPLACE FUNCTION public.fan_link_request(p_first text, p_last text, p_birth date, p_tc text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  if not (public.is_admin() or public._fan_link_open_for(f.phone_raw10)
          or public._fan_invited(v_uid)) then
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
$function$;

CREATE OR REPLACE FUNCTION public.fan_link_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    'allowed', public.is_admin() or public._fan_link_open_for(f.phone_raw10)
               or public._fan_invited(v_uid),
    'linked', exists (select 1 from public.players where auth_uid = v_uid),
    'pending', coalesce(r.result = 'pending', false),
    'last_result', r.result,
    'last_reason', r.reason
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_fan_links()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
               'team', public._player_team_line(m.player_id),
               'invited_at', m.invited_at, 'invite_count', m.invite_count,
               'fan_reply', m.fan_reply, 'fan_reply_at', m.fan_reply_at)
             order by m.created_at desc)
        from public.fan_player_matches m
        join public.fan_members f on f.user_id = m.fan_user_id
        join public.players p on p.id = m.player_id
       where m.status = 'open'), '[]'::jsonb)
  );
end;
$function$;

commit;
