-- Play-Off canlı kurası: planlı PROVA ve sunucunun kendiliğinden oynatması.
--
-- * playoff_kura_schedule(p_bracket, p_at, p_mode, p_auto): p_mode 'prova' =
--   yalnız yetkililer görür (audience staff), haber / bildirim yok, ağaca
--   yazılmaz. p_auto = saatinde sunucu başlatır ve adımları ~15 sn arayla
--   ilerletir (playoff_kura_tick, pg_cron 15 saniyede bir).
-- * Otomatik adım kurayı planlayanın (created_by) yetkisiyle atılır.
-- Geri alma: supabase/manual/rollback_20261228230000_playoff_kura_auto.sql

alter table public.playoff_live_draws
  add column if not exists auto boolean not null default false;

drop function if exists public.playoff_kura_schedule(uuid, timestamptz);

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
                                  where bracket_id = p_bracket and status = 'scheduled'
                                    and mode = 'real') then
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

create or replace function public.playoff_kura_schedule(
  p_bracket uuid, p_at timestamptz, p_mode text default 'real', p_auto boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets := public.playoff__own(p_bracket);
  v_cfg jsonb;
  v_mode text := coalesce(nullif(p_mode, ''), 'real');
  d public.playoff_live_draws;
begin
  if v_mode not in ('prova', 'real') then
    raise exception 'Kura türü hatalı.';
  end if;
  if p_at is null or p_at < now() then
    raise exception 'Kura saati ileri bir zaman olmalı.';
  end if;
  if v_mode = 'real' and b.draws <> '{}'::jsonb then
    raise exception 'Bu ağacın kurası çekildi; önce kurayı sıfırlayın.';
  end if;
  if v_mode = 'real' and exists (select 1 from public.playoff_live_draws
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
   where bracket_id = p_bracket and status = 'scheduled' and mode = v_mode
   order by created_at desc limit 1
   for update;
  if found then
    update public.playoff_live_draws
       set scheduled_at = p_at, config = v_cfg, auto = p_auto,
           seq = seq + 1, updated_at = now()
     where id = d.id
    returning * into d;
  else
    insert into public.playoff_live_draws (bracket_id, season_id, mode, status,
                                           audience, config, plan, scheduled_at, auto)
    values (b.id, b.season_id, v_mode, 'scheduled',
            case when v_mode = 'real' then 'all' else 'staff' end,
            v_cfg, '[]'::jsonb, p_at, p_auto)
    returning * into d;
  end if;
  insert into public.playoff_draw_log (bracket_id, action, payload)
  values (b.id, 'live_draw_schedule',
          jsonb_build_object('kura', d.id, 'at', p_at, 'mode', v_mode, 'auto', p_auto));
  perform public.playoff_kura__news(d, 'schedule');
  select * into d from public.playoff_live_draws where id = d.id;
  perform public.playoff_kura__send(d);
  return public.playoff_kura__state(d, true);
end;
$$;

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
    if d.mode = 'real' and b.draws <> '{}'::jsonb then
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

-- Otomatik kuralar: saati gelen planlıyı başlatır, sürenleri bir adım
-- ilerletir (son adımdan en az 12 sn sonra). Hata veren kura otomatikten
-- çıkar (yetkili elle sürdürür).
create or replace function public.playoff_kura_tick()
returns int
language plpgsql
security definer
set search_path to ''
as $$
declare
  d public.playoff_live_draws;
  v_act text;
  n int := 0;
begin
  for d in
    select * from public.playoff_live_draws
     where auto
       and ((status = 'scheduled' and scheduled_at <= now())
            or (status = 'live' and updated_at <= now() - interval '12 seconds'))
     order by created_at
  loop
    begin
      perform set_config('request.jwt.claim.sub', coalesce(d.created_by::text, ''), true);
      perform set_config('request.jwt.claims',
        json_build_object('sub', d.created_by, 'role', 'authenticated')::text, true);
      v_act := case
        when d.status = 'scheduled' then 'begin'
        when not d.filled ? (d.config -> 'steps' -> d.step ->> 'pool') then 'fill'
        else 'draw' end;
      perform public.playoff_kura_act(d.id, v_act, null);
      n := n + 1;
    exception when others then
      raise warning 'playoff kura otomatik adım (%): %', d.id, sqlerrm;
      update public.playoff_live_draws set auto = false where id = d.id;
    end;
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  return n;
end;
$$;
revoke all on function public.playoff_kura_tick() from public, anon, authenticated;

revoke all on function public.playoff_kura_schedule(uuid, timestamptz, text, boolean) from public, anon;
grant execute on function public.playoff_kura_schedule(uuid, timestamptz, text, boolean) to authenticated;

select cron.unschedule('playoff-kura-tick')
 where exists (select 1 from cron.job where jobname = 'playoff-kura-tick');
select cron.schedule('playoff-kura-tick', '15 seconds', 'select public.playoff_kura_tick()');
