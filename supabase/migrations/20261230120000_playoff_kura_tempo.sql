-- Canlı kura temposu: otomatik kurada top animasyonu ekranda bitince 3,5 sn
-- beklenip sonraki adım atılır; torbada son top kaldıysa 1,5 sn (çıkacak
-- takım belli). Bekleme son adımın türüne göre hesaplanır (torba doldurma
-- ~6,7 sn; top çekme ~8-12 sn animasyon: karıştırma, el, açılış, karta uçuş).
-- Önceki: 6 sn'de bir bakan zamanlayıcı, adımlar arası sabit ~18 sn.
-- Zamanlayıcı artık saniyede bir bakar; kayıtları 1 saatten eskiyse 10 dk'da
-- bir silinir. Elle yürütülen kuralar (gerçek kura dahil) etkilenmez.
-- Geri alma: supabase/manual/rollback_20261230120000_playoff_kura_tempo.sql

-- Son adımdan sonra beklenecek süre (ekrandaki animasyon + bekleme). Süreler
-- lib/features/tournament/kura/kura_screen.dart (_fillAnim, _drawAnim) ile
-- aynı tutulmalı.
create or replace function public.playoff_kura__pace(
  p_config jsonb, p_plan jsonb, p_step integer, p_filled jsonb)
 returns interval
 language plpgsql
 immutable
 set search_path to ''
as $function$
declare
  v_steps jsonb := coalesce(p_config -> 'steps', '[]'::jsonb);
  v_total int := jsonb_array_length(coalesce(p_config -> 'steps', '[]'::jsonb));
  v_pool text;      -- sıradaki adımın torbası
  v_prev text;      -- son çekilen topun torbası
  v_ready boolean;  -- sıradaki adımın torbası dolu mu
  v_tie text;       -- son çekilen topun kartı
  v_last boolean;   -- son çekilen top torbasının son topuydu (karıştırılmadı)
  v_done boolean;   -- kart bu topla tamamlandı (maç kartı gösterildi)
  v_members int;
  v_anim int;       -- son adımın ekrandaki animasyonu (ms)
  v_gap int;        -- animasyondan sonra bekleme (ms)
begin
  if p_step >= v_total then
    return interval '0';
  end if;
  v_pool := v_steps -> p_step ->> 'pool';
  v_ready := coalesce(p_filled ? v_pool, false);
  -- Kura yeni başladı: ilk torba 5 sn sonra dolar.
  if p_step = 0 and not v_ready then
    return interval '5 seconds';
  end if;
  -- Sıradaki adım torba doldurmaysa ya da top torbadaki son top değilse
  -- 3,5 sn; son topsa 1,5 sn.
  v_gap := case
    when v_ready
     and (p_step + 1 >= v_total
          or (v_steps -> (p_step + 1) ->> 'pool') is distinct from v_pool)
      then 1500
    else 3500 end;
  v_prev := case when p_step > 0 then v_steps -> (p_step - 1) ->> 'pool' end;
  if v_ready and v_prev is distinct from v_pool then
    -- Son adım bu torbanın doldurulmasıydı: kaydırma + 1,5 sn + top başına
    -- 0,43 sn düşüş + 0,7 sn + karıştırma 1,8 sn + 0,45 sn.
    select count(*) into v_members
      from jsonb_array_elements(v_steps) e where e ->> 'pool' = v_pool;
    v_anim := 420 + 1500 + v_members * 430 + 700 + 1800 + 450 + 100;
  else
    -- Son adım top çekmeydi (adım p_step - 1).
    v_last := v_prev is distinct from v_pool;
    v_tie := coalesce(p_plan -> (p_step - 1) ->> 'tie',
                      v_steps -> (p_step - 1) ->> 'tie');
    v_done := not exists (
      select 1
        from jsonb_array_elements(coalesce(p_plan, '[]'::jsonb))
             with ordinality q(p, o)
       where o - 1 >= p_step and q.p ->> 'tie' = v_tie);
    v_anim := (case when v_last then 400 else 2700 end) -- karıştırma + durma
            + 1700                                       -- el topu alır
            + 1650                                       -- top ortaya gelir
            + 2700                                       -- açılır, yazılar söner
            + 470                                        -- kaydırma / kare payı
            + (case when v_done then 3470 else 1240 end); -- karta / ağaca uçuş
  end if;
  -- Zamanlayıcı saniyede bir baktığı için ortalama +0,5 sn gecikir.
  return make_interval(secs => (v_anim + v_gap - 300) / 1000.0);
end;
$function$;

revoke all on function public.playoff_kura__pace(jsonb, jsonb, integer, jsonb)
  from public, anon, authenticated;

create or replace function public.playoff_kura_tick()
 returns integer
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  d public.playoff_live_draws;
  v_act text;
  n int := 0;
begin
  for d in
    select * from public.playoff_live_draws
     where auto
       and ((status = 'scheduled' and scheduled_at <= now())
            or (status = 'live'
                and updated_at <= now() - public.playoff_kura__pace(config, plan, step, filled)))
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
$function$;

select cron.schedule('playoff-kura-tick', '1 seconds', 'select public.playoff_kura_tick()');

select cron.schedule('playoff-kura-tick-log', '*/10 * * * *', $cmd$
  delete from cron.job_run_details
   where jobid = (select jobid from cron.job where jobname = 'playoff-kura-tick')
     and start_time < now() - interval '1 hour'
$cmd$);
