-- Turnuva anketi (news.auto_kind = 'poll').
--
-- Sorumlu (kurucu / bölge sorumlusu) bir soru ve 2–5 seçenekle anket açar.
-- Türler: match / team / player / goal / other; yalnız 'other' serbest
-- metin, diğerleri turnuva kayıtlarından seçilir (seçimi uygulama yapar,
-- seçeneğin görünen verisi auto_data.options içinde saklanır).
-- Kapsam: hafta (week dolu) ya da sezon geneli (week null).
--
-- Oy: kayıtlı (anonim olmayan) herkes; admin oy veremez. Hesap başına tek
-- oy, anket kapanana dek değiştirilebilir. Sayılar news.poll'da
-- ({"1": n, "2": n, ...}); tetikleyici artırıp azaltır (yeniden saymaz).
--
-- Yeni özellik kapısı: polls_enabled (kapalıyken admin + polls_users deneme
-- listesi). Kapı okuma kuralında da var: kapalıyken anket haberi diğer
-- kullanıcılara (eski sürümler dahil) hiç gelmez.

-- ---------------------------------------------------------------------------
-- Kapı
-- ---------------------------------------------------------------------------
insert into public.app_settings (key, value)
values ('polls_enabled', 'false'::jsonb), ('polls_users', '[]'::jsonb)
on conflict (key) do nothing;

create or replace function public.polls_on()
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select public.is_admin()
      or public.app_flag('polls_enabled')
      or coalesce((
           select s.value ? auth.uid()::text
             from public.app_settings s where s.key = 'polls_users'
         ), false)
$$;

grant execute on function public.polls_on() to authenticated, anon;

-- ---------------------------------------------------------------------------
-- Haber türü
-- ---------------------------------------------------------------------------
alter table public.news drop constraint if exists news_auto_kind_check;
alter table public.news add constraint news_auto_kind_check check (
  auto_kind = any (array[
    'match_result', 'week_results', 'instagram', 'match_preview',
    'day_preview', 'goal_of_week', 'player_of_week', 'team_of_week',
    'week_awards', 'interviews', 'video', 'poll'
  ])
);

