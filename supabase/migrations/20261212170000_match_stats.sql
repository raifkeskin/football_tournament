-- Maç İstatistiği (Maç Detayı › İstatistik sekmesi).
--
-- * match_stats: maç × dönem (full / h1 / h2) × istatistik anahtarı; ev ve
--   deplasman değeri. approx = tahmini (pas, bölge); source = kaynak.
--   Yeni istatistik anahtarı sürümsüz eklenir (uygulama bilmediğini göstermez).
-- * match_stat_meta: maç ivmelenmesi (dakika başına değer, + ev / - deplasman)
--   ve canlı okuma bilgisi (live, as_of_minute).
-- * match_stat_events: pozisyon listesi (gol, isabetli / isabetsiz şut, direk,
--   kaçan net pozisyon); approved = yönetici onayı.
-- * Görünürlük: admin her zaman; turnuva / bölge sorumlusu yalnız sezonun
--   paketinde (ya da elle açılmış) 'stats' kalemi varsa. Yazma yalnız admin
--   (tarama betikleri doğrudan veritabanına yazar).
-- * ai_season_set_override / ai_season_state: yapay zekâ dışı turnuva
--   kalemleri (stats) de sezon ayarında Pakete göre / Açık / Kapalı.
--
-- Geri alma: supabase/rollback/20261212170000_match_stats_rollback.sql

create table if not exists public.match_stats (
  match_id uuid not null references public.matches (id) on delete cascade,
  period text not null check (period in ('full', 'h1', 'h2')),
  stat text not null check (stat ~ '^[a-z][a-z0-9_]{1,30}$'),
  home numeric(8, 2) not null check (home >= 0),
  away numeric(8, 2) not null check (away >= 0),
  approx boolean not null default false,
  source text not null default 'manual'
    check (source in ('manual', 'gemini', 'local', 'broadcast', 'demo')),
  confidence numeric(4, 3) check (confidence is null or confidence between 0 and 1),
  updated_at timestamptz not null default now(),
  primary key (match_id, period, stat)
);

create table if not exists public.match_stat_meta (
  match_id uuid primary key references public.matches (id) on delete cascade,
  -- [0.4, -0.2, ...]: 1. dakikadan itibaren; + ev, - deplasman, -1..1.
  momentum jsonb check (momentum is null or jsonb_typeof(momentum) = 'array'),
  half_minute smallint check (half_minute is null or half_minute between 1 and 120),
  live boolean not null default false,
  as_of_minute smallint check (as_of_minute is null or as_of_minute between 0 and 200),
  updated_at timestamptz not null default now()
);

create table if not exists public.match_stat_events (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches (id) on delete cascade,
  half smallint check (half is null or half in (1, 2)),
  minute smallint check (minute is null or minute between 0 and 200),
  side text not null check (side in ('home', 'away')),
  kind text not null
    check (kind in ('goal', 'shot_on', 'shot_off', 'woodwork', 'big_chance')),
  player_name text check (player_name is null or length(player_name) <= 60),
  note text check (note is null or length(note) <= 120),
  video_url text check (video_url is null or video_url ~ '^https://'),
  approved boolean not null default false,
  source text not null default 'manual'
    check (source in ('manual', 'gemini', 'local', 'broadcast', 'demo')),
  confidence numeric(4, 3) check (confidence is null or confidence between 0 and 1),
  created_at timestamptz not null default now()
);
create index if not exists match_stat_events_match_idx
  on public.match_stat_events (match_id, minute);

