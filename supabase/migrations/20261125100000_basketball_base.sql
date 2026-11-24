-- Basketbol desteği — Faz 1 temel (yalnız EKLEME; futbol tablolarına,
-- fonksiyonlarına, kurallarına dokunulmaz).
--
-- Geri alma: supabase/manual/rollback_20261125100000_basketball_base.sql
--
-- Etki analizi (canlı futbol):
--   * leagues.sport: sabit varsayılanlı yeni sütun (PG11+ yalnız katalog
--     değişikliği, tablo yeniden yazılmaz). Mevcut her satır 'football'.
--     Eski sürümler bilinmeyen alanı yok sayar.
--   * Diğer her şey yeni tablo/fonksiyon/görünüm; mevcut nesne değişmez.
--   * RLS küme fonksiyonları (rls_visible_*) DEĞİŞMEZ. Basketbol ligleri bu
--     aşamada gizli (is_private) + demo açılır: yalnız admin görür.
--     Gerçek basketbol ligi açılmadan önce rls_visible_league_ids'e spor
--     kapısı eklenmeli (docs/gelistirme-notlari.md not 39).
--   * Yeni tabloların okuması basketball_on() kapısının arkasında.
--
-- Dosyada begin/commit yok (rollback testinde \i ile kullanılabilsin).

-- ---------------------------------------------------------------------------
-- Kapı
-- ---------------------------------------------------------------------------
insert into public.app_settings (key, value)
values ('basketball_enabled', 'false'::jsonb), ('basketball_users', '[]'::jsonb)
on conflict (key) do nothing;

create or replace function public.basketball_on()
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select public.is_admin()
      or public.app_flag('basketball_enabled')
      or coalesce((
           select s.value ? auth.uid()::text
             from public.app_settings s where s.key = 'basketball_users'
         ), false)
$$;

grant execute on function public.basketball_on() to authenticated, anon;

-- ---------------------------------------------------------------------------
-- Turnuvanın sporu
-- ---------------------------------------------------------------------------
alter table public.leagues
  add column if not exists sport text not null default 'football';

alter table public.leagues drop constraint if exists leagues_sport_check;
alter table public.leagues add constraint leagues_sport_check
  check (sport in ('football', 'basketball'));

