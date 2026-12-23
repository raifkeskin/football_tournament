-- Video freni: bu ayki trafik (normal ya da önbellekli) Supabase kotasının
-- %80'ine ulaşınca MP4 oynatma kapanır; gol/an videoları YouTube'dan (kaynak
-- yayın, ilgili saniye) oynar, MP4 doğrudan oynatan Haftanın Golleri şeridi
-- gizlenir. Önceki değerler video_brake kaydında saklanır; trafik %80'in
-- altına inince (yeni ay) kendiliğinden geri açılır. Adminler Telegram'dan
-- haber alır. Admin oynatması zaten anahtardan bağımsız (MP4 açık kalır).
-- Eski sürüm etkisi: yok (yalnız mevcut sunucu anahtarları değişir; MP4'ü
-- bilmeyen eski sürümler zaten YouTube oynatır).
--
-- Geri alma:
--   -- fren açıksa önce eski değerleri geri yaz:
--   update public.app_settings a set value = (b.value::jsonb -> 'prev' -> a.key)
--     from public.app_private_settings b
--    where b.key = 'video_brake' and (b.value::jsonb ->> 'on')::boolean
--      and b.value::jsonb -> 'prev' ? a.key;
--   delete from public.app_private_settings where key = 'video_brake';
--   -- sonra usage_alarm_check'i 20261103200000_usage_stats.sql'deki
--   -- tanımıyla yeniden oluştur.

create or replace function public.usage_alarm_check()
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  q jsonb := (select value from public.app_settings where key = 'usage_quotas');
  v_month timestamptz := date_trunc('month', now());
  v_tag text := to_char(now(), 'YYYYMM');
  r record;
  v_admins uuid[] := (select array_agg(user_id) from public.admins);
  v_pct numeric := 0;      -- trafik kalemlerinin en yükseği (%)
  v_brake jsonb := (select value::jsonb from public.app_private_settings
                     where key = 'video_brake');
  v_on boolean;
  v_prev jsonb;
begin
  for r in
    select 'egress' as k, 'Trafik' as label, (q ->> 'egress_gb')::numeric as quota,
           coalesce(sum(bytes) filter (where cache <> 'HIT'), 0) / 1e9 as used
      from public.usage_hourly where hour >= v_month
    union all
    select 'cached', 'Önbellekli trafik', (q ->> 'cached_egress_gb')::numeric,
           coalesce(sum(bytes) filter (where cache = 'HIT'), 0) / 1e9
      from public.usage_hourly where hour >= v_month
    union all
    select 'storage', 'Depolama', (q ->> 'storage_gb')::numeric,
           coalesce(sum((metadata ->> 'size')::bigint), 0) / 1e9
      from storage.objects
  loop
    if r.k in ('egress', 'cached') and r.quota > 0 then
      v_pct := greatest(v_pct, r.used / r.quota * 100);
    end if;
    if r.quota > 0 and r.used >= r.quota * 0.7
       and not exists (select 1 from public.app_private_settings
                        where key = 'usage_alarm_' || r.k || '_' || v_tag) then
      insert into public.app_private_settings (key, value)
      values ('usage_alarm_' || r.k || '_' || v_tag, 'true');
      if v_admins is not null then
        perform public.telegram_notify(
          v_admins,
          format('⚠️ %s kotanın %%%s''ine ulaştı: %s / %s GB (bu ay). R2''ye geçiş zamanı yaklaşıyor.',
                 r.label, round(r.used / r.quota * 100), round(r.used, 1), r.quota));
      end if;
    end if;
  end loop;

  v_on := coalesce((v_brake ->> 'on')::boolean, false);

  -- Fren devreye girer: önceki değerleri sakla, MP4 oynatmayı kapat.
  if not v_on and v_pct >= 80 then
    select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) into v_prev
      from public.app_settings
     where key in ('goal_clip_mp4_enabled', 'week_goals_enabled');
    insert into public.app_private_settings (key, value)
    values ('video_brake', jsonb_build_object('on', true, 'at', now(), 'prev', v_prev)::text)
    on conflict (key) do update set value = excluded.value, updated_at = now();
    update public.app_settings set value = 'false'::jsonb, updated_at = now()
     where key in ('goal_clip_mp4_enabled', 'week_goals_enabled');
    if v_admins is not null then
      perform public.telegram_notify(
        v_admins,
        format('🛑 Video freni devrede: trafik kotanın %%%s''i. Gol/an videoları YouTube''dan oynuyor, Haftanın Golleri gizlendi. Trafik %%80''in altına inince (yeni ay) kendiliğinden açılır.',
               round(v_pct)));
    end if;

  -- Fren kalkar: trafik %80'in altında (yeni ay), eski değerleri geri yaz.
  elsif v_on and v_pct < 80 then
    update public.app_settings a set value = v_brake -> 'prev' -> a.key, updated_at = now()
     where v_brake -> 'prev' ? a.key;
    update public.app_private_settings
       set value = jsonb_build_object('on', false, 'at', now())::text, updated_at = now()
     where key = 'video_brake';
    if v_admins is not null then
      perform public.telegram_notify(
        v_admins, '✅ Video freni kalktı: MP4 oynatma ve Haftanın Golleri eski hâline döndü.');
    end if;
  end if;
end;
$function$;

revoke all on function public.usage_alarm_check() from public, anon, authenticated;
