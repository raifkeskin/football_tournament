-- Maç özeti onayı (2026-12-22, kullanıcı): Mac özeti hazırlar (tools/goal_clips/mac_ozeti.py --isle)
-- → onay bekler, bildirim admin + kurucu başkan + bölge sorumlusuna. Yönetim Paneli › Bekleyen
-- Onaylar › Maç özeti onayı: izler, onaylar ya da önemli an(lar)ı çıkarıp yeniden oluşturur
-- (çıkarılan an reddedilir; Mac ~6 dk'da yeniden hazırlar, yine onaya düşer).
-- Kullanıcılara görünmez: yalnız onaylı + YouTube'a yüklenmiş (youtube_id) özet ileride gösterilecek.
-- Geri alma: supabase/manual/rollback_20261222230000_match_summaries.sql

create table if not exists public.match_summaries (
  match_id     uuid primary key references public.matches(id) on delete cascade,
  status       text not null default 'pending'
               check (status in ('pending', 'regenerate', 'approved')),
  video_url    text,                          -- inceleme kopyası (720p, clips/summaries/)
  duration_sec numeric,
  items        jsonb not null default '[]'::jsonb,   -- [{tur, dk, yazi, ids[]}] özetteki sırayla
  excluded     uuid[] not null default '{}',  -- onay ekranında çıkarılan anlar
  youtube_id   text,                          -- onaydan sonra YouTube (kanal hazır olunca)
  error        text,
  requested_by uuid,
  reviewed_by  uuid,
  reviewed_at  timestamptz,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

alter table public.match_summaries enable row level security;
revoke all on public.match_summaries from anon, authenticated;

-- Onaylayabilen: admin, turnuvanın kurucu başkanı, maçın bölge sorumlusu.
create or replace function public.match_summary_can_review(p_match uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select public.is_admin()
      or exists (select 1 from public.matches m
                   join public.league_owners lo on lo.league_id = m.league_id
                  where m.id = p_match and lo.user_id = auth.uid())
      or exists (select 1 from public.matches m
                   join public.groups g on g.id = m.group_id
                   join public.region_owners ro on ro.region_id = g.region_id
                  where m.id = p_match and ro.user_id = auth.uid())
$$;

-- Onay bekleyen (ya da yeniden hazırlanan) özetler: seçili turnuva, yetki alanı.
create or replace function public.match_summaries_pending(p_league uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(to_jsonb(x) order by x.match_date desc nulls last, x.home), '[]'::jsonb)
    from (
      select s.match_id, s.status, s.video_url, s.duration_sec, s.items, s.error, s.updated_at,
             m.match_date, m.home_score, m.away_score,
             coalesce(nullif(th.short_name, ''), th.name) as home,
             coalesce(nullif(ta.short_name, ''), ta.name) as away,
             th.logo_url as home_logo, ta.logo_url as away_logo
        from public.match_summaries s
        join public.matches m on m.id = s.match_id
        join public.teams th on th.id = m.home_team_id
        join public.teams ta on ta.id = m.away_team_id
       where m.league_id = p_league
         and s.status in ('pending', 'regenerate')
         and public.match_summary_can_review(s.match_id)
    ) x
$$;

create or replace function public.match_summary_approve(p_match uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  if not public.match_summary_can_review(p_match) then
    raise exception 'Bu maçın özetini onaylama yetkiniz yok.';
  end if;
  update public.match_summaries
     set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now(), updated_at = now()
   where match_id = p_match and status = 'pending';
  if not found then
    raise exception 'Özet onay beklemiyor (yeniden hazırlanıyor ya da onaylanmış).';
  end if;
end;
$$;

-- Seçilen önemli anlar reddedilir ve özetten çıkarılır; Mac özeti yeniden hazırlar.
-- Goller çıkarılamaz (goller eksiksiz olmalı).
create or replace function public.match_summary_regenerate(p_match uuid, p_exclude uuid[])
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  if not public.match_summary_can_review(p_match) then
    raise exception 'Bu maçın özetini değiştirme yetkiniz yok.';
  end if;
  if coalesce(cardinality(p_exclude), 0) = 0 then
    raise exception 'Çıkarılacak an seçilmedi.';
  end if;
  update public.match_summaries
     set status = 'regenerate',
         excluded = (select coalesce(array_agg(distinct u), '{}') from unnest(excluded || p_exclude) u),
         requested_by = auth.uid(), error = null, updated_at = now()
   where match_id = p_match and status = 'pending';
  if not found then
    raise exception 'Özet onay beklemiyor (yeniden hazırlanıyor ya da onaylanmış).';
  end if;
  update public.match_clips
     set status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now()
   where match_id = p_match and kind <> 'goal' and id = any(p_exclude);
end;
$$;

-- Mac özet hazır olunca çağırır: admin + kurucu başkan + bölge sorumlusu (uygulama içi + telefon).
create or replace function public.match_summary_notify(p_match uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_users uuid[];
  v_title text;
begin
  select array_agg(distinct u) into v_users from (
    select a.user_id as u from public.admins a where a.user_id is not null
    union
    select lo.user_id from public.matches m
      join public.league_owners lo on lo.league_id = m.league_id
     where m.id = p_match
    union
    select ro.user_id from public.matches m
      join public.groups g on g.id = m.group_id
      join public.region_owners ro on ro.region_id = g.region_id
     where m.id = p_match
  ) x;
  if v_users is null then
    return;
  end if;
  select coalesce(th.name, '') || ' ' || coalesce(m.home_score::text, '') || '-'
         || coalesce(m.away_score::text, '') || ' ' || coalesce(ta.name, '') into v_title
    from public.matches m
    left join public.teams th on th.id = m.home_team_id
    left join public.teams ta on ta.id = m.away_team_id
   where m.id = p_match;
  perform public.push_send(
    v_users,
    'Maç özeti onay bekliyor',
    coalesce(v_title, '') || ' · İzleyip onaylayın: Yönetim Paneli › Bekleyen Onaylar',
    '/',
    'summary-' || p_match
  );
end;
$$;

revoke all on function public.match_summary_can_review(uuid) from public, anon;
revoke all on function public.match_summaries_pending(uuid) from public, anon;
revoke all on function public.match_summary_approve(uuid) from public, anon;
revoke all on function public.match_summary_regenerate(uuid, uuid[]) from public, anon;
revoke all on function public.match_summary_notify(uuid) from public, anon, authenticated;
grant execute on function public.match_summary_can_review(uuid) to authenticated;
grant execute on function public.match_summaries_pending(uuid) to authenticated;
grant execute on function public.match_summary_approve(uuid) to authenticated;
grant execute on function public.match_summary_regenerate(uuid, uuid[]) to authenticated;
