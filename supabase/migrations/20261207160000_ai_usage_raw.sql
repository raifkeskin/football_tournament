-- Yapay Zekâ Yönetimi › İşler: kalem bazında kullanım ve detay.
-- Ham kayıtlar (yalnız admin); gruplama uygulamada yapılır.
-- Her satırın TL karşılığı işlem günündeki kurla (cost_try / usd_try).
-- Geri alma: drop function public.ai_usage_raw(timestamptz, timestamptz, uuid);

create or replace function public.ai_usage_raw(
  p_from timestamptz,
  p_to timestamptz,
  p_league_id uuid default null
)
returns table (
  id uuid,
  at timestamptz,
  purpose text,
  model text,
  match_id uuid,
  home_name text,
  away_name text,
  season_name text,
  video_tokens integer,
  output_tokens integer,
  cost_usd numeric,
  cost_try numeric,
  usd_try numeric
)
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.';
  end if;
  return query
  select l.id, l.created_at, l.purpose::text, l.model::text, l.match_id,
         th.name::text, ta.name::text, s.name::text,
         l.video_tokens::integer, l.output_tokens::integer,
         round(l.cost_usd, 5), round(l.cost_try, 2), l.usd_try
    from public.ai_usage_log l
    left join public.matches m on m.id = l.match_id
    left join public.seasons s on s.id = m.season_id
    left join public.teams th on th.id = m.home_team_id
    left join public.teams ta on ta.id = m.away_team_id
   where (p_from is null or l.created_at >= p_from)
     and (p_to is null or l.created_at < p_to)
     and (p_league_id is null or s.league_id = p_league_id)
   order by l.created_at desc;
end $$;

revoke all on function public.ai_usage_raw(timestamptz, timestamptz, uuid) from public, anon;
grant execute on function public.ai_usage_raw(timestamptz, timestamptz, uuid) to authenticated;
