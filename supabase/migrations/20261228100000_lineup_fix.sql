-- İlk 11 düzeltmesi (2026-12-28): son dakika esameye yanlış yazılan ilk 11
-- oyuncusu yedekle yer değiştirir; oyuncu değişikliği SAYILMAZ (olay yok).
-- Yeni ilk 11 oyuncusu çıkanın sahadaki yerini alır; herkes kendi forma
-- numarasını korur. Çıkan oyuncuya girilmiş gol / asist / kart / an /
-- ceza yeni oyuncuya taşınır.
-- Süre: maçın ilk 10 dakikası (2. yarı başlamadan) maçı yöneten gözlemci,
-- kurucu başkan; admin her zaman. Sonrasında talep → admin Telegram onayı.
-- Not (match_lineup_fixes) yalnız admin ve turnuva sahibine görünür.
-- Geri alma: ~/Library/Application Support/LigMasasi/rollback/ilk11-duzeltme-2026-12-28/geri_al.sql

create table if not exists public.match_lineup_fixes (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  team_id uuid not null,
  out_player_id uuid not null,
  in_player_id uuid not null,
  status text not null default 'pending'
    check (status in ('pending', 'applied', 'rejected')),
  requested_by uuid,
  reviewed_by uuid,
  events_moved integer not null default 0,
  created_at timestamptz not null default now(),
  applied_at timestamptz
);
create index if not exists match_lineup_fixes_match_idx
  on public.match_lineup_fixes (match_id);
alter table public.match_lineup_fixes enable row level security;
drop policy if exists match_lineup_fixes_read on public.match_lineup_fixes;
create policy match_lineup_fixes_read on public.match_lineup_fixes
  for select to authenticated
  using (public.is_admin() or exists (
    select 1 from public.matches m
     where m.id = match_id and public.owns_league(m.league_id)));
revoke all on public.match_lineup_fixes from anon, authenticated;
grant select on public.match_lineup_fixes to authenticated;

-- Düzeltmeyi uygular (yetki çağıranda). Taşınan olay sayısını döner.
create or replace function public._lineup_fix_apply(p_fix uuid, p_by uuid)
returns integer
language plpgsql
security definer
set search_path to ''
as $$
declare
  f public.match_lineup_fixes%rowtype;
  v_x integer;
  v_y integer;
  v_n integer := 0;
  v_k integer;
begin
  select * into f from public.match_lineup_fixes where id = p_fix for update;
  if f.id is null then
    raise exception 'Düzeltme bulunamadı.';
  end if;
  if f.status <> 'pending' then
    raise exception 'Talep zaten sonuçlanmış.';
  end if;
  -- Esame o arada değişmiş olabilir: yeniden doğrula.
  if not exists (select 1 from public.match_rosters r
                  where r.match_id = f.match_id and r.team_id = f.team_id
                    and r.player_id = f.out_player_id and r.is_starting) then
    raise exception 'Çıkacak oyuncu artık ilk 11''de değil.';
  end if;
  if not exists (select 1 from public.match_rosters r
                  where r.match_id = f.match_id and r.team_id = f.team_id
                    and r.player_id = f.in_player_id
                    and not coalesce(r.is_starting, false)) then
    raise exception 'Girecek oyuncu artık yedekte değil.';
  end if;
  if exists (select 1 from public.match_events e
              where e.match_id = f.match_id and e.event_type = 'substitution'
                and (e.player_id in (f.out_player_id, f.in_player_id)
                     or e.sub_in_player_id in (f.out_player_id, f.in_player_id))) then
    raise exception 'Bu oyunculardan biri oyuncu değişikliğinde; önce o değişikliği silin.';
  end if;

  perform set_config('app.lineup_fix', '1', true);
  select r.pos_x, r.pos_y into v_x, v_y from public.match_rosters r
   where r.match_id = f.match_id and r.team_id = f.team_id
     and r.player_id = f.out_player_id;
  update public.match_rosters
     set is_starting = false, pos_x = null, pos_y = null
   where match_id = f.match_id and team_id = f.team_id
     and player_id = f.out_player_id;
  update public.match_rosters
     set is_starting = true, pos_x = v_x, pos_y = v_y
   where match_id = f.match_id and team_id = f.team_id
     and player_id = f.in_player_id;

  -- Olaylar, cezalar ve anlar yeni oyuncuya.
  update public.player_penalties p
     set player_id = f.in_player_id
   where p.player_id = f.out_player_id and p.match_id = f.match_id;
  update public.match_events
     set player_id = f.in_player_id
   where match_id = f.match_id and player_id = f.out_player_id
     and event_type <> 'substitution';
  get diagnostics v_k = row_count;
  v_n := v_n + v_k;
  update public.match_events
     set assist_player_id = f.in_player_id
   where match_id = f.match_id and assist_player_id = f.out_player_id;
  get diagnostics v_k = row_count;
  v_n := v_n + v_k;
  update public.match_clips
     set player_id = f.in_player_id
   where match_id = f.match_id and player_id = f.out_player_id;
  perform set_config('app.lineup_fix', '', true);

  update public.match_lineup_fixes
     set status = 'applied', reviewed_by = p_by, applied_at = now(),
         events_moved = v_n
   where id = p_fix;
  return v_n;
