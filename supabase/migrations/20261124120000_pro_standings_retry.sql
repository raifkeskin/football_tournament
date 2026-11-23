-- Puan durumu: tablosu olmayan lig (football-data ara sıra 404 veriyor,
-- ör. Şampiyonlar Ligi) 1 saat yerine 10 dakikada bir yeniden denenir.
CREATE OR REPLACE FUNCTION public.pro_standings_tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  c_final constant text[] := array['FT','AET','PEN'];
  v_key text;
  v_leagues jsonb;
  v_json jsonb;
  v_last timestamptz;
  v_new bigint;
  r record;
begin
  -- 1) Gelen yanıtlar.
  for r in
    select q.id, q.league_id, resp.status_code, resp.content
      from public.pro_standings_requests q
      join net._http_response resp on resp.id = q.id
     where not q.processed
  loop
    update public.pro_standings_requests set processed = true where id = r.id;
    if r.status_code is distinct from 200 then
      raise warning 'pro_standings: lig % durum %', r.league_id, r.status_code;
      continue;
    end if;
    begin
      v_json := r.content::jsonb;
    exception when others then
      continue;
    end;
    perform public.pro_standings_store(r.league_id, v_json);
  end loop;
  update public.pro_standings_requests set processed = true
   where not processed and created_at < now() - interval '10 minutes';
  delete from public.pro_standings_requests where created_at < now() - interval '7 days';

  -- 2) Yeni istekler.
  select value into v_key from public.app_private_settings where key = 'footballdata_key';
  if coalesce(v_key, '') = '' then
    return;
  end if;
  select value into v_leagues from public.app_settings where key = 'pro_standings_leagues';
  if v_leagues is null or jsonb_typeof(v_leagues) <> 'object' then
    return;
  end if;
  for r in select k::int as league_id, v as code from jsonb_each_text(v_leagues) e(k, v)
  loop
    select max(created_at) into v_last
      from public.pro_standings_requests where league_id = r.league_id;
    if v_last is null
       or v_last < now() - interval '24 hours'
       or not exists (select 1 from public.pro_standings where league_id = r.league_id)
          and v_last < now() - interval '10 minutes'
       or (v_last < now() - interval '30 minutes'
           and exists (select 1 from public.pro_matches m
                        where m.league_id = r.league_id
                          and m.status = any(c_final)
                          and m.kickoff + interval '110 minutes' > now() - interval '3 hours'
                          and m.kickoff + interval '100 minutes' < now())) then
      select net.http_get(
        url := 'https://api.football-data.org/v4/competitions/' || r.code || '/standings',
        headers := jsonb_build_object('X-Auth-Token', v_key),
        timeout_milliseconds := 20000) into v_new;
      insert into public.pro_standings_requests (id, league_id) values (v_new, r.league_id);
    end if;
  end loop;
exception when others then
  raise warning 'pro_standings_tick: %', sqlerrm;
end;
$function$;
