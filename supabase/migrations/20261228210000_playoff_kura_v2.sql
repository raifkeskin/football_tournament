-- Play-Off canlı kurası v2.
--
-- * Kart Torbası: her torbada takım çekilince kartı da (P1–P4, Ç1–Ç4, YF1–YF2)
--   kurayla belli olur; hiçbir torba kartlara sırayla dolmaz.
-- * Torbalar tek tek dolar: 'fill' yalnız sıradaki topun torbasını doldurur
--   (önce 1. Torba'nın tamamı çekilir, sonra 2. Torba).
-- * Planlı gerçek kura: playoff_kura_schedule ile saat verilir (durum
--   'scheduled'); saatinde yetkili 'begin' ile başlatır. Sonuç başlatınca
--   (o anki sıralamayla) kilitlenir.
-- * Gerçek kurayı sezonu görebilen herkes izler (audience 'all', web'de
--   girişsiz); prova yalnız yetkililerde.
-- * Duyuru haberi (planlanınca), başlarken bildirim, bitince sonuç haberi.
-- * playoff_kura_upcoming (ana sayfa bandı), playoff_kura_public (turnuva
--   sitesi bandı).
--
-- Eski sürümler bu fonksiyonları kullanmaz; haberler normal duyuru olarak
-- (bağlantıyla) görünür.

alter table public.playoff_live_draws
  add column if not exists scheduled_at timestamptz,
  add column if not exists started_at timestamptz,
  add column if not exists news_id uuid;

alter table public.playoff_live_draws drop constraint if exists playoff_live_draws_status_check;
alter table public.playoff_live_draws add constraint playoff_live_draws_status_check
  check (status in ('scheduled', 'live', 'done', 'cancelled'));

-- Kura haberleri: auto_kind 'playoff_kura' (bildirim tetiklemez).
alter table public.news drop constraint if exists news_auto_kind_check;
alter table public.news add constraint news_auto_kind_check
  check (auto_kind = any (array['match_result', 'week_results', 'instagram',
    'match_preview', 'day_preview', 'goal_of_week', 'player_of_week',
    'team_of_week', 'week_awards', 'interviews', 'video', 'poll', 'transfer',
    'playoff_kura']));

create index if not exists playoff_live_draws_open_idx
  on public.playoff_live_draws (season_id) where status in ('scheduled', 'live');

-- ---------------------------------------------------------------------------
-- Görünüm: her torbada kart da kurayla ('card' = 'random').
-- ---------------------------------------------------------------------------
create or replace function public.playoff_kura__config(b public.playoff_brackets)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  def jsonb := b.definition;
  v_labels jsonb := case when jsonb_typeof(b.answers -> 'labels') = 'object'
                         then b.answers -> 'labels' else '{}'::jsonb end;
  v_dates jsonb := case when jsonb_typeof(b.answers -> 'dates') = 'object'
                        then b.answers -> 'dates' else '{}'::jsonb end;
  v_palette text[] := array['#6bbf59', '#9b87e0', '#2ea8e0', '#e5393a',
                            '#f59e0b', '#ec4899', '#14b8a6', '#94a3b8'];
  v_teams jsonb;
  v_pools jsonb := '[]'::jsonb;
  v_ties jsonb;
  v_league jsonb;
  v_slots jsonb;
  n int := 0;
  pk text;
  pv jsonb;
  lo int;
  hi int;
begin
  select coalesce(jsonb_object_agg(t.id, jsonb_strip_nulls(jsonb_build_object(
           'name', t.name,
           'short', nullif(trim(coalesce(t.short_name, '')), ''),
           'logo', nullif(trim(coalesce(t.logo_url, '')), '')))), '{}'::jsonb)
    into v_teams
    from public.teams t
   where t.id::text in (select jsonb_array_elements_text(b.ranking));

  for pk, pv in
    select key, value from jsonb_each(def -> 'pools')
     where jsonb_array_length(value -> 'members') > 1
       and value ->> 'kind' in ('draw', 'blind')
     order by (value ->> 'stage')::int, key
  loop
    n := n + 1;
    select min((m ->> 'seed')::int), max((m ->> 'seed')::int) into lo, hi
      from jsonb_array_elements(pv -> 'members') m;
    select jsonb_agg(jsonb_build_object(
             'tie', x ->> 'code', 'side', sd, 'pos', (x -> sd ->> 'pos')::int,
             'src', x -> sd ->> 'label')
           order by (x -> sd ->> 'pos')::int)
      into v_slots
      from jsonb_array_elements(def -> 'ties') x, unnest(array['h', 'a']) sd
     where x -> sd ->> 'pool' = pk;
    v_pools := v_pools || jsonb_build_array(jsonb_build_object(
      'code', pk,
      'stage', (pv ->> 'stage')::int,
      'no', n,
      'color', v_palette[1 + (n - 1) % cardinality(v_palette)],
      'lo', lo,
      'hi', hi,
      -- Kart Torbası: her torbada kart da kurayla.
      'card', 'random',
      'members', (select jsonb_agg(jsonb_build_object(
                           'idx', o - 1,
                           'seed', (m ->> 'seed')::int,
                           'team_id', b.ranking ->> ((m ->> 'seed')::int - 1))
                         order by o)
                    from jsonb_array_elements(pv -> 'members') with ordinality q(m, o)),
      'slots', coalesce(v_slots, '[]'::jsonb)));
  end loop;

  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'code', x ->> 'code',
           'label', coalesce(nullif(trim(v_labels ->> (x ->> 'code')), ''), x ->> 'code'),
           'stage', (x ->> 'stage')::int,
           'y', x -> 'y',
           'date', nullif(trim(v_dates ->> (x ->> 'code')), ''),
           'third', x -> 'third',
           'h', x -> 'h',
           'a', x -> 'a'))
         order by (x ->> 'stage')::int, (x ->> 'y')::numeric)
    into v_ties
    from jsonb_array_elements(def -> 'ties') x;

  select jsonb_strip_nulls(jsonb_build_object(
           'name', l.name, 'logo', nullif(trim(coalesce(l.logo_url, '')), '')))
    into v_league
    from public.leagues l where l.id = b.league_id;

  return jsonb_build_object(
    'v', 2,
    'name', b.name,
    'league', v_league,
    'ranked', coalesce((def ->> 'ranked')::boolean, true),
    'rows', def -> 'rows',
    'stages', def -> 'stages',
    'ties', coalesce(v_ties, '[]'::jsonb),
    'pools', v_pools,
    'ranking', b.ranking,
    'teams', v_teams);
