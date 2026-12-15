-- Geçici oyuncu: maç günü esame kağıdında olup kadroda / lisans tablosunda
-- olmayan kişi, kurucu başkan ya da bölge sorumlusu onayıyla "geçici" olarak
-- eklenir. Maçta esameye girer, olayları (gol, kart, değişiklik) işlenir.
-- Maçtan sonra Yönetim Paneli ⚠ sekmesinde listelenir: kimlik okutulur,
-- mevcut bir kişiyle eşlenir ya da bilgileri tamamlanır. Takım sorumlusu
-- geçici oyuncu ekleyemez.
--
-- Kayıt: players satırı (doğum tarihi kağıttaki yıl ya da 1900-01-01 yer
-- tutucusu) + takım kadrosu (season_team_players) + kimlik muafiyeti
-- (verified_id_exempt, sezonda kimlik zorunluysa esameye girebilsin) +
-- provisional_players (çözülene kadar açık).

create table if not exists public.provisional_players (
  player_id uuid primary key,
  league_id uuid not null references public.leagues(id) on delete cascade,
  season_id uuid not null references public.seasons(id) on delete cascade,
  team_id uuid not null references public.teams(id) on delete cascade,
  match_id uuid references public.matches(id) on delete set null,
  read_name text,
  jersey text,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid,
  resolution text check (resolution in ('merged', 'completed', 'removed')),
  resolved_player_id uuid
);
-- player_id bilerek players'a bağlı değil: birleştirme (_player_merge) tüm
-- players bağlarını taşır; bu satır taşınırsa gerçek kişi "geçici" olurdu.

create index if not exists provisional_players_open_idx
  on public.provisional_players (league_id) where resolved_at is null;

alter table public.provisional_players enable row level security;
revoke all on public.provisional_players from anon, authenticated;
grant select on public.provisional_players to authenticated;

-- Turnuvayı görebilen herkes açık geçici oyuncuları görür (esamede kırmızı
-- işaret için; kişisel veri yok).
drop policy if exists provisional_players_select on public.provisional_players;
create policy provisional_players_select on public.provisional_players
  for select to authenticated
  using (resolved_at is null and public.can_view_league(league_id));

create or replace function public.provisional_can_manage(p_league uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select public.is_admin()
      or public.owns_league(p_league)
      or public.is_region_owner_of_league(p_league)
$$;

-- Esame kağıdından geçici oyuncu ekler; oyuncu id'si döner.
create or replace function public.provisional_player_add(
  p_match_id uuid,
  p_team_id uuid,
  p_name text,
  p_jersey text default null,
  p_birth_year integer default null
) returns uuid
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_league uuid;
  v_season uuid;
  v_full text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_first text;
  v_last text;
  v_year integer := p_birth_year;
  v_id uuid;
begin
  select coalesce(m.league_id, s.league_id), m.season_id
    into v_league, v_season
    from public.matches m
    left join public.seasons s on s.id = m.season_id
   where m.id = p_match_id;
  if v_season is null then
    raise exception 'Maç bulunamadı.';
  end if;
  if not public.provisional_can_manage(v_league) then
    raise exception 'Geçici oyuncuyu yalnız kurucu başkan ya da bölge sorumlusu ekleyebilir.'
      using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.matches m
     where m.id = p_match_id and p_team_id in (m.home_team_id, m.away_team_id)
  ) then
    raise exception 'Takım bu maçta değil.';
  end if;
  if v_full = '' then
    raise exception 'Ad gerekli.';
  end if;
  if v_year is not null and (v_year < 1930 or v_year > extract(year from now())::int - 5) then
    v_year := null;
  end if;
  -- Son kelime soyad; tek kelimeyse soyad boş kalmasın diye tekrar edilmez.
  if position(' ' in v_full) > 0 then
    v_first := regexp_replace(v_full, '\s+\S+$', '');
    v_last := regexp_replace(v_full, '^.*\s', '');
  else
    v_first := v_full;
    v_last := '-';
  end if;

  perform set_config('app.provisional', 'on', true);

  insert into public.players (name, surname, birth_date)
  values (
    v_first, v_last,
    case when v_year is null then date '1900-01-01' else make_date(v_year, 1, 1) end
  ) returning id into v_id;

  insert into public.season_team_players (season_id, team_id, player_id, jersey_number, is_active)
  values (
    v_season, p_team_id, v_id,
    nullif(regexp_replace(coalesce(p_jersey, ''), '[^0-9]', '', 'g'), '')::int,
    true
  );

  insert into public.verified_id_exempt (player_id, season_id, reason)
  values (v_id, v_season, 'Geçici oyuncu (esame kağıdı)')
  on conflict do nothing;

  insert into public.provisional_players (player_id, league_id, season_id, team_id, match_id, read_name, jersey)
  values (v_id, v_league, v_season, p_team_id, p_match_id, v_full, nullif(trim(coalesce(p_jersey, '')), ''));

  perform set_config('app.provisional', '', true);
  return v_id;
