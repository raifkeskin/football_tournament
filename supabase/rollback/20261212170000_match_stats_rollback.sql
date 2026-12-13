-- Geri alma: 20261212170000_match_stats.sql (veri de silinir)
begin;
drop table if exists public.match_stat_events;
drop table if exists public.match_stat_meta;
drop table if exists public.match_stats;
drop function if exists public.match_stats_visible(uuid);
-- Eski tanımlar (2026-12-12 canlıdan):
CREATE OR REPLACE FUNCTION public.ai_season_set_override(p_season_id uuid, p_feature text, p_state text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if not (p_feature = any (public.ai_feature_keys())) then
    raise exception 'Geçersiz işlem.';
  end if;
  if p_state not in ('package', 'on', 'off') then
    raise exception 'Geçersiz seçim.';
  end if;
  insert into public.season_ai_settings (season_id, overrides, updated_at, updated_by)
  values (
    p_season_id,
    case when p_state = 'package' then '{}'::jsonb
         else jsonb_build_object(p_feature, p_state) end,
    now(), auth.uid()
  )
  on conflict (season_id) do update
    set overrides = case
          when p_state = 'package' then public.season_ai_settings.overrides - p_feature
          else public.season_ai_settings.overrides || jsonb_build_object(p_feature, p_state)
        end,
        updated_at = now(),
        updated_by = auth.uid();
  perform public.ai_sync_season_flags(p_season_id);
end;
$function$

;
CREATE OR REPLACE FUNCTION public.ai_season_state(p_season_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  st  public.season_ai_settings;
  pkg public.ai_packages;
  v_feats text[] := public.season_package_features(p_season_id);
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  select * into st from public.season_ai_settings where season_id = p_season_id;
  if st.package_id is not null then
    select * into pkg from public.ai_packages where id = st.package_id;
  end if;
  return jsonb_build_object(
    'package_id', st.package_id,
    'package_name', coalesce(pkg.name, st.package_snapshot ->> 'name'),
    -- Paket sonradan değişti, bu sezon eski içerikte.
    'package_stale', pkg.id is not null and st.package_snapshot is not null
                     and (st.package_snapshot -> 'features') is distinct from to_jsonb(pkg.features),
    'monthly_usd', st.monthly_usd,
    'spent_usd', public.season_ai_spent(p_season_id),
    'finished', public.season_ai_finished(p_season_id),
    'features', (
      select jsonb_agg(jsonb_build_object(
               'key', k,
               'override', coalesce(st.overrides ->> k, 'package'),
               'in_package', v_feats is null or k = any (v_feats),
               'check', public.season_ai_check(p_season_id, k, 0),
               'spent_usd', public.season_ai_spent(p_season_id, k)
             ) order by array_position(public.ai_feature_keys(), k))
      from unnest(public.ai_feature_keys()) as k
    )
  );
end;
$function$

;
notify pgrst, 'reload schema';
commit;
