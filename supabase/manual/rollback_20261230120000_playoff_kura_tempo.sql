-- Geri alma: 20261230120000_playoff_kura_tempo
-- Otomatik kura eski temposuna döner: zamanlayıcı 6 sn'de bir, adımlar arası
-- en az 17 sn (~18 sn); tick kayıt temizleme işi ve tempo fonksiyonu kalkar.
begin;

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
            or (status = 'live' and updated_at <= now() - interval '17 seconds'))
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

select cron.schedule('playoff-kura-tick', '6 seconds', 'select public.playoff_kura_tick()');
select cron.unschedule('playoff-kura-tick-log');
drop function if exists public.playoff_kura__pace(jsonb, jsonb, integer, jsonb);

commit;
