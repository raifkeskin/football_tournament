-- Profesyonel maç detayı: gelmiş detay yanıtı açılışta hemen işlenir (tick
-- beklenmez); yolda istek varken 'pending' döner, ekran bekleyip yeniler.
-- Önceden bitmiş maçta ekran bir dakikaya kadar canlıdaki eski kaydı
-- gösteriyor, ikinci açılışta beklemeyi de bırakıyordu.
CREATE OR REPLACE FUNCTION public.pro_match_detail(p_fixture_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  c_live constant text[] := array['1H','2H','HT','ET','BT','P','LIVE','SUSP','INT'];
  v_m public.pro_matches;
  v_d public.pro_match_details;
  v_key text;
  v_budget int;
  v_calls int;
  v_live_min int;
  v_start timestamptz := ((now() at time zone 'Europe/Istanbul')::date)::timestamp
                         at time zone 'Europe/Istanbul';
  v_need boolean := false;
  v_new bigint;
  v_json jsonb;
  v_inflight boolean;
  r record;
begin
  -- Bu maçın gelmiş ama tick'i beklemeyen detay yanıtı hemen işlenir
  -- (bitmiş maç açılınca eski, canlıdaki kayıt dakikalarca kalmasın).
  for r in
    select q.id, resp.status_code, resp.content
      from public.pro_sync_requests q
      join net._http_response resp on resp.id = q.id
     where q.kind = 'detail' and q.fixture_id = p_fixture_id and not q.processed
  loop
    update public.pro_sync_requests set processed = true where id = r.id;
    continue when r.status_code is distinct from 200;
    begin
      v_json := r.content::jsonb;
    exception when others then
      continue;
    end;
    continue when jsonb_typeof(v_json -> 'errors') = 'object'
                  and v_json -> 'errors' <> '{}'::jsonb;
    if jsonb_array_length(coalesce(v_json -> 'response', '[]'::jsonb)) > 0 then
      insert into public.pro_match_details (fixture_id, data, fetched_at)
      values (p_fixture_id, public.pro_fill_stats(v_json -> 'response' -> 0), now())
      on conflict (fixture_id) do update
        set data = excluded.data, fetched_at = excluded.fetched_at;
      perform public.pro_upsert_fixtures(v_json -> 'response', true,
        array[(v_json #>> '{response,0,league,id}')::int]);
    end if;
  end loop;

  select * into v_m from public.pro_matches where fixture_id = p_fixture_id;
  if not found then
    return null;
  end if;
  select * into v_d from public.pro_match_details where fixture_id = p_fixture_id;
  v_live_min := greatest(1, coalesce((select (value #>> '{}')::int from public.app_settings
                                       where key = 'pro_detail_live_min'), 5));
  if v_m.status = any(c_live) then
    v_need := v_d.fixture_id is null or v_d.fetched_at < now() - make_interval(mins => v_live_min);
  elsif v_m.status in ('FT', 'AET', 'PEN') then
    -- Bitmiş maç: bitişten sonra bir kez yeterli.
    v_need := v_d.fixture_id is null or v_d.fetched_at < v_m.updated_at - interval '1 minute';
  elsif v_m.kickoff < now() + interval '75 minutes' and v_m.kickoff > now() - interval '3 hours' then
    -- Kadrolar maçtan yaklaşık 1 saat önce açıklanır.
    v_need := v_d.fixture_id is null or v_d.fetched_at < now() - interval '15 minutes';
  end if;
  -- Yolda olan istek: yenisi açılmaz ama ekran beklediğini bilir.
  v_inflight := exists (select 1 from public.pro_sync_requests
                         where kind = 'detail' and fixture_id = p_fixture_id
                           and not processed
                           and created_at > now() - interval '90 seconds');
  if v_need and (v_inflight or exists (select 1 from public.pro_sync_requests
                         where kind = 'detail' and fixture_id = p_fixture_id
                           and created_at > now() - interval '90 seconds')) then
    v_need := false;
  end if;
  if v_need then
    select value into v_key from public.app_private_settings where key = 'apifootball_key';
    v_budget := coalesce((select (value #>> '{}')::int from public.app_settings
                           where key = 'pro_daily_budget'), 85);
    select count(*) into v_calls from public.pro_sync_requests where created_at >= v_start;
    -- Canlı skor ve bitiş skorları için 12 istek ayrılır.
    if coalesce(v_key, '') <> '' and v_calls < v_budget - 12 then
      select net.http_get(
        url := 'https://v3.football.api-sports.io/fixtures?id=' || p_fixture_id,
        headers := jsonb_build_object('x-apisports-key', v_key),
        timeout_milliseconds := 20000) into v_new;
      insert into public.pro_sync_requests (id, kind, fixture_id)
      values (v_new, 'detail', p_fixture_id);
    else
      v_need := false;
    end if;
  end if;
  return jsonb_build_object(
    'data', v_d.data,
    'fetched_at', v_d.fetched_at,
    'pending', v_need or v_inflight);
end;
$function$;
