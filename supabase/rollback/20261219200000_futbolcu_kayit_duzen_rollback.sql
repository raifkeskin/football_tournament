-- Geri dönüş: 20261219200000_futbolcu_kayit_duzen (eski fonksiyon tanımları + yeni nesneleri kaldır).
begin;
CREATE OR REPLACE FUNCTION public.identity_verify_for(p_player_id uuid, p_season_id uuid, p_team_id uuid, p_first text, p_last text, p_birth date, p_tc text, p_chipless boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_hash text;
  p public.players%rowtype;
  v_other record;
  v_card_name text := trim(coalesce(public.tr_name_fix(p_first), '') || ' '
                           || coalesce(public.tr_name_fix(p_last), ''));
  v_name_ok boolean;
  v_date_ok boolean;
  v_req uuid;
  v_sugg uuid;
  v_league uuid;
  v_team text;
begin
  perform public._identity_guard(p_tc);
  if not (public.is_admin()
          or coalesce((select value = 'true'::jsonb from public.app_settings
                        where key = 'roster_id_scan_enabled'), false)) then
    raise exception 'Kadroda kimlik okutma henüz kullanıma açık değil.';
  end if;
  if not (public.owns_season_team(p_season_id, p_team_id)
          or public.attendance_is_manager(p_season_id, p_team_id)) then
    raise exception 'Bu takımda kimlik okutma yetkiniz yok.';
  end if;
  if not exists (select 1 from public.season_team_players
                  where season_id = p_season_id and team_id = p_team_id
                    and player_id = p_player_id and is_active) then
    raise exception 'Oyuncu bu takımın kadrosunda değil.';
  end if;

  select * into p from public.players where id = p_player_id;
  v_hash := public._identity_hash(p_tc);
  select s.league_id into v_league from public.seasons s where s.id = p_season_id;
  select t.name into v_team from public.teams t where t.id = p_team_id;

  if not p_chipless then
    update public.player_verifications
       set method = 'nfc', verified_at = now(), verified_by = auth.uid()
     where player_id = p_player_id and tc_hash = v_hash and method = 'ibraz';
    if found then
      insert into public.identity_events (player_id, action, user_id)
      values (p_player_id, 'upgrade_chip', auth.uid());
      return jsonb_build_object('result', 'ok', 'already', false,
                                'name', trim(p.name || ' ' || p.surname));
    end if;
  end if;
  if exists (select 1 from public.player_verifications
              where player_id = p_player_id and tc_hash = v_hash) then
    return jsonb_build_object('result', 'ok', 'already', true,
                              'name', trim(p.name || ' ' || p.surname));
  end if;
  if exists (select 1 from public.player_verifications
              where player_id = p_player_id) then
    raise exception 'Bu profil başka bir kimlikle onaylı. Önce onayın kaldırılması gerekir.';
  end if;

  -- Kimlik başka profile onaylı: çift kayıt olabilir.
  select v.player_id, pl.name, pl.surname,
         (select string_agg(distinct t.name, ', ')
            from public.season_team_players s
            join public.teams t on t.id = s.team_id
           where s.player_id = v.player_id and s.is_active) as teams
    into v_other
    from public.player_verifications v
    join public.players pl on pl.id = v.player_id
   where v.tc_hash = v_hash;
  if found then
    insert into public.identity_events (player_id, action, user_id)
    values (p_player_id, 'target_dup', auth.uid());
    insert into public.player_merge_suggestions (keep_id, drop_id)
    values (v_other.player_id, p_player_id)
    on conflict (keep_id, drop_id) do nothing
    returning id into v_sugg;
    if v_sugg is not null then
      perform public.telegram_notify(
        array(select user_id from public.admins where user_id is not null),
        '👥 Olası çift kayıt (kadroda kimlik okutuldu)'
          || E'\nOkutulan: ' || p.name || ' ' || p.surname
          || ' · ' || coalesce(to_char(p.birth_date, 'DD.MM.YYYY'), '?')
          || coalesce(' · ' || v_team, '')
          || E'\nKimliğin onaylı olduğu: ' || v_other.name || ' ' || v_other.surname
          || coalesce(' · ' || v_other.teams, '')
          || E'\nBirleştirilirse onaylı profil kalır; okutulan profilin kadro ve maç kayıtları ona taşınır.',
        jsonb_build_array(jsonb_build_array(
          jsonb_build_object('text', '✅ Birleştir', 'callback_data', 'dup_ok:' || v_sugg),
          jsonb_build_object('text', '❌ Ayrı kişi', 'callback_data', 'dup_no:' || v_sugg)
        ))
      );
    end if;
    return jsonb_build_object(
      'result', 'dup',
      'other_name', trim(v_other.name || ' ' || v_other.surname),
      'other_teams', coalesce(v_other.teams, ''));
  end if;

  -- Soyad farklıysa kart bu kişiye ait değil.
  if not public._id_words_match(p.surname, p_last) then
    insert into public.identity_events (player_id, action, user_id)
    values (p_player_id, 'target_mismatch', auth.uid());
    return jsonb_build_object(
      'result', 'mismatch',
      'card_name', v_card_name,
      'card_year', extract(year from p_birth)::int);
  end if;

  v_name_ok := public._id_words_match(p.name, p_first);
  -- Profilde yalnız yıl varsa (01.01) ya da tarih yoksa aynı yıl yeterli.
  v_date_ok := p.birth_date = p_birth
    or p.birth_date is null
    or (extract(month from p.birth_date) = 1 and extract(day from p.birth_date) = 1
        and extract(year from p.birth_date) = extract(year from p_birth));

  if v_name_ok and v_date_ok then
    if p.birth_date is distinct from p_birth then
      update public.players set birth_date = p_birth where id = p_player_id;
      insert into public.identity_events (player_id, action, user_id)
      values (p_player_id, 'correct: birth ' || coalesce(p.birth_date::text, '-'), auth.uid());
    end if;
    insert into public.player_verifications (player_id, tc_hash, method, verified_by)
  values (p_player_id, v_hash, case when p_chipless then 'ibraz' else 'nfc' end, auth.uid());
    insert into public.identity_events (player_id, action, user_id)
    values (p_player_id, case when p_chipless then 'verify_mrz' else 'verify' end, auth.uid());
    update public.identity_verify_requests
       set status = 'replaced', tc_hash = null
     where player_id = p_player_id and status = 'pending';
    return jsonb_build_object('result', 'ok',
                              'name', trim(p.name || ' ' || p.surname));
  end if;

  -- Soyad tutuyor, ad ya da tarih farklı: onaya gider.
  update public.identity_verify_requests
     set status = 'replaced', tc_hash = null
   where player_id = p_player_id and status = 'pending';
  insert into public.identity_verify_requests (
    player_id, season_id, team_id, card_first, card_last, card_birth, tc_hash
  ) values (
    p_player_id, p_season_id, p_team_id,
    coalesce(public.tr_name_fix(p_first), ''),
    coalesce(public.tr_name_fix(p_last), ''),
    p_birth, v_hash
  ) returning id into v_req;
  insert into public.identity_events (player_id, action, user_id)
  values (p_player_id, 'target_pending', auth.uid());

  perform public.telegram_notify(
    array(
      select user_id from public.admins where user_id is not null
      union
      select o.user_id from public.league_owners o where o.league_id = v_league
    ),
    '🪪 Kimlik onayı bekliyor' || coalesce(E'\n' || v_team, '')
      || E'\nProfil: ' || p.name || ' ' || p.surname
      || ' · ' || coalesce(to_char(p.birth_date, 'DD.MM.YYYY'), '?')
      || E'\nKart: ' || v_card_name || ' · ' || to_char(p_birth, 'DD.MM.YYYY')
      || E'\nSoyad tutuyor, '
      || case when not v_name_ok and not v_date_ok then 'ad ve doğum tarihi'
              when not v_name_ok then 'ad' else 'doğum tarihi' end
      || ' farklı. Onaylanırsa profil karttaki bilgilerle düzelir ve mavi tik alır.',
    jsonb_build_array(jsonb_build_array(
      jsonb_build_object('text', '✅ Onayla', 'callback_data', 'idv_ok:' || v_req),
      jsonb_build_object('text', '❌ Reddet', 'callback_data', 'idv_no:' || v_req)
    ))
  );

  return jsonb_build_object(
    'result', 'pending',
    'name_ok', v_name_ok,
    'date_ok', v_date_ok,
    'profile_first', p.name,
    'profile_birth', p.birth_date,
    'card_first', coalesce(public.tr_name_fix(p_first), ''),
    'card_birth', p_birth);
end;
$function$

;

CREATE OR REPLACE FUNCTION public.identity_set_phone(p_player_id uuid, p_phone text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_raw text := public.phone_raw10(p_phone);
  p record;
begin
  if auth.uid() is null
     or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    return 'forbidden';
  end if;
  if not public.identity_allowed() then
    return 'disabled';
  end if;
  if not (public.owns_player(p_player_id) or public.manages_player(p_player_id)) then
    return 'forbidden';
  end if;

  select * into p from public.players where id = p_player_id for update;
  if not found then
    return 'not_found';
  end if;
  if not exists (select 1 from public.player_verifications
                  where player_id = p_player_id) then
    return 'not_verified';
  end if;
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return 'invalid_phone';
  end if;
  if public.phone_raw10(p.phone) = v_raw then
    return 'same_phone';
  end if;
  -- Hesabı açılmış numara yalnızca kimlikle değişir.
  if p.auth_uid is not null then
    return 'confirmed';
  end if;
  if exists (select 1 from public.players x
              where public.phone_raw10(x.phone) = v_raw and x.id <> p_player_id)
     or exists (select 1 from auth.users u
                 where u.email = v_raw || '@masterclass.com'
                    or public.phone_raw10(u.phone) = v_raw) then
    return 'phone_taken';
  end if;

  update public.players set phone = v_raw where id = p_player_id;
  insert into public.identity_events (player_id, action, user_id)
  values (p_player_id, 'set_phone', auth.uid());
  return 'ok';
end;
$function$

;

CREATE OR REPLACE FUNCTION public.team_set_player_phone(p_season_id uuid, p_team_id uuid, p_player_id uuid, p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_old text;
  v_auth uuid;
  v_new_auth uuid;
begin
  if not public.team_adoption_allowed(p_season_id, p_team_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if not exists (
    select 1 from public.season_team_players stp
     where stp.season_id = p_season_id
       and stp.team_id = p_team_id
       and stp.player_id = p_player_id
       and stp.is_active
  ) then
    return jsonb_build_object('ok', false, 'error', 'not_in_roster');
  end if;

  select p.phone, p.auth_uid into v_old, v_auth
    from public.players p where p.id = p_player_id
     for update;
  if v_auth is not null then
    return jsonb_build_object('ok', false, 'error', 'registered');
  end if;
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid');
  end if;
  if public.phone_raw10(v_old) = v_raw then
    return jsonb_build_object('ok', true, 'linked', false, 'unchanged', true);
  end if;
  if exists (
    select 1 from public.players p
     where p.id <> p_player_id
       and public.phone_raw10(p.phone) = v_raw
  ) then
    return jsonb_build_object('ok', false, 'error', 'phone_taken');
  end if;

  update public.players
     set phone = v_raw
   where id = p_player_id
  returning auth_uid into v_new_auth;

  insert into public.player_phone_log
    (player_id, season_id, team_id, old_phone, new_phone, linked, actor)
  values
    (p_player_id, p_season_id, p_team_id, v_old, v_raw,
     v_new_auth is not null, auth.uid());

  return jsonb_build_object('ok', true, 'linked', v_new_auth is not null);
end;
$function$

;

CREATE OR REPLACE FUNCTION public.identity_add_to_season_roster(p_season_id uuid, p_team_id uuid, p_first text, p_last text, p_birth date, p_tc text, p_player_id uuid DEFAULT NULL::uuid, p_jersey smallint DEFAULT NULL::smallint, p_display text DEFAULT NULL::text, p_chipless boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_staff boolean;
  v_hash text;
  v_player uuid := p_player_id;
  v_first text := coalesce(public.tr_name_fix(p_first), '');
  v_last text := coalesce(public.tr_name_fix(p_last), '');
  v_disp text[];
  v_cur public.season_team_players;
  v_name text;
begin
  perform public._identity_guard(p_tc);
  if not exists (select 1 from public.season_teams
                  where season_id = p_season_id and team_id = p_team_id) then
    raise exception 'Takım bu turnuvada değil.';
  end if;
  v_staff := public.owns_season_team(p_season_id, p_team_id);
  if not v_staff and not public.attendance_is_manager(p_season_id, p_team_id) then
    raise exception 'Bu takıma oyuncu ekleme yetkiniz yok.';
  end if;
  v_hash := public._identity_hash(p_tc);

  if v_player is not null then
    -- Seçilen mevcut profil kimlikle onaylanır (kurallar identity_verify'da).
    perform public.identity_verify(v_player, p_first, p_last, p_birth, p_tc);
  else
    select player_id into v_player
      from public.player_verifications where tc_hash = v_hash;
    if v_player is null then
      -- Çip adı Türkçe harf taşımaz; kağıttaki yazım aynı harflerse o kullanılır.
      v_disp := regexp_split_to_array(trim(coalesce(p_display, '')), '\s+');
      if array_length(v_disp, 1) >= 2
         and public._id_fold(array_to_string(v_disp[1:array_length(v_disp, 1) - 1], ' '))
             = public._id_fold(trim(p_first))
         and public._id_fold(v_disp[array_length(v_disp, 1)]) = public._id_fold(trim(p_last)) then
        v_first := array_to_string(v_disp[1:array_length(v_disp, 1) - 1], ' ');
        v_last := v_disp[array_length(v_disp, 1)];
      end if;
      insert into public.players (name, surname, birth_date)
      values (v_first, v_last, p_birth)
      returning id into v_player;
      insert into public.player_verifications (player_id, tc_hash, method, verified_by)
  values (v_player, v_hash, case when p_chipless then 'ibraz' else 'nfc' end, auth.uid());
      insert into public.identity_events (player_id, action, user_id)
      values (v_player, 'create', auth.uid()), (v_player, 'verify', auth.uid());
    end if;
  end if;

  select trim(coalesce(name, '') || ' ' || coalesce(surname, '')) into v_name
    from public.players where id = v_player;

  select * into v_cur from public.season_team_players
   where season_id = p_season_id and player_id = v_player
   order by is_active desc limit 1;
  if found and v_cur.is_active and v_cur.team_id <> p_team_id then
    raise exception '% bu sezon başka bir takımda kayıtlı.', v_name;
  end if;
  if found and v_cur.is_active then
    return jsonb_build_object('status', 'added', 'player_id', v_player, 'name', v_name);
  end if;

  if v_staff then
    if found then
      update public.season_team_players
         set team_id = p_team_id, is_active = true,
             jersey_number = coalesce(p_jersey, jersey_number)
       where id = v_cur.id;
    else
      insert into public.season_team_players (season_id, team_id, player_id, jersey_number, is_active)
      values (p_season_id, p_team_id, v_player, p_jersey, true);
    end if;
    return jsonb_build_object('status', 'added', 'player_id', v_player, 'name', v_name);
  end if;

  insert into public.pending_actions (action_type, season_id, team_id, payload)
  values ('roster_add', p_season_id, p_team_id, jsonb_build_object(
    'player_id', v_player, 'player_name', v_name,
    'jersey_number', p_jersey, 'via', 'identity'))
  on conflict do nothing;
  return jsonb_build_object('status', 'pending', 'player_id', v_player, 'name', v_name);
end;
$function$

;

CREATE OR REPLACE FUNCTION public.roster_add_candidates(p_season_id uuid, p_team_id uuid, p_q text DEFAULT NULL::text, p_status text DEFAULT 'all'::text, p_positions text[] DEFAULT NULL::text[], p_verified boolean DEFAULT false, p_offset integer DEFAULT 0, p_limit integer DEFAULT 40)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_words text[];
  v_res jsonb;
begin
  if not (public.is_admin()
          or public.owns_season_team(p_season_id, p_team_id)
          or public.manages_team(p_season_id, p_team_id)
          or public.attendance_is_manager(p_season_id, p_team_id)) then
    raise exception 'Bu takıma oyuncu ekleme yetkiniz yok.';
  end if;
  v_words := array_remove(regexp_split_to_array(
    public.tr_fold(trim(coalesce(p_q, ''))), '\s+'), '');

  with base as (
    select p.id, p.name, p.surname, p.birth_date, p.main_position, p.photo_url,
           exists (select 1 from public.player_verifications v
                    where v.player_id = p.id) as verified,
           (select l.name
              from public.season_team_players o
              join public.seasons s on s.id = o.season_id
              join public.leagues l on l.id = s.league_id
             where o.player_id = p.id and o.is_active
               and s.deleted_at is null
               and l.is_active is not false
               and coalesce(l.status, '') <> 'passive'
             order by s.season_year desc, l.name
             limit 1) as other_league
      from public.players p
     where not exists (
             select 1 from public.season_team_players c
              where c.season_id = p_season_id and c.player_id = p.id
                and c.is_active)
       and not exists (
             select 1 from unnest(v_words) w
              where position(w in public.tr_fold(p.name || ' ' || p.surname)) = 0)
       and (coalesce(cardinality(p_positions), 0) = 0
            or p.main_position = any(p_positions))
       and (not p_verified or exists (
             select 1 from public.player_verifications v where v.player_id = p.id))
  ), filtered as (
    select * from base
     where p_status = 'all'
        or (p_status = 'free' and other_league is null)
        or (p_status = 'other' and other_league is not null)
  )
  select jsonb_build_object(
    'counts', jsonb_build_object(
      'all', (select count(*) from base),
      'free', (select count(*) from base where other_league is null),
      'other', (select count(*) from base where other_league is not null)),
    'total', (select count(*) from filtered),
    'rows', coalesce((
      select jsonb_agg(to_jsonb(r) order by r.name, r.surname)
        from (select * from filtered
               order by name, surname
               offset greatest(p_offset, 0)
               limit least(greatest(p_limit, 1), 100)) r), '[]'::jsonb))
  into v_res;
  return v_res;
end;
$function$

;

CREATE OR REPLACE FUNCTION public.telegram_act(p_chat_id bigint, p_action text, p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$

;

drop function if exists public.roster_offer_respond(uuid, boolean);
drop function if exists public.my_roster_offers();
drop function if exists public.roster_offer_create(uuid, uuid, uuid, integer);
drop table if exists public.roster_offers;
drop trigger if exists provisional_suggest on public.player_verifications;
drop function if exists public._provisional_suggest_trg();
drop function if exists public._provisional_suggest_for(uuid);
drop trigger if exists provisional_flag_sync on public.provisional_players;
drop function if exists public._provisional_flag_sync();
alter table public.players drop column if exists is_provisional;
commit;