end;
$$;

-- Sonuç (gizli): torbalar tur sırasıyla; her torbada takımlar ve kartlar
-- ayrı ayrı karıştırılır. {steps: [{pool}], plan: [{idx, tie, side, pos}]}.
create or replace function public.playoff_kura__plan(p_cfg jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path to ''
as $$
declare
  v_steps jsonb := '[]'::jsonb;
  v_plan jsonb := '[]'::jsonb;
  v_mem int[];
  v_slot jsonb[];
  pv jsonb;
  i int;
begin
  for pv in
    select p from jsonb_array_elements(p_cfg -> 'pools') p
     order by (p ->> 'stage')::int, (p ->> 'no')::int
  loop
    select array_agg((m ->> 'idx')::int order by random())
      into v_mem
      from jsonb_array_elements(pv -> 'members') m;
    select array_agg(s order by random()) into v_slot
      from jsonb_array_elements(pv -> 'slots') s;
    if coalesce(cardinality(v_slot), 0) <> coalesce(cardinality(v_mem), 0)
       or coalesce(cardinality(v_mem), 0) = 0 then
      raise exception 'Torba % ile kart sayısı tutmuyor.', pv ->> 'code';
    end if;
    for i in 1..cardinality(v_mem) loop
      v_steps := v_steps || jsonb_build_array(jsonb_build_object('pool', pv ->> 'code'));
      v_plan := v_plan || jsonb_build_array(jsonb_build_object(
        'idx', v_mem[i],
        'tie', v_slot[i] ->> 'tie',
        'side', v_slot[i] ->> 'side',
        'pos', (v_slot[i] ->> 'pos')::int));
    end loop;
  end loop;
  return jsonb_build_object('steps', v_steps, 'plan', v_plan);
end;
$$;

-- Durum: planlanan saat / başlama anı da gider.
create or replace function public.playoff_kura__state(
  d public.playoff_live_draws, p_config boolean
)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', d.id,
    'bracket_id', d.bracket_id,
    'season_id', d.season_id,
    'mode', d.mode,
    'status', d.status,
    'audience', d.audience,
    'seq', d.seq,
    'step', d.step,
    'total', jsonb_array_length(d.config -> 'steps'),
    'filled', d.filled,
    'scheduled_at', d.scheduled_at,
    'started_at', d.started_at,
    'revealed', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'i', o - 1,
               'pool', d.config -> 'steps' -> (o::int - 1) ->> 'pool',
               'idx', (p ->> 'idx')::int,
               'tie', p ->> 'tie',
               'side', p ->> 'side') order by o), '[]'::jsonb)
        from jsonb_array_elements(d.plan) with ordinality q(p, o)
       where o <= d.step),
    'updated_at', d.updated_at,
    'config', case when p_config then d.config end));
