-- Kaynak kullanımı alarmları iki seviye (2026-12-25, kullanıcı isteği):
--   sarı %60 → Telegram; kırmızı %80 → Telegram (+ trafikte video freni, aynen).
-- Eski tek alarm %70'ti. Her kalem (trafik, önbellekli trafik, depo) ve seviye
-- ayda bir kez gider; anahtar usage_alarm_<kalem>_<yellow|red>_<YYYYMM>.
-- Yalnız sunucu; uygulama sürümlerini etkilemez.

CREATE OR REPLACE FUNCTION public.usage_alarm_check()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    -- Kırmızı (%80): bu ay ilk kez → Telegram (sarıyı da sayar, ikisi aynı gün gitmez).
    if r.quota > 0 and r.used >= r.quota * 0.8
       and not exists (select 1 from public.app_private_settings
                        where key = 'usage_alarm_' || r.k || '_red_' || v_tag) then
      insert into public.app_private_settings (key, value)
      values ('usage_alarm_' || r.k || '_red_' || v_tag, 'true'),
             ('usage_alarm_' || r.k || '_yellow_' || v_tag, 'true')
      on conflict (key) do nothing;
      if v_admins is not null then
        perform public.telegram_notify(
          v_admins,
          format('🔴 Kırmızı alarm: %s kotanın %%%s''ine ulaştı: %s / %s GB (%s).%s',
                 r.label, round(r.used / r.quota * 100), round(r.used, 1), r.quota,
                 case when r.k = 'storage' then 'toplam' else 'bu ay' end,
                 case when r.k = 'storage' then ' Depo için fren yok; temizlik ya da R2 gerekli.'
                      else ' Video freni devreye girer; R2 geçişi gerekli.' end));
      end if;
    -- Sarı (%60): bu ay ilk kez → Telegram.
    elsif r.quota > 0 and r.used >= r.quota * 0.6
       and not exists (select 1 from public.app_private_settings
                        where key = 'usage_alarm_' || r.k || '_yellow_' || v_tag) then
      insert into public.app_private_settings (key, value)
      values ('usage_alarm_' || r.k || '_yellow_' || v_tag, 'true')
      on conflict (key) do nothing;
      if v_admins is not null then
        perform public.telegram_notify(
          v_admins,
          format('🟡 Sarı alarm: %s kotanın %%%s''ine ulaştı: %s / %s GB (%s). R2 geçişini değerlendirme zamanı.',
                 r.label, round(r.used / r.quota * 100), round(r.used, 1), r.quota,
                 case when r.k = 'storage' then 'toplam' else 'bu ay' end));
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
