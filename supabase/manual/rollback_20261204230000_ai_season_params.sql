-- 20261204230000_ai_season_params geri alma: önemli an ayrı işlem olmaktan
-- çıkar (ai_moments_enabled yine admin anahtarı, bugünkü Açık/Kapalı'dan),
-- canlı yayın / basketbol kuralları ve tetikleyici kalkar, eski kullanım
-- listesi döner.
begin;
drop trigger if exists seasons_ai_stream_sync on public.seasons;
drop function if exists public.seasons_ai_stream_sync();
update public.seasons s
   set ai_moments_enabled = coalesce(st.overrides ->> 'moments', '') = 'on'
  from public.season_ai_settings st
 where st.season_id = s.id and st.overrides ? 'moments';
update public.season_ai_settings set overrides = overrides - 'moments' where overrides ? 'moments';
update public.ai_packages set features = array_remove(features, 'moments');

create or replace function public.ai_feature_keys()
returns text[] language sql immutable set search_path = ''
as $$ select array['esame', 'news', 'clips', 'h2h']::text[] $$;

create or replace function public.ai_purpose_feature(p text)
returns text language sql immutable set search_path = ''
as $$
  select case
    when p = 'esame' then 'esame'
    when p like 'news%' then 'news'
    when p = 'h2h' then 'h2h'
    else 'clips'
  end
$$;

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
  st     public.season_ai_settings;
  v_over text;
  v_pkg  public.ai_packages;
  v_reason text;
begin
  if not (p_feature = any (public.ai_feature_keys())) then
    return jsonb_build_object('ok', true, 'reason', 'unknown');
  end if;
  if public.season_ai_finished(p_season_id) then
    return jsonb_build_object('ok', false, 'reason', 'finished',
      'message', 'Sezon tamamlandığı için kapalı.');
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

create or replace function public.ai_sync_season_flags(p_season_id uuid default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  n integer;
begin
  with x as (
    select s.id,
           (public.season_ai_check(s.id, 'esame', 0) ->> 'ok')::boolean as esame,
           (public.season_ai_check(s.id, 'clips', 0) ->> 'ok')::boolean as clips
    from public.seasons s
    where (p_season_id is null or s.id = p_season_id)
  )
  update public.seasons s
     set ai_esame_enabled = x.esame,
         ai_clips_enabled = x.clips
    from x
   where s.id = x.id
     and (s.ai_esame_enabled is distinct from x.esame
          or s.ai_clips_enabled is distinct from x.clips);
  get diagnostics n = row_count;
  return n;
end;
$$;

create or replace function public.seasons_ai_flags_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or public.is_admin() then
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

create or replace function public.key_moments_on(p_match_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select s.ai_moments_enabled
      from public.matches m
      join public.seasons s on s.id = m.season_id
     where m.id = p_match_id), false)
$$;

drop function if exists public.ai_usage_list(timestamptz, timestamptz, uuid);
create or replace function public.ai_usage_list(p_from timestamptz, p_to timestamptz)
returns table (
  at timestamptz,
  kind text,
  model text,
  match_id uuid,
  home_name text,
  away_name text,
  league_name text,
  cost_usd numeric,
  cost_try numeric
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
  with ops as (
    select max(l.created_at) as at,
           case when l.purpose = 'esame' then 'esame'
                when l.purpose in ('news_pre', 'news_post') then l.purpose
                else 'clips' end as kind,
           max(l.model) as model,
           l.match_id,
           sum(l.cost_usd) as cost_usd,
           sum(l.cost_try) as cost_try
      from public.ai_usage_log l
     where l.created_at >= p_from and l.created_at < p_to
     group by case when l.purpose in ('esame', 'news_pre', 'news_post')
                   then l.id::text
                   else coalesce(l.match_id::text, '') || '|' ||
                        ((l.created_at at time zone 'Europe/Istanbul')::date)::text
              end,
              case when l.purpose = 'esame' then 'esame'
                   when l.purpose in ('news_pre', 'news_post') then l.purpose
                   else 'clips' end,
              l.match_id
  )
  select o.at, o.kind, o.model, o.match_id,
         th.name::text, ta.name::text, lg.name::text,
         round(o.cost_usd, 5), round(o.cost_try, 2)
    from ops o
    left join public.matches m on m.id = o.match_id
    left join public.teams th on th.id = m.home_team_id
    left join public.teams ta on ta.id = m.away_team_id
    left join public.seasons s on s.id = m.season_id
    left join public.leagues lg on lg.id = s.league_id
   order by o.at desc;
end $$;

revoke all on function public.ai_usage_list(timestamptz, timestamptz) from public, anon;
grant execute on function public.ai_usage_list(timestamptz, timestamptz) to authenticated;

select public.ai_sync_season_flags();
commit;
notify pgrst, 'reload schema';
