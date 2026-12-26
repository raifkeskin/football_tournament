-- Yönetim Paneli › Bekleyen Onaylar › Önemli An Onayı (2026-12-26).
--
-- key_moments_pending(p_league): turnuvada onay bekleyen önemli anı olan
--   maçlar (Belirsiz işaretliler sayılmaz). Yetki: owns_match (anları
--   onaylayabilen admin / kurucu başkan / bölge sorumlusu).
-- key_moments_model_accuracy(p_limit): son p_limit elle verilen kararda
--   model puan seviyesine göre onay oranı (yüksek ≥85, orta 70-84, düşük <70).
--   "Kesit yanlış yerde" silmeleri modelin hatası sayılmaz. Yalnız onay
--   yetkisi olanlar okur (sayılar; kişisel veri yok).

create or replace function public.key_moments_pending(p_league uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(to_jsonb(x) order by x.match_date desc nulls last, x.home), '[]'::jsonb)
    from (
      select m.id as match_id, m.match_date, m.home_score, m.away_score,
             coalesce(nullif(th.short_name, ''), th.name) as home,
             coalesce(nullif(ta.short_name, ''), ta.name) as away,
             th.logo_url as home_logo, ta.logo_url as away_logo,
             count(*) filter (where c.review_label is distinct from 'unsure') as pending,
             count(*) filter (where c.review_label = 'unsure') as unsure
        from public.match_clips c
        join public.matches m on m.id = c.match_id
        join public.teams th on th.id = m.home_team_id
        join public.teams ta on ta.id = m.away_team_id
       where m.league_id = p_league
         and m.deleted_at is null
         and c.kind <> 'goal'
         and c.status = 'pending'
         and public.owns_match(m.id)
       group by m.id, m.match_date, m.home_score, m.away_score,
                th.short_name, th.name, ta.short_name, ta.name, th.logo_url, ta.logo_url
      having count(*) filter (where c.review_label is distinct from 'unsure') > 0
    ) x
$$;

create or replace function public.key_moments_model_accuracy(p_limit integer default 50)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  with yetki as (
    select public.is_admin()
        or exists (select 1 from public.league_owners lo where lo.user_id = auth.uid())
        or exists (select 1 from public.region_owners ro where ro.user_id = auth.uid()) as ok
  ), son as (
    select c.ai_score, c.status = 'approved' as onay
      from public.match_clips c
     where c.kind <> 'goal'
       and c.source = 'ai'
       and c.ai_score is not null
       and c.reviewed_by is not null
       and c.status in ('approved', 'rejected')
       and c.reject_reason is distinct from 'wrong_clip'
       and (select ok from yetki)
     order by c.reviewed_at desc nulls last
     limit greatest(1, least(coalesce(p_limit, 50), 500))
  )
  select case when (select ok from yetki) then jsonb_build_object(
           'n', count(*),
           'yuksek', count(*) filter (where ai_score >= 85),
           'yuksek_onay', count(*) filter (where ai_score >= 85 and onay),
           'orta', count(*) filter (where ai_score >= 70 and ai_score < 85),
           'orta_onay', count(*) filter (where ai_score >= 70 and ai_score < 85 and onay),
           'dusuk', count(*) filter (where ai_score < 70),
           'dusuk_onay', count(*) filter (where ai_score < 70 and onay)) end
    from son
$$;

revoke all on function public.key_moments_pending(uuid) from public, anon;
revoke all on function public.key_moments_model_accuracy(integer) from public, anon;
grant execute on function public.key_moments_pending(uuid) to authenticated, service_role;
grant execute on function public.key_moments_model_accuracy(integer) to authenticated, service_role;