-- ---------------------------------------------------------------------------
-- Sezon kuralları (basketbol) — seasons tablosuna sütun eklenmez.
-- ---------------------------------------------------------------------------
create table if not exists public.basket_season_rules (
  season_id uuid primary key references public.seasons(id) on delete cascade,
  quarters smallint not null default 4 check (quarters between 1 and 8),
  quarter_minutes smallint not null default 10 check (quarter_minutes between 1 and 30),
  overtime_minutes smallint not null default 5 check (overtime_minutes between 1 and 15),
  player_foul_limit smallint not null default 5 check (player_foul_limit between 1 and 10),
  team_foul_limit smallint not null default 4 check (team_foul_limit between 1 and 20),
  timeouts_per_half smallint not null default 2 check (timeouts_per_half between 0 and 10),
  win_points smallint not null default 2,
  loss_points smallint not null default 1,
  forfeit_points smallint not null default 0,
  -- Eşitlikte önce: 'h2h' ikili averaj, 'overall' genel averaj.
  tiebreak text not null default 'h2h' check (tiebreak in ('h2h', 'overall')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.basket_season_rules enable row level security;

create policy basket_season_rules_read on public.basket_season_rules
  for select using (
    public.basketball_on()
    and season_id in (select public.rls_visible_season_ids())
  );

create policy basket_season_rules_write on public.basket_season_rules
  for all to authenticated
  using (public.is_admin() or public.owns_league(
    (select s.league_id from public.seasons s where s.id = season_id)))
  with check (public.is_admin() or public.owns_league(
    (select s.league_id from public.seasons s where s.id = season_id)));

create trigger set_updated_at before update on public.basket_season_rules
  for each row execute function public.set_updated_at();
create trigger data_version after insert or update or delete on public.basket_season_rules
  for each row execute function public.bump_data_version('season');

-- ---------------------------------------------------------------------------
-- Maç durumu (çeyrek) — matches tablosuna sütun eklenmez.
-- ---------------------------------------------------------------------------
create table if not exists public.basket_match_meta (
  match_id uuid primary key references public.matches(id) on delete cascade,
  season_id uuid references public.seasons(id) on delete cascade,
  -- 0 = başlamadı, 1..n = çeyrek, n+1.. = uzatmalar.
  current_quarter smallint not null default 0 check (current_quarter between 0 and 20),
  quarter_started_at timestamptz,
  quarter_running boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.basket_match_meta enable row level security;

create policy basket_match_meta_read on public.basket_match_meta
  for select using (
    public.basketball_on()
    and match_id in (select public.rls_visible_match_ids())
  );

create policy basket_match_meta_write on public.basket_match_meta
  for all to authenticated
  using (public.can_manage_match(match_id))
  with check (public.can_manage_match(match_id));

-- ---------------------------------------------------------------------------
-- Maç olayları (basketbol) — futbolun match_events tablosundan ayrı.
-- Faz 1 türleri: sayı (1/2/3), ribaund, asist, faul, mola.
-- Faz 2 (kaçan atış, top çalma, blok) check genişletilerek eklenir.
-- ---------------------------------------------------------------------------
create table if not exists public.basket_match_events (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  season_id uuid references public.seasons(id) on delete cascade,
  team_id uuid not null references public.teams(id) on delete cascade,
  player_id uuid references public.players(id) on delete set null,
  event_type text not null check (event_type in
    ('pt1', 'pt2', 'pt3', 'rebound', 'assist', 'foul', 'timeout')),
  quarter smallint not null default 1 check (quarter between 1 and 20),
  -- Çeyrekte geçen saniye (isteğe bağlı).
  clock_seconds integer check (clock_seconds is null or clock_seconds >= 0),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists basket_match_events_match_idx
  on public.basket_match_events (match_id, created_at);
create index if not exists basket_match_events_season_player_idx
  on public.basket_match_events (season_id, player_id);

alter table public.basket_match_events enable row level security;

create policy basket_match_events_read on public.basket_match_events
  for select using (
    public.basketball_on()
    and match_id in (select public.rls_visible_match_ids())
  );

create policy basket_match_events_insert on public.basket_match_events
  for insert to authenticated
  with check (public.can_manage_match(match_id));
create policy basket_match_events_update on public.basket_match_events
  for update to authenticated
  using (public.can_manage_match(match_id))
  with check (public.can_manage_match(match_id));
create policy basket_match_events_delete on public.basket_match_events
  for delete to authenticated
  using (public.can_manage_match(match_id));

-- Sezonu maçtan doldur (istemci göndermek zorunda kalmasın).
create or replace function public.basket_fill_season()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if new.season_id is null then
    select m.season_id into new.season_id
      from public.matches m where m.id = new.match_id;
  end if;
  return new;
end;
$$;

create trigger basket_fill_season before insert on public.basket_match_events
  for each row execute function public.basket_fill_season();
create trigger basket_fill_season before insert on public.basket_match_meta
  for each row execute function public.basket_fill_season();

-- Skor: olaylardan matches.home_score/away_score'a yazılır; fikstür, ana
-- sayfa ve puan durumu ortak skor alanını okur. Yalnız basketbol olay
-- tablosunda çalışır; futbol maçlarına hiç uğramaz.
create or replace function public.basket_sync_score()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_match uuid := coalesce(new.match_id, old.match_id);
  v_home uuid;
  v_away uuid;
  v_h int;
  v_a int;
begin
  select m.home_team_id, m.away_team_id into v_home, v_away
    from public.matches m where m.id = v_match;
  if v_home is null then
    return null;
  end if;
  select
    coalesce(sum(case when e.team_id = v_home then
      case e.event_type when 'pt1' then 1 when 'pt2' then 2 when 'pt3' then 3 else 0 end
    end), 0),
    coalesce(sum(case when e.team_id = v_away then
      case e.event_type when 'pt1' then 1 when 'pt2' then 2 when 'pt3' then 3 else 0 end
    end), 0)
    into v_h, v_a
    from public.basket_match_events e
   where e.match_id = v_match;
  update public.matches
     set home_score = v_h, away_score = v_a
   where id = v_match
     and (home_score is distinct from v_h or away_score is distinct from v_a);
  return null;
end;
$$;

create trigger basket_sync_score after insert or update or delete on public.basket_match_events
  for each row execute function public.basket_sync_score();

create trigger set_updated_at before update on public.basket_match_events
  for each row execute function public.set_updated_at();
create trigger set_updated_at before update on public.basket_match_meta
  for each row execute function public.set_updated_at();

-- Önbellek sürümleri (sezon + maç kapsamı).
create trigger data_version after insert or update or delete on public.basket_match_events
  for each row execute function public.bump_data_version('season');
create trigger data_version_match after insert or update or delete on public.basket_match_events
  for each row execute function public.bump_match_version();
create trigger data_version after insert or update or delete on public.basket_match_meta
  for each row execute function public.bump_data_version('season');
create trigger data_version_match after insert or update or delete on public.basket_match_meta
  for each row execute function public.bump_match_version();

-- ---------------------------------------------------------------------------
-- Oyuncu sezon istatistiği (görünüm; RLS altındaki tabloları çağıranın
-- yetkisiyle okur).
-- ---------------------------------------------------------------------------
create or replace view public.basket_player_season_stats
with (security_invoker = true) as
select
  e.season_id,
  e.player_id,
  e.team_id,
  count(distinct e.match_id) as games,
  sum(case e.event_type when 'pt1' then 1 when 'pt2' then 2 when 'pt3' then 3 else 0 end) as points,
  count(*) filter (where e.event_type = 'pt3') as threes,
  count(*) filter (where e.event_type = 'pt1') as free_throws,
  count(*) filter (where e.event_type = 'rebound') as rebounds,
  count(*) filter (where e.event_type = 'assist') as assists,
  count(*) filter (where e.event_type = 'foul') as fouls
from public.basket_match_events e
where e.player_id is not null
group by e.season_id, e.player_id, e.team_id;

grant select on public.basket_player_season_stats to anon, authenticated;
