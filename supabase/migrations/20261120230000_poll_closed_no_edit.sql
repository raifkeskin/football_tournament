-- Kapanmış anket düzenlenemez (2026-11-20, kullanıcı kararı).
-- Anket kapanış zamanı geçince (ya da "Erken kapat" ile) kapanır; düzenleme
-- kapanışı ileri alıp anketi istemeden yeniden açabiliyordu. poll_publish
-- güncellemede kapanmış anketi reddeder; sunucuda olduğu için eski sürümlerde
-- de hemen geçerli (eski sürüm KAYDET'te bu mesajı gösterir). Gövdenin geri
-- kalanı 20261119200000_polls.sql ile aynı.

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
  -- Kapanmış anket düzenlenemez, yeniden de açılamaz (eski sürümler dahil).
  if p_news_id is not null and exists (
    select 1 from public.news n
     where n.id = p_news_id and n.auto_kind = 'poll'
       and not public.poll_is_open(n.auto_data)
  ) then
    raise exception 'Kapanmış anket düzenlenemez.';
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