end;
$$;

-- Açık geçici oyuncular (yönetilen turnuva). p_league_id null: hepsi (admin)
-- ya da yönetilenler.
create or replace function public.provisional_players_list(p_league_id uuid default null)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'player_id', x.player_id,
    'name', trim(p.name || ' ' || case when p.surname = '-' then '' else p.surname end),
    'read_name', x.read_name,
    'jersey', x.jersey,
    'birth_year', nullif(p.birth_year, 1900),
    'team_id', x.team_id,
    'team_name', t.name,
    'season_id', x.season_id,
    'league_id', x.league_id,
    'match_id', x.match_id,
    'match_label', case when m.id is null then null else
      th.name || ' – ' || ta.name end,
    'match_date', m.match_date,
    'events', (select count(*) from public.match_events e
                where x.player_id in (e.player_id, e.assist_player_id, e.sub_in_player_id)),
    'created_at', x.created_at,
    'created_by', public.person_display_name(x.created_by)
  ) order by x.created_at desc), '[]'::jsonb)
  from public.provisional_players x
  join public.players p on p.id = x.player_id
  join public.teams t on t.id = x.team_id
  left join public.matches m on m.id = x.match_id
  left join public.teams th on th.id = m.home_team_id
  left join public.teams ta on ta.id = m.away_team_id
  where x.resolved_at is null
    and (p_league_id is null or x.league_id = p_league_id)
    and public.provisional_can_manage(x.league_id)
$$;

-- Eşleme için kişi arama (lisans tablosu): ad parçaları; geçiciler hariç.
create or replace function public.provisional_candidates(p_player_id uuid, p_q text)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  x public.provisional_players;
  v_words text[];
begin
  select * into x from public.provisional_players where player_id = p_player_id and resolved_at is null;
  if x.player_id is null then
    raise exception 'Geçici oyuncu bulunamadı.';
  end if;
  if not public.provisional_can_manage(x.league_id) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  v_words := array_remove(regexp_split_to_array(public.tr_fold(trim(coalesce(p_q, ''))), '\s+'), '');
  if coalesce(cardinality(v_words), 0) = 0 then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(r order by r->>'name')
      from (
        select jsonb_build_object(
          'id', p.id,
          'name', trim(p.name || ' ' || p.surname),
          'birth_year', coalesce(p.birth_year, extract(year from p.birth_date)::int),
          'verified', exists (select 1 from public.player_verifications v where v.player_id = p.id),
          'team', (select t.name from public.season_team_players o
                     join public.teams t on t.id = o.team_id
                    where o.player_id = p.id and o.season_id = x.season_id and o.is_active
                    limit 1)
        ) as r
          from public.players p
         where p.id <> x.player_id
           and not exists (select 1 from public.provisional_players q
                            where q.player_id = p.id and q.resolved_at is null)
           and not exists (select 1 from unnest(v_words) w
                            where position(w in public.tr_fold(p.name || ' ' || p.surname)) = 0)
         limit 30
      ) s), '[]'::jsonb);
end;
$$;

