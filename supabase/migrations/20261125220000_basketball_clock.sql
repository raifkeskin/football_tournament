-- Basketbol maç saati (yalnız basketbol tabloları; futbol ve eski sürümler
-- etkilenmez). Geri alma: supabase/manual/rollback_20261125220000_basketball_clock.sql
--   * basket_match_meta.clock_ms: son ayarda kalan süre (ms); null = çeyrek
--     tam süresi.
--   * basket_match_meta.clock_running_since: saat çalışıyorsa başladığı an
--     (sunucu saati); null = durmuş. Kalan = clock_ms - (now - since).
--   * basket_season_rules.foul_stops_clock: faul girilince saat dursun.
--   * basket_clock_set(): saati kurar / başlatır / durdurur (sunucu saatiyle).
--   * basket_now(): sunucu saati (izleyicinin saat farkı için).

alter table public.basket_match_meta
  add column if not exists clock_ms integer check (clock_ms is null or clock_ms >= 0),
  add column if not exists clock_running_since timestamptz;

alter table public.basket_season_rules
  add column if not exists foul_stops_clock boolean not null default true;

create or replace function public.basket_clock_set(
  p_match_id uuid, p_ms integer, p_run boolean
) returns jsonb
language sql
security invoker
set search_path = public
as $$
  insert into public.basket_match_meta (match_id, clock_ms, clock_running_since)
  values (p_match_id, greatest(p_ms, 0), case when p_run then now() end)
  on conflict (match_id) do update
     set clock_ms = excluded.clock_ms,
         clock_running_since = excluded.clock_running_since,
         updated_at = now()
  returning jsonb_build_object(
    'clock_ms', clock_ms,
    'clock_running_since', clock_running_since,
    'server_now', now()
  );
$$;

revoke all on function public.basket_clock_set(uuid, integer, boolean) from public;
grant execute on function public.basket_clock_set(uuid, integer, boolean) to authenticated;

create or replace function public.basket_now() returns timestamptz
language sql stable
as $$ select now() $$;

grant execute on function public.basket_now() to anon, authenticated;
