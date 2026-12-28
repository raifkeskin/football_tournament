-- Gol videosu onayı listesi (Maç Masası › Onaylar, 2026-12-27).
-- Onay bekleyen gol kesiti olan maçlar; key_moments_pending'in gol karşılığı.
-- Yalnız maçı yönetebilen (owns_match) görür. Eski sürümler bu fonksiyonu çağırmaz.
create or replace function public.goal_clips_pending(p_league uuid)
returns jsonb
language sql
stable security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(to_jsonb(x) order by x.match_date desc nulls last, x.home), '[]'::jsonb)
    from (
      select m.id as match_id, m.match_date, m.home_score, m.away_score,
             coalesce(nullif(th.short_name, ''), th.name) as home,
             coalesce(nullif(ta.short_name, ''), ta.name) as away,
             th.logo_url as home_logo, ta.logo_url as away_logo,
             count(*) as pending
        from public.match_clips c
        join public.matches m on m.id = c.match_id
        join public.teams th on th.id = m.home_team_id
        join public.teams ta on ta.id = m.away_team_id
       where m.league_id = p_league
         and m.deleted_at is null
         and c.kind = 'goal'
         and c.status = 'pending'
         and public.owns_match(m.id)
       group by m.id, m.match_date, m.home_score, m.away_score,
                th.short_name, th.name, ta.short_name, ta.name, th.logo_url, ta.logo_url
    ) x
$$;

revoke all on function public.goal_clips_pending(uuid) from public, anon;
grant execute on function public.goal_clips_pending(uuid) to authenticated, service_role;