-- Okuma kapısı: admin; sorumlu yalnız sezonda 'stats' açıksa.
create or replace function public.match_stats_visible(p_match_id uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select public.is_admin() or (
    public.owns_match(p_match_id) and coalesce((
      select (public.season_features(m.season_id) ->> 'stats')::boolean
        from public.matches m where m.id = p_match_id
    ), false)
  )
$$;
revoke all on function public.match_stats_visible(uuid) from public, anon;
grant execute on function public.match_stats_visible(uuid) to authenticated;

alter table public.match_stats enable row level security;
alter table public.match_stat_meta enable row level security;
alter table public.match_stat_events enable row level security;

drop policy if exists match_stats_read on public.match_stats;
create policy match_stats_read on public.match_stats
  for select to authenticated using (public.match_stats_visible(match_id));
drop policy if exists match_stats_admin on public.match_stats;
create policy match_stats_admin on public.match_stats
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists match_stat_meta_read on public.match_stat_meta;
create policy match_stat_meta_read on public.match_stat_meta
  for select to authenticated using (public.match_stats_visible(match_id));
drop policy if exists match_stat_meta_admin on public.match_stat_meta;
create policy match_stat_meta_admin on public.match_stat_meta
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Onay bekleyen pozisyonu yalnız admin görür.
drop policy if exists match_stat_events_read on public.match_stat_events;
create policy match_stat_events_read on public.match_stat_events
  for select to authenticated
  using ((approved or public.is_admin()) and public.match_stats_visible(match_id));
drop policy if exists match_stat_events_admin on public.match_stat_events;
create policy match_stat_events_admin on public.match_stat_events
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

revoke all on public.match_stats, public.match_stat_meta, public.match_stat_events from anon;
grant select, insert, update, delete
  on public.match_stats, public.match_stat_meta, public.match_stat_events to authenticated;

-- ───────────── Sezon ayarı: yapay zekâ dışı kalemler ─────────────
create or replace function public.ai_season_set_override(
  p_season_id uuid,
  p_feature text,
  p_state text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if not (p_feature = any (public.ai_feature_keys()))
     and not exists (select 1 from public.package_items i
                      where i.key = p_feature and i.audience = 'tournament') then
    raise exception 'Geçersiz işlem.';
  end if;
  if p_state not in ('package', 'on', 'off') then
    raise exception 'Geçersiz seçim.';
  end if;
  insert into public.season_ai_settings (season_id, overrides, updated_at, updated_by)
  values (
    p_season_id,
    case when p_state = 'package' then '{}'::jsonb
         else jsonb_build_object(p_feature, p_state) end,
    now(), auth.uid()
  )
  on conflict (season_id) do update
    set overrides = case
          when p_state = 'package' then public.season_ai_settings.overrides - p_feature
          else public.season_ai_settings.overrides || jsonb_build_object(p_feature, p_state)
        end,
        updated_at = now(),
        updated_by = auth.uid();
  perform public.ai_sync_season_flags(p_season_id);
end;
$$;

-- features listesine yapay zekâ dışı turnuva kalemleri eklenir (eski uygulama
-- yalnız kendi bildiği anahtarları okur; ek satırlar onu etkilemez).
create or replace function public.ai_season_state(p_season_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  st  public.season_ai_settings;
  pkg public.ai_packages;
  v_feats text[] := public.season_package_features(p_season_id);
  v_on jsonb := public.season_features(p_season_id);
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  select * into st from public.season_ai_settings where season_id = p_season_id;
  if st.package_id is not null then
    select * into pkg from public.ai_packages where id = st.package_id;
  end if;
  return jsonb_build_object(
    'package_id', st.package_id,
    'package_name', coalesce(pkg.name, st.package_snapshot ->> 'name'),
    -- Paket sonradan değişti, bu sezon eski içerikte.
    'package_stale', pkg.id is not null and st.package_snapshot is not null
                     and (st.package_snapshot -> 'features') is distinct from to_jsonb(pkg.features),
    'monthly_usd', st.monthly_usd,
    'spent_usd', public.season_ai_spent(p_season_id),
    'finished', public.season_ai_finished(p_season_id),
    'features', coalesce((
      select jsonb_agg(jsonb_build_object(
               'key', k,
               'override', coalesce(st.overrides ->> k, 'package'),
               'in_package', v_feats is null or k = any (v_feats),
               'check', public.season_ai_check(p_season_id, k, 0),
               'spent_usd', public.season_ai_spent(p_season_id, k)
             ) order by array_position(public.ai_feature_keys(), k))
      from unnest(public.ai_feature_keys()) as k
    ), '[]'::jsonb) || coalesce((
      select jsonb_agg(jsonb_build_object(
               'key', i.key,
               'override', coalesce(st.overrides ->> i.key, 'package'),
               'in_package', v_feats is not null and i.key = any (v_feats),
               'check', case
                 when coalesce((v_on ->> i.key)::boolean, false) then
                   jsonb_build_object('ok', true, 'reason', case
                     when st.overrides ->> i.key = 'on' then 'on' else 'package' end)
                 when st.overrides ->> i.key = 'off' then
                   jsonb_build_object('ok', false, 'reason', 'off',
                     'message', 'Bu turnuvada kapalı.')
                 else jsonb_build_object('ok', false, 'reason', 'not_in_package',
                     'message', 'Bu turnuvanın paketinde yok.')
               end,
               'spent_usd', 0
             ) order by i.sort_order)
      from public.package_items i
     where i.audience = 'tournament' and i.status <> 'hidden'
       and not (i.key = any (public.ai_feature_keys()))
    ), '[]'::jsonb)
  );
end;
$function$;

notify pgrst, 'reload schema';