$$;

-- "28 Aralık Pazartesi · 17:45" (İstanbul saati).
create or replace function public.playoff_kura__when(p_at timestamptz)
returns text
language sql
immutable
set search_path to ''
as $$
  select extract(day from x)::int || ' '
         || (array['Ocak','Şubat','Mart','Nisan','Mayıs','Haziran','Temmuz',
                   'Ağustos','Eylül','Ekim','Kasım','Aralık'])[extract(month from x)::int]
         || ' '
         || (array['Pazartesi','Salı','Çarşamba','Perşembe','Cuma','Cumartesi',
                   'Pazar'])[extract(isodow from x)::int]
         || ' · ' || to_char(x, 'HH24:MI')
    from (select p_at at time zone 'Europe/Istanbul' as x) q;
$$;

-- Kura haberleri: 'schedule' (duyuru; varsa güncellenir), 'live', 'cancel',
-- 'done' (eşleşmeler, ayrı haber). Bildirim tetiklenmez (auto_kind dolu).
create or replace function public.playoff_kura__news(d public.playoff_live_draws, p_kind text)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_name text := coalesce(d.config ->> 'name', 'Play-Off');
  v_link text := 'https://yonetim.ligmasasi.com/kura/' || d.id;
  v_head text;
  v_body text;
  v_id uuid;
  v_lines text := '';
  v_stage int := 0;
  t jsonb;
  v_h text;
  v_a text;
