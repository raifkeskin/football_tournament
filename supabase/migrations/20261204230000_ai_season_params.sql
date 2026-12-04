-- Yapay zekâ işlemleri sezon parametrelerine bağlanır (2026-12-04).
--
-- 1. "Gol kesitleri" (clips) ve "Önemli anlar" (moments) ayrı işlem. Paket
--    yokken önemli anlar kapalı (bugünkü gibi): Açık seçilir ya da pakete
--    konur. Açık olan sezon (ai_moments_enabled) Açık'a taşınır.
-- 2. season_ai_check sezon parametrelerine bakar:
--    * basketbol turnuvası: esame, kesit, önemli an, kafa kafaya yok
--      (maç haberleri ayrı; basketbolda zaten haber üretilmiyor);
--    * sezonda Canlı Yayın kapalı: gol kesiti ve önemli an kapalı.
-- 3. seasons.ai_moments_enabled artık kararın aynası (tools/goal_clips bununla
--    tarar). Onaylı anların görünürlüğü (key_moments_on) yalnız admin
--    "Kapalı" derse kapanır; sezon bitince onaylı anlar kaybolmaz.
--    Bugün önemli anı kapalı olup anı bulunan sezon (Champions) Kapalı'ya
--    taşınır, görünürlük değişmez.
-- 4. Canlı Yayın açılıp kapanınca (sezon sahibi değiştirse de) eski sütunlar
--    hemen eşitlenir; eski sürümler düğmeleri bunlarla gösterir.
-- 5. ai_usage_list: isteğe bağlı turnuva süzgeci, sezon adı; tür ayrımı
--    (önemli an, kafa kafaya, günün maçları haberi). Eski çağrı (2 parametre)
--    aynen çalışır.
--
-- Geri alma: supabase/manual/rollback_20261204230000_ai_season_params.sql

create or replace function public.ai_feature_keys()
returns text[] language sql immutable set search_path = ''
as $$ select array['esame', 'news', 'clips', 'moments', 'h2h']::text[] $$;

create or replace function public.ai_purpose_feature(p text)
returns text language sql immutable set search_path = ''
as $$
  select case
    when p = 'esame' then 'esame'
    when p like 'news%' then 'news'
    when p = 'h2h' then 'h2h'
    when p = 'moments' then 'moments'
    else 'clips'
  end
$$;