-- Geçici oyuncuyu gerçek kişiyle birleştirir: esame, olaylar, istatistik
-- gerçek kişiye geçer; gerçek kişi bu sezon kadroda değilse takıma girer.
create or replace function public.provisional_player_merge(p_player_id uuid, p_real_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  x public.provisional_players;
  v_team text;
begin
  select * into x from public.provisional_players where player_id = p_player_id and resolved_at is null;
  if x.player_id is null then
    raise exception 'Geçici oyuncu bulunamadı.';
  end if;
  if not public.provisional_can_manage(x.league_id) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if p_real_id = p_player_id
     or exists (select 1 from public.provisional_players q
                 where q.player_id = p_real_id and q.resolved_at is null) then
    raise exception 'Geçici olmayan bir kişi seçin.';
  end if;
  select t.name into v_team
    from public.season_team_players o
    join public.teams t on t.id = o.team_id
   where o.player_id = p_real_id and o.season_id = x.season_id and o.is_active
     and o.team_id <> x.team_id
   limit 1;
  if v_team is not null then
    raise exception 'Bu kişi bu sezonda % kadrosunda; önce oradan çıkarılmalı.', v_team;
  end if;

  perform set_config('app.provisional', 'on', true);
  delete from public.verified_id_exempt where player_id = p_player_id;
  perform public._player_merge(p_real_id, p_player_id, true, false);
  update public.provisional_players
     set resolved_at = now(), resolved_by = auth.uid(),
         resolution = 'merged', resolved_player_id = p_real_id
   where player_id = p_player_id;
  perform set_config('app.provisional', '', true);
end;
$$;

-- Bilgileri tamamlanır: kişi kalıcı kayıt olur (geçici işareti ve kimlik
-- muafiyeti kalkar).
create or replace function public.provisional_player_complete(
  p_player_id uuid,
  p_name text,
  p_surname text,
  p_birth date,
  p_phone text default null
) returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  x public.provisional_players;
  v_raw text := public.phone_raw10(p_phone);
  v_other text;
begin
  select * into x from public.provisional_players where player_id = p_player_id and resolved_at is null;
  if x.player_id is null then
    raise exception 'Geçici oyuncu bulunamadı.';
  end if;
  if not public.provisional_can_manage(x.league_id) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if nullif(trim(coalesce(p_name, '')), '') is null
     or nullif(trim(coalesce(p_surname, '')), '') is null then
    raise exception 'Ad ve soyad gerekli.';
  end if;
  if p_birth is null or p_birth < date '1930-01-01' or p_birth > current_date then
    raise exception 'Doğum tarihi gerekli.';
  end if;
  if nullif(trim(coalesce(p_phone, '')), '') is not null
     and (v_raw is null or v_raw !~ '^5[0-9]{9}$') then
    raise exception 'Telefon no geçersiz.';
  end if;
  if v_raw is not null then
    select trim(p.name || ' ' || p.surname) into v_other
      from public.players p
     where public.phone_raw10(p.phone) = v_raw and p.id <> p_player_id
     limit 1;
    if v_other is not null then
      raise exception 'Bu telefon % adına kayıtlı. Aynı kişiyse "Mevcut Kişiyle Eşle"yi kullanın.', v_other;
    end if;
  end if;

  update public.players
     set name = trim(p_name), surname = trim(p_surname),
         birth_date = p_birth,
         phone = coalesce(v_raw, phone)
   where id = p_player_id;
  delete from public.verified_id_exempt where player_id = p_player_id and season_id = x.season_id;
  update public.provisional_players
     set resolved_at = now(), resolved_by = auth.uid(),
         resolution = 'completed', resolved_player_id = p_player_id
   where player_id = p_player_id;
end;
$$;

-- Yanlışlıkla eklenen geçici oyuncu silinir (olayı yoksa).
create or replace function public.provisional_player_remove(p_player_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  x public.provisional_players;
begin
  select * into x from public.provisional_players where player_id = p_player_id and resolved_at is null;
  if x.player_id is null then
    raise exception 'Geçici oyuncu bulunamadı.';
  end if;
  if not public.provisional_can_manage(x.league_id) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if exists (select 1 from public.match_events e
              where p_player_id in (e.player_id, e.assist_player_id, e.sub_in_player_id)) then
    raise exception 'Bu oyuncunun maçta gol/kart/değişiklik kaydı var; silinemez. Kimliğini okutun ya da bir kişiyle eşleyin.';
  end if;
  perform set_config('app.provisional', 'on', true);
  delete from public.players where id = p_player_id;
  update public.provisional_players
     set resolved_at = now(), resolved_by = auth.uid(), resolution = 'removed'
   where player_id = p_player_id;
  perform set_config('app.provisional', '', true);
end;
$$;

revoke all on function public.provisional_can_manage(uuid) from public, anon;
revoke all on function public.provisional_player_add(uuid, uuid, text, text, integer) from public, anon;
revoke all on function public.provisional_players_list(uuid) from public, anon;
revoke all on function public.provisional_candidates(uuid, text) from public, anon;
revoke all on function public.provisional_player_merge(uuid, uuid) from public, anon;
revoke all on function public.provisional_player_complete(uuid, text, text, date, text) from public, anon;
revoke all on function public.provisional_player_remove(uuid) from public, anon;
grant execute on function public.provisional_can_manage(uuid) to authenticated;
grant execute on function public.provisional_player_add(uuid, uuid, text, text, integer) to authenticated;
grant execute on function public.provisional_players_list(uuid) to authenticated;
grant execute on function public.provisional_candidates(uuid, text) to authenticated;
grant execute on function public.provisional_player_merge(uuid, uuid) to authenticated;
grant execute on function public.provisional_player_complete(uuid, text, text, date, text) to authenticated;
grant execute on function public.provisional_player_remove(uuid) to authenticated;

-- Kadro dönem kuralı: geçici oyuncu eklenirken (app.provisional) atlanır.
CREATE OR REPLACE FUNCTION public.guard_roster_add_window()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_player uuid;
  v_new_position text;
  v_gk boolean;
begin
  -- Geçici oyuncu (esamede kağıttan, maç günü): dönem kuralı uygulanmaz.
  if coalesce(current_setting('app.provisional', true), '') = 'on' then
    return new;
  end if;
  -- Yalnız uygulama kullanıcıları; cron / servis / SQL işlemleri serbest.
  if coalesce(auth.role(), '') not in ('authenticated', 'anon') then
    return new;
  end if;

  if tg_table_name = 'pending_actions' then
    if new.action_type <> 'roster_add' then
      return new;
    end if;
    -- Takım daveti: sezon başladıysa açılan onay talebi (bkz. team_invites).
    if coalesce(current_setting('app.team_invite', true), '') = 'on' then
      return new;
    end if;
    v_player := nullif(new.payload ->> 'player_id', '')::uuid;
    v_new_position := nullif(trim(new.payload -> 'player' ->> 'main_position'), '');
  elsif tg_op = 'UPDATE' then
    -- Pasif → aktif, takım ya da oyuncu değişimi ekleme sayılır.
    if not (new.is_active and (not coalesce(old.is_active, false)
                               or new.team_id is distinct from old.team_id
                               or new.player_id is distinct from old.player_id
                               or new.season_id is distinct from old.season_id)) then
      return new;
    end if;
    v_player := new.player_id;
  elsif not coalesce(new.is_active, true) then
    return new;
  else
    v_player := new.player_id;
  end if;

  if not public.roster_add_allowed(new.season_id, v_player, v_new_position) then
    select coalesce(s.goalkeeper_add_anytime, false) into v_gk
      from public.seasons s where s.id = new.season_id;
    raise exception '%',
      'Lig başladığı için kadroya ekleme yalnızca transfer döneminde yapılabilir.'
      || case when v_gk then ' Bu dönemde yalnızca kaleci eklenebilir.' else '' end
      || ' Dönem dışında yalnızca admin ve kurucu başkan ekleyebilir.'
      using errcode = '42501';
  end if;
  return new;
end;
$function$;