end;
$$;
revoke all on function public._lineup_fix_apply(uuid, uuid) from public, anon, authenticated;

-- Uygulamadan: düzeltme (süre içinde / admin) ya da admin'e talep.
create or replace function public.lineup_fix(
  p_match uuid, p_team uuid, p_out uuid, p_in uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  m public.matches%rowtype;
  v_uid uuid := auth.uid();
  v_owner boolean;
  v_manage boolean;
  v_window boolean;
  v_fix uuid;
  v_n integer;
  v_out text;
  v_in text;
  v_team text;
begin
  if v_uid is null then
    raise exception 'Giriş yapmalısınız.';
  end if;
  select * into m from public.matches where id = p_match;
  if m.id is null then
    raise exception 'Maç bulunamadı.';
  end if;
  if m.kickoff_at is null then
    raise exception 'Maç başlamadı; esameyi düzenleyin.';
  end if;
  if p_team not in (m.home_team_id, m.away_team_id) or p_out = p_in then
    raise exception 'Geçersiz seçim.';
  end if;
  v_owner := public.owns_league(m.league_id);
  v_manage := v_owner or m.observer_id = v_uid;
  if not (public.is_admin() or v_manage) then
    raise exception 'Bu maçta düzeltme yetkiniz yok.';
  end if;
  if exists (select 1 from public.match_lineup_fixes x
              where x.match_id = p_match and x.status = 'pending'
                and p_out in (x.out_player_id, x.in_player_id)) then
    raise exception 'Bu oyuncu için bekleyen bir talep var.';
  end if;
  if not exists (select 1 from public.match_rosters r
                  where r.match_id = p_match and r.team_id = p_team
                    and r.player_id = p_out and r.is_starting) then
    raise exception 'Çıkacak oyuncu ilk 11''de değil.';
  end if;
  if not exists (select 1 from public.match_rosters r
                  where r.match_id = p_match and r.team_id = p_team
                    and r.player_id = p_in and not coalesce(r.is_starting, false)) then
    raise exception 'Girecek oyuncu yedeklerde değil.';
  end if;
  if exists (select 1 from public.match_events e
              where e.match_id = p_match and e.event_type = 'substitution'
                and (e.player_id in (p_out, p_in)
                     or e.sub_in_player_id in (p_out, p_in))) then
    raise exception 'Bu oyunculardan biri oyuncu değişikliğinde; önce o değişikliği silin.';
  end if;
  v_window := m.second_half_at is null
              and now() - m.kickoff_at <= interval '10 minutes';

  insert into public.match_lineup_fixes
    (match_id, team_id, out_player_id, in_player_id, requested_by)
  values (p_match, p_team, p_out, p_in, v_uid)
  returning id into v_fix;

  if public.is_admin() or v_window then
    v_n := public._lineup_fix_apply(v_fix, v_uid);
    return jsonb_build_object('status', 'applied', 'events_moved', v_n);
  end if;

  -- Süre geçti: admin'e Telegram talebi.
  select p.name || ' ' || p.surname into v_out from public.players p where p.id = p_out;
  select p.name || ' ' || p.surname into v_in from public.players p where p.id = p_in;
  select t.name into v_team from public.teams t where t.id = p_team;
  perform public.telegram_notify(
    (select array_agg(user_id) from public.admins where user_id is not null),
    '🔁 İlk 11 düzeltmesi talebi' || E'\n' || coalesce(v_team, '')
      || E'\nİlk 11''den yedeğe: ' || coalesce(v_out, '?')
      || E'\nYedekten ilk 11''e: ' || coalesce(v_in, '?')
      || E'\nOyuncu değişikliği sayılmaz; gol/kart yeni oyuncuya taşınır.',
    jsonb_build_array(jsonb_build_array(
      jsonb_build_object('text', '✅ Onayla', 'callback_data', 'lfix_ok:' || v_fix),
      jsonb_build_object('text', '❌ Reddet', 'callback_data', 'lfix_no:' || v_fix)
    ))
  );
  return jsonb_build_object('status', 'pending');
end;
$$;
revoke all on function public.lineup_fix(uuid, uuid, uuid, uuid) from public, anon;
grant execute on function public.lineup_fix(uuid, uuid, uuid, uuid) to authenticated;

-- Telegram onayı (telegram_act içinden; admin denetimi orada).
create or replace function public._lineup_fix_review(p_fix uuid, p_ok boolean)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  f public.match_lineup_fixes%rowtype;
begin
  select * into f from public.match_lineup_fixes where id = p_fix;
  if f.id is null then
    raise exception 'Talep bulunamadı.';
  end if;
  if f.status <> 'pending' then
    raise exception 'Talep zaten sonuçlanmış.';
  end if;
  if p_ok then
    perform public._lineup_fix_apply(p_fix, auth.uid());
  else
    update public.match_lineup_fixes
       set status = 'rejected', reviewed_by = auth.uid()
     where id = p_fix;
  end if;
  if f.requested_by is not null then
    perform public.push_send(
      array[f.requested_by],
      case when p_ok then 'İlk 11 düzeltmesi onaylandı'
           else 'İlk 11 düzeltmesi reddedildi' end,
      'Talebiniz admin tarafından ' || case when p_ok then 'onaylandı.' else 'reddedildi.' end,
      '/', 'lfix-' || p_fix, true);
  end if;
  return jsonb_build_object('status', case when p_ok then 'approved' else 'rejected' end);
end;
$$;
revoke all on function public._lineup_fix_review(uuid, boolean) from public, anon, authenticated;

-- Kickoff kilidi: düzeltme kendi yetkisini denetler.
CREATE OR REPLACE FUNCTION public.match_rosters_lock_after_kickoff()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_match uuid := coalesce(new.match_id, old.match_id);
  v_started boolean;
  v_league uuid;
begin
  if auth.uid() is null then
    return coalesce(new, old);
  end if;
  -- İlk 11 düzeltmesi (lineup_fix) kendi yetki kontrolünü yapar.
  if current_setting('app.lineup_fix', true) = '1' then
    return coalesce(new, old);
  end if;
  select m.kickoff_at is not null, coalesce(m.league_id, s.league_id)
    into v_started, v_league
    from public.matches m
    left join public.seasons s on s.id = m.season_id
   where m.id = v_match;
  if not coalesce(v_started, false) then
    return coalesce(new, old);
  end if;
  -- Admin başlamış maçta da esameyi serbestçe düzeltir (ekle / çıkar /
  -- ilk 11 değiştir); turnuva sahibi yalnız yedeğe ekleyebilir.
  if public.is_admin() then
    return coalesce(new, old);
  end if;
  if not public.owns_league(v_league) then
    raise exception 'Maç başladı; esame artık değiştirilemez.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    raise exception 'Maç başladı; esameden oyuncu çıkarılamaz.' using errcode = '23514';
  end if;
  if tg_op = 'INSERT' and coalesce(new.is_starting, false) then
    raise exception 'Maç başladı; yalnız yedeğe oyuncu eklenebilir.' using errcode = '23514';
  end if;
  if tg_op = 'UPDATE' and (new.player_id is distinct from old.player_id
       or coalesce(new.is_starting, false) <> coalesce(old.is_starting, false)) then
    raise exception 'Maç başladı; ilk 11 değiştirilemez, yalnız yedeğe oyuncu eklenebilir.' using errcode = '23514';
  end if;
  return new;
end;
$function$;

-- Telegram: lfix_ok / lfix_no.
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

  -- İlk 11 düzeltmesi talebi (10. dakikadan sonra): onayla / reddet.
  if p_action in ('lfix_ok', 'lfix_no') then
    if not public.is_admin() then
      raise exception 'Yetkiniz yok.';
    end if;
    return public._lineup_fix_review(p_id, p_action = 'lfix_ok');
  end if;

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

  -- Geçici oyuncu kayıt olmuş olabilir: eşle / ayrı kişi.
  if p_action in ('prov_ok', 'prov_no') then
    select * into s from public.player_merge_suggestions where id = p_id for update;
    if s.id is null then
      raise exception 'Öneri bulunamadı.';
    end if;
    if s.status <> 'pending' then
      raise exception 'Bu öneri zaten sonuçlanmış.';
    end if;
    if p_action = 'prov_ok' then
      perform public.provisional_player_merge(s.drop_id, s.keep_id);
    end if;
    update public.player_merge_suggestions
       set status = case when p_action = 'prov_ok' then 'merged' else 'rejected' end,
           decided_by = v_user, decided_at = now()
     where id = p_id;
    return jsonb_build_object(
      'status', case when p_action = 'prov_ok' then 'approved' else 'rejected' end);
  end if;

  raise exception 'Bilinmeyen işlem.';
end;
$function$;