-- Tek işlemin durumu: {ok, reason, message}. reason: finished | sport |
-- no_stream | off | on | package | not_in_package | default_off | budget |
-- no_package.
create or replace function public.season_ai_check(
  p_season_id uuid,
  p_feature text,
  p_cost numeric default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  st       public.season_ai_settings;
  v_over   text;
  v_pkg    public.ai_packages;
  v_reason text;
  v_sport  text;
  v_stream boolean;
begin
  if not (p_feature = any (public.ai_feature_keys())) then
    return jsonb_build_object('ok', true, 'reason', 'unknown');
  end if;
  if public.season_ai_finished(p_season_id) then
    return jsonb_build_object('ok', false, 'reason', 'finished',
      'message', 'Sezon tamamlandığı için kapalı.');
  end if;
  select l.sport, s.live_stream_enabled into v_sport, v_stream
    from public.seasons s
    join public.leagues l on l.id = s.league_id
   where s.id = p_season_id;
  if v_sport = 'basketball' and p_feature <> 'news' then
    return jsonb_build_object('ok', false, 'reason', 'sport',
      'message', 'Basketbol turnuvasında yok.');
  end if;
  if p_feature in ('clips', 'moments') and v_stream = false then
    return jsonb_build_object('ok', false, 'reason', 'no_stream',
      'message', 'Sezonda canlı yayın yok.');
  end if;
  select * into st from public.season_ai_settings where season_id = p_season_id;
  v_over := st.overrides ->> p_feature;
  if v_over = 'off' then
    return jsonb_build_object('ok', false, 'reason', 'off',
      'message', 'Bu turnuvada kapalı.');
  end if;
  if v_over = 'on' then
    v_reason := 'on';
  elsif st.package_id is null then
    if p_feature = 'moments' then
      return jsonb_build_object('ok', false, 'reason', 'default_off',
        'message', 'Paket yokken kapalı; Açık seçilince çalışır.');
    end if;
    v_reason := 'no_package';
  else
    select * into v_pkg from public.ai_packages where id = st.package_id;
    if not found or not (p_feature = any (v_pkg.features)) then
      return jsonb_build_object('ok', false, 'reason', 'not_in_package',
        'message', 'Bu işlem turnuvanın paketinde yok.');
    end if;
    v_reason := 'package';
  end if;
  if st.monthly_usd is not null
     and public.season_ai_spent(p_season_id) + coalesce(p_cost, 0) > st.monthly_usd then
    return jsonb_build_object('ok', false, 'reason', 'budget',
      'message', 'Bu sezonun aylık sınırı doldu.');
  end if;
  return jsonb_build_object('ok', true, 'reason', v_reason);
end;
$$;

-- Eşitleme sırasında sezon sahibinin güncellemesi de yazılabilsin.
create or replace function public.seasons_ai_flags_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or public.is_admin()
     or current_setting('app.ai_sync', true) = '1' then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.ai_esame_enabled := true;
    new.ai_clips_enabled := true;
    new.ai_moments_enabled := false;
    new.has_commentary := false;
  else
    new.ai_esame_enabled := old.ai_esame_enabled;
    new.ai_clips_enabled := old.ai_clips_enabled;
    new.ai_moments_enabled := old.ai_moments_enabled;
    new.has_commentary := old.has_commentary;
  end if;
  return new;
end $$;

-- Eski sütunları karara eşitler (eski sürümler ve tools/goal_clips bunlarla
-- çalışır). Yalnız değişen sezonlar güncellenir; döner: güncellenen sayısı.
create or replace function public.ai_sync_season_flags(p_season_id uuid default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  n integer;
begin
  perform set_config('app.ai_sync', '1', true);
  with x as (
    select s.id,
           (public.season_ai_check(s.id, 'esame', 0) ->> 'ok')::boolean as esame,
           (public.season_ai_check(s.id, 'clips', 0) ->> 'ok')::boolean as clips,
           (public.season_ai_check(s.id, 'moments', 0) ->> 'ok')::boolean as moments
    from public.seasons s
    where (p_season_id is null or s.id = p_season_id)
  )
  update public.seasons s
     set ai_esame_enabled = x.esame,
         ai_clips_enabled = x.clips,
         ai_moments_enabled = x.moments
    from x
   where s.id = x.id
     and (s.ai_esame_enabled is distinct from x.esame
          or s.ai_clips_enabled is distinct from x.clips
          or s.ai_moments_enabled is distinct from x.moments);
  get diagnostics n = row_count;
  perform set_config('app.ai_sync', '', true);
  return n;
end;
$$;

-- Canlı Yayın değişince (ya da yeni sezon) hemen eşitle.
create or replace function public.seasons_ai_stream_sync()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE'
     and old.live_stream_enabled is not distinct from new.live_stream_enabled then
    return null;
  end if;
  perform public.ai_sync_season_flags(new.id);
  return null;
end $$;

drop trigger if exists seasons_ai_stream_sync on public.seasons;
create trigger seasons_ai_stream_sync
  after insert or update of live_stream_enabled on public.seasons
  for each row execute function public.seasons_ai_stream_sync();

revoke all on function public.seasons_ai_stream_sync() from public, anon, authenticated;

-- Onaylı önemli anlar: admin sezonda Kapalı demedikçe görünür.
create or replace function public.key_moments_on(p_match_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select coalesce(st.overrides ->> 'moments', '') <> 'off'
      from public.matches m
      left join public.season_ai_settings st on st.season_id = m.season_id
     where m.id = p_match_id), false)
$$;

-- Kullanım listesi: turnuva süzgeci + sezon + doğru tür.
drop function if exists public.ai_usage_list(timestamptz, timestamptz);
create function public.ai_usage_list(
  p_from timestamptz,
  p_to timestamptz,
  p_league_id uuid default null
)
returns table (
  at timestamptz,
  kind text,
  model text,
  match_id uuid,
  home_name text,
  away_name text,
  league_name text,
  cost_usd numeric,
  cost_try numeric,
  league_id uuid,
  season_id uuid,
  season_name text
)
language plpgsql
stable security definer
set search_path to ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.';
  end if;
  return query
  with u as (
    select l.id, l.created_at, l.model, l.match_id, l.cost_usd, l.cost_try,
           case when l.purpose = 'esame' then 'esame'
                when l.purpose in ('news_pre', 'news_post', 'news_day') then l.purpose
                when l.purpose = 'h2h' then 'h2h'
                when l.purpose = 'moments' then 'moments'
                else 'clips' end as k
      from public.ai_usage_log l
      left join public.matches m0 on m0.id = l.match_id
      left join public.seasons s0 on s0.id = m0.season_id
     where l.created_at >= p_from and l.created_at < p_to
       and (p_league_id is null or s0.league_id = p_league_id)
  ),
  ops as (
    select max(r.created_at) as at, r.k, max(r.model) as model, r.match_id,
           sum(r.cost_usd) as cost_usd, sum(r.cost_try) as cost_try
      from u r
     group by case when r.k in ('clips', 'moments')
                   then coalesce(r.match_id::text, '') || '|' ||
                        ((r.created_at at time zone 'Europe/Istanbul')::date)::text
                   else r.id::text end,
              r.k, r.match_id
  )
  select o.at, o.k, o.model, o.match_id,
         th.name::text, ta.name::text, lg.name::text,
         round(o.cost_usd, 5), round(o.cost_try, 2),
         lg.id, s.id, s.name::text
    from ops o
    left join public.matches m on m.id = o.match_id
    left join public.teams th on th.id = m.home_team_id
    left join public.teams ta on ta.id = m.away_team_id
    left join public.seasons s on s.id = m.season_id
    left join public.leagues lg on lg.id = s.league_id
   order by o.at desc;
end $$;

revoke all on function public.ai_usage_list(timestamptz, timestamptz, uuid) from public, anon;
grant execute on function public.ai_usage_list(timestamptz, timestamptz, uuid) to authenticated;

-- Açık olan önemli an anahtarı Açık'a; anı olup kapalı olan sezon Kapalı'ya.
insert into public.season_ai_settings (season_id, overrides)
select s.id, jsonb_build_object('moments', 'on')
  from public.seasons s
 where s.deleted_at is null and s.ai_moments_enabled
on conflict (season_id) do update
   set overrides = public.season_ai_settings.overrides || excluded.overrides;

insert into public.season_ai_settings (season_id, overrides)
select s.id, jsonb_build_object('moments', 'off')
  from public.seasons s
 where s.deleted_at is null and not s.ai_moments_enabled
   and exists (select 1 from public.key_moments k
                 join public.matches m on m.id = k.match_id
                where m.season_id = s.id)
on conflict (season_id) do update
   set overrides = public.season_ai_settings.overrides || excluded.overrides;

select public.ai_sync_season_flags();

notify pgrst, 'reload schema';