begin
  if d.mode <> 'real' then
    return;
  end if;
  if p_kind = 'schedule' then
    v_head := 'Canlı Kura: ' || v_name;
    v_body := v_name || ' kurası canlı çekilecek.' || E'\n'
              || 'Kura saati: ' || public.playoff_kura__when(d.scheduled_at) || E'\n'
              || 'Kurayı uygulamadan ya da web''den canlı izleyebilirsiniz.';
    if d.news_id is not null
       and exists (select 1 from public.news where id = d.news_id) then
      update public.news
         set headline = v_head, content = v_head || E'\n' || v_body,
             is_published = true, link_url = v_link, updated_at = now()
       where id = d.news_id;
    else
      insert into public.news (season_id, headline, content, is_published,
                               auto_kind, link_url)
      values (d.season_id, v_head, v_head || E'\n' || v_body, true,
              'playoff_kura', v_link)
      returning id into v_id;
      update public.playoff_live_draws set news_id = v_id where id = d.id;
    end if;
  elsif p_kind = 'live' then
    if d.news_id is null then
      return;
    end if;
    v_head := 'Canlı Kura Başladı: ' || v_name;
    update public.news
       set headline = v_head,
           content = v_head || E'\n' || v_name
                     || ' kurası şu an canlı. İzlemek için bağlantıyı açın.',
           updated_at = now()
     where id = d.news_id;
  elsif p_kind = 'cancel' then
    if d.news_id is not null then
      update public.news set is_published = false, updated_at = now()
       where id = d.news_id;
    end if;
  elsif p_kind = 'done' then
    -- Eşleşmeler: kurayla dolan kartlar (iki tarafı galip olan kartlar hariç).
    for t in
      select x from jsonb_array_elements(d.config -> 'ties') x
       where (x -> 'h' ->> 't' = 'pool' or x -> 'a' ->> 't' = 'pool')
       order by (x ->> 'stage')::int, (x ->> 'y')::numeric
    loop
      if (t ->> 'stage')::int <> v_stage then
        v_stage := (t ->> 'stage')::int;
        v_lines := v_lines || E'\n' || upper(replace(replace(coalesce(
          (select s ->> 'name' from jsonb_array_elements(d.config -> 'stages') s
            where (s ->> 'no')::int = v_stage), v_stage || '. Tur'), 'i', 'İ'), 'ı', 'I')) || E'\n';
      end if;
      select coalesce(max(case
               when src ->> 't' = 'pool' then (
                 select tm.name from jsonb_array_elements(d.plan) p
                   join jsonb_array_elements(d.config -> 'pools') pl
                     on pl ->> 'code' = src ->> 'pool'
                   join jsonb_array_elements(pl -> 'members') mm
                     on (mm ->> 'idx')::int = (p ->> 'idx')::int
                   join public.teams tm on tm.id::text = mm ->> 'team_id'
                  where p ->> 'tie' = t ->> 'code' and p ->> 'side' = sd
                  limit 1)
               when src ->> 't' = 'seed' then (
                 select tm.name from public.teams tm
                  where tm.id::text = d.config -> 'ranking' ->> ((src ->> 'seed')::int - 1))
               when src ->> 't' = 'win' then coalesce(
                 (select x2 ->> 'label' from jsonb_array_elements(d.config -> 'ties') x2
                   where x2 ->> 'code' = src ->> 'tie'), src ->> 'tie') || ' galibi'
             end), '?')
        into v_h
        from (select t -> 'h' as src, 'h' as sd) q;
      select coalesce(max(case
               when src ->> 't' = 'pool' then (
                 select tm.name from jsonb_array_elements(d.plan) p
                   join jsonb_array_elements(d.config -> 'pools') pl
                     on pl ->> 'code' = src ->> 'pool'
                   join jsonb_array_elements(pl -> 'members') mm
                     on (mm ->> 'idx')::int = (p ->> 'idx')::int
                   join public.teams tm on tm.id::text = mm ->> 'team_id'
                  where p ->> 'tie' = t ->> 'code' and p ->> 'side' = sd
                  limit 1)
               when src ->> 't' = 'seed' then (
                 select tm.name from public.teams tm
                  where tm.id::text = d.config -> 'ranking' ->> ((src ->> 'seed')::int - 1))
               when src ->> 't' = 'win' then coalesce(
                 (select x2 ->> 'label' from jsonb_array_elements(d.config -> 'ties') x2
                   where x2 ->> 'code' = src ->> 'tie'), src ->> 'tie') || ' galibi'
             end), '?')
        into v_a
        from (select t -> 'a' as src, 'a' as sd) q;
      v_lines := v_lines || (t ->> 'label') || ': ' || v_h || ' – ' || v_a || E'\n';
    end loop;
    v_head := v_name || ' Kurası Çekildi';
    insert into public.news (season_id, headline, content, is_published,
                             auto_kind, link_url)
    values (d.season_id, v_head,
            v_head || E'\n' || 'Canlı kurada eşleşmeler belli oldu.' || E'\n'
              || rtrim(v_lines, E'\n'),
            true, 'playoff_kura', v_link);
    if d.news_id is not null then
      update public.news set is_published = false, updated_at = now()
       where id = d.news_id;
    end if;
  end if;
exception when others then
  raise warning 'playoff kura haberi: %', sqlerrm;
end;
$$;

-- Kura başladı bildirimi: sezonun futbolcuları / sorumluları / yetkilileri
-- ve turnuvayı takip edenler (haber bildirimi ayarına göre; sessiz saat).
create or replace function public.playoff_kura__push(d public.playoff_live_draws)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_league uuid;
  v_lname text;
  v_ids uuid[];
  v_push uuid[];
