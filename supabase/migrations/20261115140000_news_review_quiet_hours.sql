-- Haber onayı bildirimi 22:00–10:00 (İstanbul) arasında gönderilmez.
-- Gece hazırlanan maç sonucu haberi (editör maçtan 7 saat sonra yazar)
-- sabah 10:00'da yetkililere bildirilir; onay süresi bildirimden itibaren
-- 1 saat olur. Bildirimi gitmemiş haber kendiliğinden yayınlanmaz.

alter table public.news add column if not exists review_pushed_at timestamptz;

-- Şu an bekleyen haberler için bildirim zaten gitti.
update public.news
   set review_pushed_at = coalesce(created_at, now())
 where pending_until is not null and review_pushed_at is null;

create or replace function public.push_quiet_now()
returns boolean
language sql
stable
set search_path = ''
as $$
  select extract(hour from now() at time zone 'Europe/Istanbul') not between 10 and 21
$$;

-- Onay bildirimi: alıcılar admin + kurucu + bölge sorumlusu. Alıcı yoksa ya
-- da lig sessizse de "gönderildi" işaretlenir (yayın beklemesin).
create or replace function public._news_review_push(p_news_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  n public.news%rowtype;
  v_league uuid;
  v_name text;
  v_ids uuid[];
  v_title text;
begin
  select * into n from public.news where id = p_news_id;
  if n.id is null or n.pending_until is null or coalesce(n.is_published, false) then
    return;
  end if;
  update public.news set review_pushed_at = now() where id = n.id;
  select s.league_id, l.name into v_league, v_name
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = n.season_id;
  if v_league is null or public.league_push_muted(v_league) then
    return;
  end if;
  select array_agg(distinct u) into v_ids from (
    select a.user_id as u from public.admins a
    union select o.user_id from public.league_owners o
      where o.league_id = v_league
    union select ro.user_id from public.region_owners ro
      join public.season_regions r on r.id = ro.region_id
     where r.season_id = n.season_id
       and (n.region_id is null or r.id = n.region_id)
  ) x where u is not null;
  v_title := case n.auto_kind
    when 'week_results' then 'Hafta özeti onayını bekliyor'
    else 'Maç sonucu haberi onayını bekliyor' end;
  perform public.push_send(
    v_ids,
    coalesce(v_name, 'Turnuva') || ' · ' || v_title,
    left(split_part(coalesce(n.content, ''), E'\n', 1), 90)
      || ' · Manşeti düzenleyip yayınla. Onaylanmazsa saat '
      || to_char(n.pending_until at time zone 'Europe/Istanbul', 'HH24:MI')
      || ' olunca kendiliğinden yayınlanır.',
    '/',
    'newsreview-' || n.id
  );
end;
$$;

revoke all on function public._news_review_push(uuid) from public, anon, authenticated;

create or replace function public.news_review_notify()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.pending_until is null or coalesce(new.is_published, false) then
    return new;
  end if;
  -- Sessiz saatte bekler; 10:00'da publish_due_news gönderir.
  if public.push_quiet_now() then
    return new;
  end if;
  perform public._news_review_push(new.id);
  return new;
end;
$$;

-- Her 5 dakikada (news-auto-publish): sessiz saat bittiyse bekleyen onay
-- bildirimlerini gönder (onay süresi en az 1 saat), sonra süresi dolanları
-- yayınla. Bildirimi gitmemiş haber yayınlanmaz.
create or replace function public.publish_due_news()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
begin
  if not public.push_quiet_now() then
    for r in
      select n.id from public.news n
       where n.pending_until is not null
         and n.review_pushed_at is null
         and not n.is_published
         and not n.auto_hidden
    loop
      update public.news
         set pending_until = greatest(pending_until, now() + interval '1 hour')
       where id = r.id;
      perform public._news_review_push(r.id);
    end loop;
  end if;

  update public.news n
     set is_published = true
   where n.pending_until is not null
     and n.pending_until <= now()
     and n.review_pushed_at is not null
     and not n.is_published
     and not n.auto_hidden
     and (n.auto_kind <> 'match_result'
          or exists (select 1 from public.matches m
                      where m.id = n.match_id and m.status = 'finished'
                        and m.deleted_at is null));
end;
$$;
