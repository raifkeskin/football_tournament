-- Haber yetkili araçları ve ayarlanabilir sessiz saat.
--
--  * Sessiz saat (maç dışı bildirimler): app_settings push_quiet_start /
--    push_quiet_end (İstanbul saati, 0-23). Varsayılan 00:00–10:00. Admin
--    panelinden sürüm gerekmeden değişir. Başlangıç = bitiş → sessiz saat yok.
--  * Haber yetkilileri (news_staff_ids): admin + kurucu + haberin bölgesinin
--    sorumlusu + haber bir maça bağlıysa iki takımın sorumluları.
--    app_settings news_staff_tools_all = false iken yalnız admin (deneme).
--  * Yeni yorum bildirimi: yayınlanan yorumlar haber başına toplanır, her
--    5 dakikada (publish_due_news) yetkililere tek bildirim gider (yorumu
--    yazan hariç); sessiz saatte bekler.
--  * Yorumlara 👍 / 👎 (news_comment_votes, sayılar news_comments'te).
--    app_settings news_comment_votes_enabled = false iken yalnız admin.
--  * Tribün tepkilerini kimin verdiği: news_reaction_people (yalnız haber
--    yetkilileri).

-- ---------------------------------------------------------------- sessiz saat

insert into public.app_settings (key, value) values
  ('push_quiet_start', '0'::jsonb),
  ('push_quiet_end', '10'::jsonb),
  ('news_staff_tools_all', 'false'::jsonb),
  ('news_comment_votes_enabled', 'false'::jsonb)
on conflict (key) do nothing;

create or replace function public.push_quiet_now()
returns boolean
language plpgsql
stable
set search_path = ''
as $$
declare
  v_s int;
  v_e int;
  v_h int := extract(hour from now() at time zone 'Europe/Istanbul')::int;
begin
  begin
    select (value #>> '{}')::int into v_s from public.app_settings where key = 'push_quiet_start';
    select (value #>> '{}')::int into v_e from public.app_settings where key = 'push_quiet_end';
  exception when others then
    v_s := null;
  end;
  v_s := coalesce(v_s, 0);
  v_e := coalesce(v_e, 10);
  if v_s = v_e then
    return false;
  elsif v_s < v_e then
    return v_h >= v_s and v_h < v_e;
  else
    return v_h >= v_s or v_h < v_e;
  end if;
end;
$$;

-- ---------------------------------------------------------- haber yetkilileri

create or replace function public.news_staff_ids(p_news_id uuid)
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  with n as (
    select n.id, n.season_id, n.region_id, n.match_id, s.league_id
      from public.news n
      left join public.seasons s on s.id = n.season_id
     where n.id = p_news_id
  ), allx as (
    select coalesce((select value from public.app_settings
                      where key = 'news_staff_tools_all'), 'false'::jsonb)
           = 'true'::jsonb as on_
  )
  select array_agg(distinct u) from (
    select a.user_id as u from public.admins a
    union
    select o.user_id from public.league_owners o, n, allx
     where allx.on_ and o.league_id = n.league_id
    union
    select ro.user_id from public.region_owners ro
      join public.season_regions r on r.id = ro.region_id, n, allx
     where allx.on_ and r.season_id = n.season_id
       and (n.region_id is null or r.id = n.region_id)
    union
    select tm.user_id from public.team_managers tm
      join public.matches m on tm.team_id in (m.home_team_id, m.away_team_id), n, allx
     where allx.on_ and m.id = n.match_id
       and (tm.season_id is null or tm.season_id = m.season_id)
  ) x where u is not null
$$;
revoke all on function public.news_staff_ids(uuid) from public, anon, authenticated;

-- Uygulama: bu haberde yetkili miyim (Tribün kişileri düğmesi için).
create or replace function public.news_is_staff(p_news_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null
     and auth.uid() = any(coalesce(public.news_staff_ids(p_news_id), '{}'))
$$;
revoke all on function public.news_is_staff(uuid) from public, anon;
grant execute on function public.news_is_staff(uuid) to authenticated;

-- ------------------------------------------------- tepkiyi kim verdi (Tribün)

create or replace function public.news_reaction_people(p_news_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.news_is_staff(p_news_id) then
    raise exception 'Yalnız haber yetkilileri görebilir.';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'slot', r.slot,
             'name', public.person_display_name(r.user_id),
             'team', (select t.name
                        from public.players p
                        join public.season_team_players stp
                          on stp.player_id = p.id and stp.is_active is not false
                        join public.teams t on t.id = stp.team_id
                        join public.news nn on nn.id = r.news_id
                       where p.auth_uid = r.user_id
                         and stp.season_id = nn.season_id
                       limit 1),
             'at', r.created_at)
           order by r.created_at desc)
      from public.news_reactions r
     where r.news_id = p_news_id), '[]'::jsonb);
end;
$$;
revoke all on function public.news_reaction_people(uuid) from public, anon;
grant execute on function public.news_reaction_people(uuid) to authenticated;

-- ------------------------------------------------------------ yorum 👍 / 👎

alter table public.news_comments
  add column if not exists up_count integer not null default 0,
  add column if not exists down_count integer not null default 0,
  add column if not exists notified_at timestamptz;

-- Mevcut yorumlar için bildirim gitmiş sayılır.
update public.news_comments set notified_at = coalesce(created_at, now())
 where notified_at is null;

create table if not exists public.news_comment_votes (
  comment_id uuid not null references public.news_comments(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  vote smallint not null check (vote in (-1, 1)),
  created_at timestamptz not null default now(),
  primary key (comment_id, user_id)
);
alter table public.news_comment_votes enable row level security;
drop policy if exists news_comment_votes_own on public.news_comment_votes;
create policy news_comment_votes_own on public.news_comment_votes
  for select to authenticated using (user_id = auth.uid());
grant select on public.news_comment_votes to authenticated;

create or replace function public.news_comment_votes_enabled()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_admin() or coalesce(
    (select value from public.app_settings where key = 'news_comment_votes_enabled'),
    'false'::jsonb) = 'true'::jsonb
$$;
grant execute on function public.news_comment_votes_enabled() to anon, authenticated;

-- Oy: aynı oya tekrar basmak geri alır. Döner: {up, down, my}.
create or replace function public.news_comment_vote(p_comment_id uuid, p_vote integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_old smallint;
  v_my smallint;
  c record;
begin
  if v_uid is null then
    raise exception 'Oy vermek için giriş yapın.';
  end if;
  if not public.news_comment_votes_enabled() then
    raise exception 'Bu özellik henüz açık değil.';
  end if;
  if p_vote not in (-1, 1) then
    raise exception 'Geçersiz oy.';
  end if;
  if not exists (select 1 from public.news_comments
                  where id = p_comment_id and status = 'published') then
    raise exception 'Yorum bulunamadı.';
  end if;
  select vote into v_old from public.news_comment_votes
   where comment_id = p_comment_id and user_id = v_uid;
  if v_old = p_vote then
    delete from public.news_comment_votes
     where comment_id = p_comment_id and user_id = v_uid;
    v_my := null;
  else
    insert into public.news_comment_votes (comment_id, user_id, vote)
    values (p_comment_id, v_uid, p_vote)
    on conflict (comment_id, user_id)
    do update set vote = excluded.vote, created_at = now();
    v_my := p_vote;
  end if;
  update public.news_comments nc
     set up_count = (select count(*) from public.news_comment_votes v
                      where v.comment_id = nc.id and v.vote = 1),
         down_count = (select count(*) from public.news_comment_votes v
                        where v.comment_id = nc.id and v.vote = -1)
   where nc.id = p_comment_id
  returning up_count, down_count into c;
  return jsonb_build_object('up', c.up_count, 'down', c.down_count, 'my', v_my);
end;
$$;
revoke all on function public.news_comment_vote(uuid, integer) from public, anon;
grant execute on function public.news_comment_vote(uuid, integer) to authenticated;

-- ------------------------------------------------- yeni yorum bildirimi

create or replace function public.news_comment_digest()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
  v_ids uuid[];
  v_name text;
  v_league uuid;
  v_title text;
  v_body text;
  v_sent int := 0;
begin
  for r in
    select c.news_id,
           count(*) as n,
           array_agg(distinct c.user_id) as writers,
           (array_agg(c.author_name || ': ' || left(c.body, 80)
                      order by c.created_at desc))[1] as last_line,
           string_agg(distinct split_part(c.author_name, ' ', 1), ', ') as names
      from public.news_comments c
     where c.notified_at is null and c.status = 'published'
     group by c.news_id
  loop
    update public.news_comments set notified_at = now()
     where news_id = r.news_id and notified_at is null and status = 'published';

    select s.league_id, l.name,
           coalesce(nullif(btrim(n.headline), ''),
                    split_part(coalesce(n.content, ''), E'\n', 1))
      into v_league, v_name, v_title
      from public.news n
      left join public.seasons s on s.id = n.season_id
      left join public.leagues l on l.id = s.league_id
     where n.id = r.news_id;
    if v_league is not null and public.league_push_muted(v_league) then
      continue;
    end if;

    select array_agg(u) into v_ids
      from unnest(coalesce(public.news_staff_ids(r.news_id), '{}')) u
     where not (u = any(r.writers));
    if v_ids is null or cardinality(v_ids) = 0 then
      continue;
    end if;

    v_body := case when r.n = 1
      then r.last_line
      else r.n || ' yeni yorum · ' || r.names end;
    perform public.push_send(
      v_ids,
      coalesce(v_name, 'Turnuva') || ' · Habere yorum: '
        || left(coalesce(v_title, ''), 60),
      v_body,
      '/',
      'news-' || r.news_id
    );
    v_sent := v_sent + 1;
  end loop;
  return v_sent;
end;
$$;
revoke all on function public.news_comment_digest() from public, anon, authenticated;

-- Her 5 dakikada (news-auto-publish): sessiz saat değilse yorum bildirimi.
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
    perform public.news_comment_digest();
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