begin
  if d.mode <> 'real' then
    return;
  end if;
  select s.league_id, l.name into v_league, v_lname
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = d.season_id;
  if v_league is null or public.league_push_muted(v_league) then
    return;
  end if;
  with members as (
    select p.auth_uid as uid
      from public.season_team_players stp
      join public.players p on p.id = stp.player_id
     where stp.season_id = d.season_id and stp.is_active
    union
    select tm.user_id from public.team_managers tm where tm.season_id = d.season_id
  ),
  staff as (
    select o.user_id as uid from public.league_owners o where o.league_id = v_league
    union
    select ro.user_id from public.region_owners ro
      join public.season_regions r on r.id = ro.region_id
     where r.season_id = d.season_id
  ),
  fans as (
    select f.user_id as uid from public.league_followers f where f.league_id = v_league
    union
    select fl.user_id from public.followed_leagues fl where fl.league_id = v_league
    union
    select ft.user_id from public.followed_teams ft where ft.league_id = v_league
    union
    select uf.user_id from public.user_follows uf where uf.league_id = v_league
  ),
  inapp as (
    select uid from members union select uid from staff union select uid from fans
  ),
  push as (
    select x.uid from (select uid from members union select uid from staff) x
      left join public.notification_prefs np on np.user_id = x.uid
     where coalesce(np.k_news, 'region') <> 'off'
    union
    select fa.uid from fans fa
      join public.notification_prefs np on np.user_id = fa.uid
     where coalesce(np.k_news, 'off') <> 'off'
  )
  select (select array_agg(distinct uid) from inapp where uid is not null),
         (select array_agg(distinct uid) from push where uid is not null)
    into v_ids, v_push;
  v_push := public.push_quiet_keep(v_push, v_league);
  perform public.push_send_split(
    v_ids, v_push,
    coalesce(v_lname, 'Turnuva') || ' · Canlı kura başladı',
    coalesce(d.config ->> 'name', 'Play-Off') || ' kurası şu an canlı. İzlemek için dokunun.',
    '/',
    'kura-' || d.id);
exception when others then
  raise warning 'playoff kura bildirimi: %', sqlerrm;
end;
$$;

revoke all on function public.playoff_kura__plan(jsonb) from public, anon, authenticated;
revoke all on function public.playoff_kura__news(public.playoff_live_draws, text) from public, anon, authenticated;
revoke all on function public.playoff_kura__push(public.playoff_live_draws) from public, anon, authenticated;
revoke all on function public.playoff_kura__state(public.playoff_live_draws, boolean) from public, anon, authenticated;
revoke all on function public.playoff_kura__config(public.playoff_brackets) from public, anon, authenticated;