-- Kapı kapalıyken anket haberini yalnız admin, deneme listesi ve sezonun
-- sahibi görür (ek, kısıtlayıcı kural: diğer okuma kurallarıyla VE'lenir).
drop policy if exists news_read_poll_gate on public.news;
create policy news_read_poll_gate on public.news
  as restrictive
  for select
  using (
    auto_kind is distinct from 'poll'
    or (select public.polls_on())
    or season_id in (select public.rls_owned_season_ids())
  );

-- ---------------------------------------------------------------------------
-- Oylar
-- ---------------------------------------------------------------------------
create table if not exists public.poll_votes (
  news_id uuid not null references public.news (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  option_key text not null,
  created_at timestamptz not null default now(),
  primary key (news_id, user_id)
);

create index if not exists poll_votes_user_idx on public.poll_votes (user_id);

alter table public.poll_votes enable row level security;

drop policy if exists poll_votes_read on public.poll_votes;
create policy poll_votes_read on public.poll_votes
  for select
  using (user_id = (select auth.uid()));

revoke all on public.poll_votes from anon;
grant select on public.poll_votes to authenticated;

-- news.poll sayaçları: eklenen oy +1, silinen -1, değişen eskiden yeniye.
create or replace function public.poll_votes_sync()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_news uuid := coalesce(new.news_id, old.news_id);
  v_poll jsonb;
begin
  select coalesce(n.poll, '{}'::jsonb) into v_poll
    from public.news n where n.id = v_news for update;
  if v_poll is null then
    return null;
  end if;
  if tg_op in ('DELETE', 'UPDATE') then
    v_poll := jsonb_set(v_poll, array[old.option_key],
      to_jsonb(greatest(coalesce((v_poll ->> old.option_key)::int, 0) - 1, 0)));
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    v_poll := jsonb_set(v_poll, array[new.option_key],
      to_jsonb(coalesce((v_poll ->> new.option_key)::int, 0) + 1));
  end if;
  update public.news set poll = v_poll where id = v_news;
  return null;
end;
$$;

drop trigger if exists poll_votes_sync on public.poll_votes;
create trigger poll_votes_sync
  after insert or delete or update of option_key on public.poll_votes
  for each row execute function public.poll_votes_sync();

-- ---------------------------------------------------------------------------
-- Yardımcılar
-- ---------------------------------------------------------------------------

-- Anket açık mı (kapanış saati geçmedi).
create or replace function public.poll_is_open(p_data jsonb)
returns boolean
language sql
immutable
set search_path to ''
as $$
  select coalesce((p_data ->> 'closes_at')::timestamptz > now(), false)
$$;

-- Eski sürümlerin göreceği düz metin: soru, seçenekler, güncelleme notu.
create or replace function public._poll_content(p_data jsonb)
returns text
language sql
immutable
set search_path to ''
as $$
  select btrim(p_data ->> 'question') || E'\n\n' ||
         coalesce((
           select string_agg(
                    (o ->> 'key') || ') ' || btrim(o ->> 'label') ||
                    case when coalesce(btrim(o ->> 'sub'), '') <> ''
                         then ' · ' || btrim(o ->> 'sub') else '' end,
                    E'\n' order by (o ->> 'key'))
             from jsonb_array_elements(p_data -> 'options') o
         ), '') ||
         E'\n\nOy vermek için uygulamayı güncelleyin.'
$$;

-- Anket bildirimi: haber bildirimiyle aynı kitle (sezonun futbolcuları ve
-- takım sorumluları, sahipler, bölge sorumluları, takip edenler). Demo
-- turnuvalar push_send içinde atlanır; sessiz saatte gönderilmez.
create or replace function public._poll_push(p_news_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  n public.news%rowtype;
  v_ids uuid[];
  v_league uuid;
  v_name text;
begin
  if public.push_quiet_now() then
    return;
  end if;
  select * into n from public.news where id = p_news_id;
  if n.id is null then
    return;
  end if;
  select s.league_id, l.name into v_league, v_name
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = n.season_id;
  if v_league is null then
    return;
  end if;

  with members as (
    select p.auth_uid as uid, g.region_id
    from public.season_team_players stp
    join public.players p on p.id = stp.player_id
    left join public.season_teams st
      on st.season_id = stp.season_id and st.team_id = stp.team_id
    left join public.groups g on g.id = st.group_id
    where stp.season_id = n.season_id and stp.is_active
    union
    select tm.user_id, g.region_id
    from public.team_managers tm
    left join public.season_teams st
      on st.season_id = tm.season_id and st.team_id = tm.team_id
    left join public.groups g on g.id = st.group_id
    where tm.season_id = n.season_id
  ),
  ids as (
    select mb.uid from members mb
    left join public.notification_prefs np on np.user_id = mb.uid
    where n.region_id is null
       or mb.region_id = n.region_id
       or coalesce(np.k_news, 'region') = 'league'
    union
    select o.user_id from public.league_owners o where o.league_id = v_league
    union
    select ro.user_id from public.region_owners ro
    join public.season_regions r on r.id = ro.region_id
    where r.season_id = n.season_id
      and (n.region_id is null or r.id = n.region_id)
    union
    select f.user_id from public.league_followers f where f.league_id = v_league
    union
    select fl.user_id from public.followed_leagues fl where fl.league_id = v_league
    union
    select ft.user_id from public.followed_teams ft where ft.league_id = v_league
  )
  select array_agg(distinct uid) into v_ids from ids where uid is not null;

  perform public.push_send(
    v_ids,
    coalesce(v_name, 'Turnuva') || ' · Anket',
    left(btrim(n.auto_data ->> 'question'), 120) || ' Oyunu ver!',
    '/',
    'news-' || n.id
  );
exception when others then
  raise warning '_poll_push: %', sqlerrm;
end;
$$;

revoke all on function public._poll_push(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Yayınla / düzenle
-- ---------------------------------------------------------------------------
-- p_data: {type, scope, week, question, closes_at, options:[{key, label,
-- sub, ...}], ...}. p_news_id verilirse o anket güncellenir; oy verilmiş
-- ankette seçenekler değiştirilemez (soru ve kapanış değişebilir).
create or replace function public.poll_publish(
  p_season_id uuid,
  p_region_id uuid,
  p_data jsonb,
  p_notify boolean default false,
  p_news_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_id uuid;
  v_old public.news%rowtype;
  v_type text := p_data ->> 'type';
  v_scope text := coalesce(p_data ->> 'scope', 'week');
  v_week int := nullif(p_data ->> 'week', '')::int;
  v_q text := btrim(coalesce(p_data ->> 'question', ''));
  v_closes timestamptz;
  v_opts jsonb := coalesce(p_data -> 'options', '[]'::jsonb);
  v_n int;
  v_votes int := 0;
  v_data jsonb;
  v_league text;
  v_logo text;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısınız.';
  end if;
  if not public.polls_on() then
    raise exception 'Anket özelliği henüz açık değil.';
  end if;
  if not public.owns_news(p_season_id, p_region_id) then
    raise exception 'Bu turnuvada anket açma yetkiniz yok.';
  end if;
  if v_type is null or v_type not in ('match', 'team', 'player', 'goal', 'other') then
    raise exception 'Anket türü seçilmeli.';
  end if;
  if v_scope not in ('week', 'season') then
    raise exception 'Kapsam hafta ya da sezon olmalı.';
  end if;
  if v_scope = 'week' and (v_week is null or v_week < 1) then
    raise exception 'Hafta seçilmeli.';
  end if;
  if v_scope = 'season' then
    v_week := null;
  end if;
  if char_length(v_q) < 3 or char_length(v_q) > 140 then
    raise exception 'Soru 3–140 karakter olmalı.';
  end if;
  begin
    v_closes := (p_data ->> 'closes_at')::timestamptz;
  exception when others then
    v_closes := null;
  end;
  if v_closes is null then
    raise exception 'Kapanış zamanı seçilmeli.';
  end if;
  if jsonb_typeof(v_opts) <> 'array' then
    raise exception 'Seçenekler okunamadı.';
  end if;
  v_n := jsonb_array_length(v_opts);
  if v_n < 2 or v_n > 5 then
    raise exception 'Ankette 2–5 seçenek olmalı.';
  end if;
  if exists (
    select 1 from jsonb_array_elements(v_opts) o
     where coalesce(btrim(o ->> 'label'), '') = ''
        or char_length(btrim(o ->> 'label')) > 80
        or coalesce(o ->> 'key', '') not in ('1', '2', '3', '4', '5')
  ) then
    raise exception 'Her seçeneğin adı olmalı (en çok 80 karakter).';
  end if;
  if (select count(distinct o ->> 'key') from jsonb_array_elements(v_opts) o) <> v_n then
    raise exception 'Seçenekler yinelenemez.';
  end if;
  if v_type <> 'other' and (
    select count(distinct coalesce(o ->> 'event_id', o ->> 'player_id', o ->> 'team_id', o ->> 'match_id'))
      from jsonb_array_elements(v_opts) o
  ) <> v_n then
    raise exception 'Aynı kayıt iki kez seçenek olamaz.';
  end if;

  select l.name, l.logo_url into v_league, v_logo
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = p_season_id;

  v_data := p_data
    || jsonb_build_object(
         'v', 1,
         'type', v_type,
         'scope', v_scope,
         'week', v_week,
         'question', v_q,
         'closes_at', to_jsonb(v_closes),
         'league_name', coalesce(v_league, ''),
         'league_logo', coalesce(v_logo, ''));

  if p_news_id is not null then
    select * into v_old from public.news
     where id = p_news_id and auto_kind = 'poll';
    if v_old.id is null then
      raise exception 'Anket bulunamadı.';
    end if;
    if not public.owns_news(v_old.season_id, v_old.region_id) then
      raise exception 'Bu anketi düzenleme yetkiniz yok.';
    end if;
    select count(*) into v_votes from public.poll_votes where news_id = p_news_id;
    if v_votes > 0 and (
      select jsonb_agg(jsonb_build_object('k', o ->> 'key', 'l', btrim(o ->> 'label')) order by o ->> 'key')
        from jsonb_array_elements(v_old.auto_data -> 'options') o
    ) is distinct from (
      select jsonb_agg(jsonb_build_object('k', o ->> 'key', 'l', btrim(o ->> 'label')) order by o ->> 'key')
        from jsonb_array_elements(v_opts) o
    ) then
      raise exception 'Oy verilmiş ankette seçenekler değiştirilemez.';
    end if;
    update public.news set
      season_id = p_season_id,
      region_id = p_region_id,
      week = v_week,
      headline = v_q,
      content = public._poll_content(v_data),
      auto_data = v_data
    where id = p_news_id;
    return p_news_id;
  end if;

  if v_closes <= now() + interval '10 minutes' then
    raise exception 'Kapanış zamanı en az 10 dakika sonra olmalı.';
  end if;

  insert into public.news (
    season_id, region_id, week, auto_kind, headline, content,
    auto_data, poll, is_published
  ) values (
    p_season_id, p_region_id, v_week, 'poll', v_q,
    public._poll_content(v_data), v_data,
    (select jsonb_object_agg(o ->> 'key', 0) from jsonb_array_elements(v_opts) o),
    true
  ) returning id into v_id;

  if coalesce(p_notify, false) then
    perform public._poll_push(v_id);
  end if;
  return v_id;
end;
$$;

revoke all on function public.poll_publish(uuid, uuid, jsonb, boolean, uuid) from public, anon;
grant execute on function public.poll_publish(uuid, uuid, jsonb, boolean, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Oy ver
-- ---------------------------------------------------------------------------
create or replace function public.poll_vote(p_news_id uuid, p_option text)
returns text
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_uid uuid := auth.uid();
  n public.news%rowtype;
begin
  if v_uid is null
     or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'Oy vermek için kayıt olun ya da giriş yapın.';
  end if;
  if public.is_admin() then
    raise exception 'Admin hesabı ankette oy veremez.';
  end if;
  if not public.polls_on() then
    raise exception 'Anket özelliği henüz açık değil.';
  end if;
  select * into n from public.news where id = p_news_id and auto_kind = 'poll';
  if n.id is null or not coalesce(n.is_published, false) then
    raise exception 'Anket bulunamadı.';
  end if;
  if not public.poll_is_open(n.auto_data) then
    raise exception 'Anket kapandı.';
  end if;
  if not exists (
    select 1 from jsonb_array_elements(n.auto_data -> 'options') o
     where o ->> 'key' = p_option
  ) then
    raise exception 'Geçersiz seçim.';
  end if;
  insert into public.poll_votes (news_id, user_id, option_key)
  values (p_news_id, v_uid, p_option)
  on conflict (news_id, user_id)
  do update set option_key = excluded.option_key, created_at = now()
  where public.poll_votes.option_key is distinct from excluded.option_key;
  return p_option;
end;
$$;

revoke all on function public.poll_vote(uuid, text) from public, anon;
grant execute on function public.poll_vote(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Erken kapat
-- ---------------------------------------------------------------------------
create or replace function public.poll_close(p_news_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  n public.news%rowtype;
begin
  select * into n from public.news where id = p_news_id and auto_kind = 'poll';
  if n.id is null then
    raise exception 'Anket bulunamadı.';
  end if;
  if not public.owns_news(n.season_id, n.region_id) then
    raise exception 'Bu anketi kapatma yetkiniz yok.';
  end if;
  if not public.poll_is_open(n.auto_data) then
    return;
  end if;
  update public.news
     set auto_data = auto_data || jsonb_build_object(
           'closes_at', to_jsonb(now()), 'closed_early', true)
   where id = p_news_id;
end;
$$;

revoke all on function public.poll_close(uuid) from public, anon;
grant execute on function public.poll_close(uuid) to authenticated;
