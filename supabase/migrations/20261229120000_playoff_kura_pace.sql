-- Canlı kura senkronu: otomatik kurada adımlar arası ~18 sn (izleyici ekranları
-- animasyonu bitirip bekler; geride kalan olmaz). Zamanlayıcı 6 sn'de bir
-- bakar, son adımdan en az 17 sn geçmişse ilerletir. Planlı kura saatinde
-- (en geç 6 sn içinde) başlar. Durumda 'auto': sunucu yürütürken ekrandaki
-- "Otomatik Başlat" gizlenir (tek sürücü). Geri alma:
-- supabase/manual/rollback_20261229120000_playoff_kura_pace.sql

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

create or replace function public.playoff_kura__state(d public.playoff_live_draws, p_config boolean)
 returns jsonb
 language sql
 stable security definer
 set search_path to ''
as $function$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', d.id,
    'bracket_id', d.bracket_id,
    'season_id', d.season_id,
    'mode', d.mode,
    'status', d.status,
    'audience', d.audience,
    'auto', d.auto,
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
$function$;

select cron.schedule('playoff-kura-tick', '6 seconds', 'select public.playoff_kura_tick()');