-- Süren provaları kapatır (yeni prova / gerçek kura başlarken).
create or replace function public.playoff_kura__close_provas(p_bracket uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  d public.playoff_live_draws;
begin
  for d in
    update public.playoff_live_draws
       set status = 'cancelled', seq = seq + 1, updated_at = now(), ended_at = now()
     where bracket_id = p_bracket and status = 'live' and mode = 'prova'
    returning *
  loop
    perform public.playoff_kura__send(d);
  end loop;
end;
$$;
revoke all on function public.playoff_kura__close_provas(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Yetkili
-- ---------------------------------------------------------------------------

-- Hemen başlayan kura (prova ya da planlanmamış gerçek kura).
create or replace function public.playoff_kura_start(p_bracket uuid, p_mode text default 'prova')
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets := public.playoff__own(p_bracket);
  v_mode text := coalesce(nullif(p_mode, ''), 'prova');
  v_cfg jsonb;
  v_p jsonb;
  d public.playoff_live_draws;
begin
  if v_mode not in ('prova', 'real') then
    raise exception 'Kura türü hatalı.';
  end if;
  if jsonb_array_length(b.ranking) <> (b.definition ->> 'teams')::int then
    raise exception 'Sıralama eksik: önce takımları sıralayın.';
  end if;
  v_cfg := public.playoff_kura__config(b);
  if jsonb_array_length(v_cfg -> 'pools') = 0 then
    raise exception 'Bu ağaçta kura çekilecek torba yok.';
  end if;
  if v_mode = 'real' and b.draws <> '{}'::jsonb then
    raise exception 'Bu ağacın kurası çekildi; gerçek kura için önce kurayı sıfırlayın.';
  end if;
  if exists (select 1 from public.playoff_live_draws
              where bracket_id = p_bracket and mode = 'real' and status = 'live') then
    raise exception 'Bu ağacın gerçek kurası sürüyor.';
  end if;
  if v_mode = 'real' and exists (select 1 from public.playoff_live_draws
                                  where bracket_id = p_bracket and status = 'scheduled') then
    raise exception 'Bu ağaç için planlı kura var; kurayı kura ekranından başlatın.';
  end if;
  perform public.playoff_kura__close_provas(p_bracket);

  v_p := public.playoff_kura__plan(v_cfg);
  insert into public.playoff_live_draws (bracket_id, season_id, mode, audience,
                                         config, plan, started_at)
  values (b.id, b.season_id, v_mode,
          case when v_mode = 'real' then 'all' else 'staff' end,
          v_cfg || jsonb_build_object('steps', v_p -> 'steps'), v_p -> 'plan', now())
  returning * into d;
  insert into public.playoff_draw_log (bracket_id, action, payload)
  values (b.id, 'live_draw_start', jsonb_build_object('kura', d.id, 'mode', v_mode));
  if v_mode = 'real' then
    perform public.playoff_kura__push(d);
  end if;
  perform public.playoff_kura__send(d);
  return public.playoff_kura__state(d, true);
end;
$$;

-- Gerçek kurayı saate planlar (varsa saati değiştirir). Duyuru haberi düşer.
create or replace function public.playoff_kura_schedule(p_bracket uuid, p_at timestamptz)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets := public.playoff__own(p_bracket);
  v_cfg jsonb;
  d public.playoff_live_draws;
begin
  if p_at is null or p_at < now() then
    raise exception 'Kura saati ileri bir zaman olmalı.';
  end if;
  if b.draws <> '{}'::jsonb then
    raise exception 'Bu ağacın kurası çekildi; önce kurayı sıfırlayın.';
  end if;
  if exists (select 1 from public.playoff_live_draws
              where bracket_id = p_bracket and mode = 'real' and status = 'live') then
    raise exception 'Bu ağacın gerçek kurası sürüyor.';
  end if;
  v_cfg := public.playoff_kura__config(b);
  if jsonb_array_length(v_cfg -> 'pools') = 0 then
    raise exception 'Bu ağaçta kura çekilecek torba yok.';
  end if;
  -- Adım sayısı (gösterim için); sonuç başlatınca yeniden çekilir.
  v_cfg := v_cfg || jsonb_build_object('steps', public.playoff_kura__plan(v_cfg) -> 'steps');

  select * into d from public.playoff_live_draws
   where bracket_id = p_bracket and status = 'scheduled'
   order by created_at desc limit 1
   for update;
  if found then
    update public.playoff_live_draws
       set scheduled_at = p_at, config = v_cfg, seq = seq + 1, updated_at = now()
     where id = d.id
    returning * into d;
  else
    insert into public.playoff_live_draws (bracket_id, season_id, mode, status,
                                           audience, config, plan, scheduled_at)
    values (b.id, b.season_id, 'real', 'scheduled', 'all', v_cfg, '[]'::jsonb, p_at)
    returning * into d;
  end if;
  insert into public.playoff_draw_log (bracket_id, action, payload)
  values (b.id, 'live_draw_schedule', jsonb_build_object('kura', d.id, 'at', p_at));
  perform public.playoff_kura__news(d, 'schedule');
  select * into d from public.playoff_live_draws where id = d.id;
  perform public.playoff_kura__send(d);
  return public.playoff_kura__state(d, true);
end;
$$;

-- Bir adım: 'begin' (planlı kurayı başlat), 'fill' (sıradaki topun torbası
-- küreye), 'draw' (sıradaki top), 'cancel'.
create or replace function public.playoff_kura_act(p_id uuid, p_action text, p_seq int default null)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  d public.playoff_live_draws;
  b public.playoff_brackets;
  v_total int;
  v_pool text;
  v_cfg jsonb;
  v_p jsonb;
  pv jsonb;
  v_order int[];
begin
  select * into d from public.playoff_live_draws where id = p_id for update;
  if not found then
    raise exception 'Kura bulunamadı.';
  end if;
  if not public.owns_season(d.season_id) then
    raise exception 'Kurayı yalnızca admin veya turnuva sahibi yönetebilir.'
      using errcode = '42501';
  end if;
  if p_seq is not null and p_seq <> d.seq then
    raise exception 'Kura başka bir ekrandan ilerletildi; ekran güncellendi.'
      using errcode = 'P0409';
  end if;

  if p_action = 'cancel' then
    if d.status not in ('scheduled', 'live') then
      raise exception 'Kura bitti.';
    end if;
    update public.playoff_live_draws
       set status = 'cancelled', seq = seq + 1, updated_at = now(), ended_at = now()
     where id = p_id
    returning * into d;
    insert into public.playoff_draw_log (bracket_id, action, payload)
    values (d.bracket_id, 'live_draw_cancel', jsonb_build_object('kura', d.id, 'step', d.step));
    perform public.playoff_kura__news(d, 'cancel');
    perform public.playoff_kura__send(d);
    return public.playoff_kura__state(d, false);
  end if;

  if p_action = 'begin' then
    if d.status <> 'scheduled' then
      raise exception 'Kura zaten başladı.' using errcode = 'P0409';
    end if;
    b := public.playoff__own(d.bracket_id);
    if jsonb_array_length(b.ranking) <> (b.definition ->> 'teams')::int then
      raise exception 'Sıralama eksik: önce takımları sıralayın.';
    end if;
    if b.draws <> '{}'::jsonb then
      raise exception 'Bu ağacın kurası çekildi; önce kurayı sıfırlayın.';
    end if;
    perform public.playoff_kura__close_provas(d.bracket_id);
    -- Sonuç şimdi (güncel sıralamayla) kilitlenir.
    v_cfg := public.playoff_kura__config(b);
    v_p := public.playoff_kura__plan(v_cfg);
    update public.playoff_live_draws
       set config = v_cfg || jsonb_build_object('steps', v_p -> 'steps'),
           plan = v_p -> 'plan', status = 'live', step = 0, filled = '[]'::jsonb,
           started_at = now(), seq = seq + 1, updated_at = now()
     where id = p_id
    returning * into d;
    insert into public.playoff_draw_log (bracket_id, action, payload)
    values (d.bracket_id, 'live_draw_start', jsonb_build_object('kura', d.id, 'mode', d.mode));
    perform public.playoff_kura__news(d, 'live');
    perform public.playoff_kura__push(d);
    perform public.playoff_kura__send(d);
    -- Görünüm (güncel sıralama) değişmiş olabilir: yetkiliye tam durum.
    return public.playoff_kura__state(d, true);
  end if;

  if d.status <> 'live' then
    raise exception 'Kura bitti.';
  end if;
  v_total := jsonb_array_length(d.config -> 'steps');
  if d.step >= v_total then
    raise exception 'Kura bitti.';
  end if;
  -- Sıradaki topun torbası (torbalar tek tek dolar).
  v_pool := d.config -> 'steps' -> d.step ->> 'pool';

  if p_action = 'fill' then
    if d.filled ? v_pool then
      raise exception 'Torba zaten dolu.' using errcode = 'P0409';
    end if;
    update public.playoff_live_draws
       set filled = filled || jsonb_build_array(v_pool),
           seq = seq + 1, updated_at = now()
     where id = p_id
    returning * into d;
  elsif p_action = 'draw' then
    if not d.filled ? v_pool then
      raise exception 'Önce torba doldurulmalı.' using errcode = 'P0409';
    end if;
    update public.playoff_live_draws
       set step = step + 1, seq = seq + 1, updated_at = now(),
           status = case when step + 1 >= v_total then 'done' else status end,
           ended_at = case when step + 1 >= v_total then now() end
     where id = p_id
    returning * into d;
    -- Gerçek kura: son topta tüm torbalar ağaca yazılır (aynı işlemde).
    if d.status = 'done' and d.mode = 'real' then
      for pv in select p from jsonb_array_elements(d.config -> 'pools') p
                 order by (p ->> 'stage')::int, (p ->> 'no')::int loop
        select array_agg((q.p ->> 'idx')::int order by (q.p ->> 'pos')::int)
          into v_order
          from jsonb_array_elements(d.plan) with ordinality q(p, o)
         where d.config -> 'steps' -> (q.o::int - 1) ->> 'pool' = pv ->> 'code';
        perform public.playoff_draw(d.bracket_id, pv ->> 'code', v_order);
      end loop;
      insert into public.playoff_draw_log (bracket_id, action, payload)
      values (d.bracket_id, 'live_draw_done', jsonb_build_object('kura', d.id));
      perform public.playoff_kura__news(d, 'done');
    end if;
  else
    raise exception 'Bilinmeyen kura adımı.';
  end if;

  perform public.playoff_kura__send(d);
  return public.playoff_kura__state(d, false);
end;
$$;

-- ---------------------------------------------------------------------------
-- İzleyici
-- ---------------------------------------------------------------------------

-- Bir kuranın kısa özeti (bantlar).
create or replace function public.playoff_kura__brief(d public.playoff_live_draws)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', d.id,
    'bracket_id', d.bracket_id,
    'season_id', d.season_id,
    'name', d.config ->> 'name',
    'league', d.config -> 'league' ->> 'name',
    'league_logo', d.config -> 'league' ->> 'logo',
    'mode', d.mode,
    'status', d.status,
    'scheduled_at', d.scheduled_at,
    'step', d.step,
    'total', jsonb_array_length(d.config -> 'steps')));
$$;
revoke all on function public.playoff_kura__brief(public.playoff_live_draws) from public, anon, authenticated;

-- Sezonda planlı / süren kuralar (Play-Off sekmesindeki bant).
create or replace function public.playoff_kura_live(p_season uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(public.playoff_kura__brief(d)
                            order by (d.status = 'live') desc, d.created_at desc), '[]'::jsonb)
    from public.playoff_live_draws d
   where d.season_id = p_season
     and (d.status = 'live'
          or (d.status = 'scheduled' and d.scheduled_at > now() - interval '1 day'))
     and public.playoff_kura_can_view(d.id);
$$;

-- Turnuvada planlı / süren kuralar (ana sayfa bandı).
create or replace function public.playoff_kura_upcoming(p_league uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(public.playoff_kura__brief(d)
                            order by (d.status = 'live') desc, d.scheduled_at, d.created_at desc),
                  '[]'::jsonb)
    from public.playoff_live_draws d
    join public.seasons s on s.id = d.season_id and s.deleted_at is null
   where s.league_id = p_league
     and (d.status = 'live'
          or (d.status = 'scheduled' and d.scheduled_at > now() - interval '1 day'))
     and public.playoff_kura_can_view(d.id);
$$;

-- Turnuva sitesi (/t/<slug>): herkese açık planlı / süren gerçek kuralar.
create or replace function public.playoff_kura_public(p_slug text)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(public.playoff_kura__brief(d)
                            order by (d.status = 'live') desc, d.scheduled_at), '[]'::jsonb)
    from public.leagues l
    join public.seasons s on s.league_id = l.id and s.deleted_at is null
    join public.playoff_live_draws d on d.season_id = s.id
   where l.site_slug = lower(trim(coalesce(p_slug, '')))
     and d.audience = 'all'
     and (d.status = 'live'
          or (d.status = 'scheduled' and d.scheduled_at > now() - interval '1 day'))
     and public.can_view_season(d.season_id);
$$;

-- Web kura merkezi: ağaçlar, son kura ve planlı / süren gerçek kura.
create or replace function public.playoff_kura_brackets()
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', b.id,
           'name', b.name,
           'status', b.status,
           'season_id', b.season_id,
           'season', s.name,
           'league', l.name,
           'league_logo', l.logo_url,
           'drawn', b.draws <> '{}'::jsonb,
           'ranked', jsonb_array_length(b.ranking) = (b.definition ->> 'teams')::int,
           'kura', (select jsonb_build_object(
                             'id', d.id, 'mode', d.mode, 'status', d.status,
                             'step', d.step,
                             'total', jsonb_array_length(d.config -> 'steps'),
                             'scheduled_at', d.scheduled_at,
                             'created_at', d.created_at)
                      from public.playoff_live_draws d
                     where d.bracket_id = b.id
                     order by d.created_at desc limit 1),
           'planned', (select jsonb_build_object(
                                'id', d.id, 'status', d.status,
                                'step', d.step,
                                'total', jsonb_array_length(d.config -> 'steps'),
                                'scheduled_at', d.scheduled_at)
                         from public.playoff_live_draws d
                        where d.bracket_id = b.id and d.mode = 'real'
                          and d.status in ('scheduled', 'live')
                        order by d.created_at desc limit 1))
         order by b.created_at desc), '[]'::jsonb)
    from public.playoff_brackets b
    join public.seasons s on s.id = b.season_id
    left join public.leagues l on l.id = s.league_id
   where auth.uid() is not null
     and public.owns_season(b.season_id)
     and exists (select 1 from jsonb_each(b.definition -> 'pools') p
                  where jsonb_array_length(p.value -> 'members') > 1
                    and p.value ->> 'kind' in ('draw', 'blind'));
$$;

revoke all on function public.playoff_kura_schedule(uuid, timestamptz) from public, anon;
grant execute on function public.playoff_kura_schedule(uuid, timestamptz) to authenticated;
grant execute on function public.playoff_kura_upcoming(uuid) to anon, authenticated;
grant execute on function public.playoff_kura_public(text) to anon, authenticated;
grant execute on function public.playoff_kura_live(uuid) to anon, authenticated;
