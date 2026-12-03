-- Turnuva talebi: eleme ayrıntısı + ek hizmet teklifi isteği.
--
-- * ko_teams (elemeye kalan toplam takım), ko_per_group (gruplu turnuvada
--   her gruptan), ko_double (rövanşlı; final tek maç), third_place,
--   services ({"live": "all"|"knockout"|"talk", "photo": …}).
-- * submit_tournament_request'e 5 varsayılanlı parametre; eski sürümler
--   (18 ve 20 parametreli çağrılar) aynen çalışır. Eski imza kaldırılır.
-- * Telegram bildirimine "Eleme:" ve "Ek hizmet teklifi:" satırları.
-- Geri alma: supabase/manual/rollback_20261203100000_tournament_request_knockout_services.sql

begin;

alter table public.tournament_requests
  add column if not exists ko_teams int,
  add column if not exists ko_per_group int,
  add column if not exists ko_double boolean,
  add column if not exists third_place boolean,
  add column if not exists services jsonb;

drop function if exists public.submit_tournament_request(
  boolean, text, text, text, text, int, int, boolean, boolean, text, int,
  text[], text, text, text, text, text, text, text, text);

create or replace function public.submit_tournament_request(
  p_info_only boolean,
  p_name text,
  p_city text,
  p_start_hint text,
  p_kind text,
  p_team_count int,
  p_group_count int,
  p_double_round boolean,
  p_knockout boolean,
  p_players_format text,
  p_est_matches int,
  p_extras text[],
  p_contact_name text,
  p_phone text,
  p_organization text,
  p_note text,
  p_platform text default null,
  p_app_version text default null,
  p_district text default null,
  p_live_stream text default null,
  p_ko_teams int default null,
  p_ko_per_group int default null,
  p_ko_double boolean default null,
  p_third_place boolean default null,
  p_services jsonb default null
)
returns text
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_raw text := right(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), 10);
  v_name text := left(btrim(coalesce(p_contact_name, '')), 80);
  v_id uuid;
  v_code text;
  v_kind text;
  v_services jsonb;
  v_ko text;
begin
  if not public.is_admin() and coalesce((
    select (value)::text = 'true' from public.app_settings
     where key = 'tournament_requests_enabled'
  ), false) is not true then
    raise exception 'Turnuva talebi şu an kapalı.';
  end if;
  if char_length(v_name) < 3 then
    raise exception 'Ad soyad gerekli.';
  end if;
  if v_raw !~ '^5\d{9}$' then
    raise exception 'Geçerli bir cep telefonu girin.';
  end if;
  if (select count(*) from public.tournament_requests
       where phone_raw10 = v_raw and created_at > now() - interval '1 day') >= 3
     or (select count(*) from public.tournament_requests
          where created_at > now() - interval '1 hour') >= 30 then
    raise exception 'Çok fazla talep gönderildi, biraz sonra tekrar deneyin.';
  end if;

  -- Ek hizmet: yalnız bilinen anahtar ve kapsamlar.
  select nullif(jsonb_object_agg(k, v), '{}'::jsonb) into v_services
    from jsonb_each_text(
      case when jsonb_typeof(p_services) = 'object' then p_services
           else '{}'::jsonb end) as e(k, v)
   where k in ('live', 'photo') and v in ('all', 'knockout', 'talk');

  insert into public.tournament_requests (
    user_id, info_only, name, city, start_hint, kind, team_count, group_count,
    double_round, knockout, players_format, est_matches, extras,
    contact_name, phone, phone_raw10, organization, note, platform, app_version,
    district, live_stream,
    ko_teams, ko_per_group, ko_double, third_place, services
  ) values (
    v_uid, coalesce(p_info_only, false),
    nullif(left(btrim(p_name), 120), ''),
    nullif(left(btrim(p_city), 80), ''),
    nullif(left(btrim(p_start_hint), 60), ''),
    nullif(left(btrim(p_kind), 30), ''),
    p_team_count, p_group_count,
    coalesce(p_double_round, false), coalesce(p_knockout, false),
    nullif(left(btrim(p_players_format), 10), ''),
    p_est_matches,
    coalesce((select array_agg(left(e, 30)) from unnest(p_extras) e
               where e is not null), '{}'),
    v_name, public.format_phone_raw10(v_raw), v_raw,
    nullif(left(btrim(p_organization), 120), ''),
    nullif(left(btrim(p_note), 2000), ''),
    left(p_platform, 40), left(p_app_version, 60),
    nullif(left(btrim(p_district), 60), ''),
    case when p_live_stream in ('yes', 'planned', 'no') then p_live_stream end,
    case when p_knockout and p_ko_teams between 2 and 64 then p_ko_teams end,
    case when p_knockout and p_ko_per_group between 1 and 16 then p_ko_per_group end,
    case when p_knockout then p_ko_double end,
    case when p_knockout then p_third_place end,
    v_services
  )
  returning id, code into v_id, v_code;

  v_kind := case p_kind
    when 'halisaha' then 'Halı saha' when 'okul' then 'Okul'
    when 'sirket' then 'Şirket' when 'dernek' then 'Dernek'
    when 'master' then 'Master' when 'diger' then 'Diğer' else null end;

  v_ko := case when p_knockout and p_ko_teams is not null then
    concat_ws(' · ',
      p_ko_teams || ' takım'
        || coalesce(' (her gruptan ' || p_ko_per_group || ')', ''),
      case when p_ko_teams > 2 then
        case when p_ko_double then 'rövanşlı' else 'tek maç' end end,
      case when p_third_place then 'üçüncülük maçı var' end)
  end;

  begin
    perform public.telegram_notify(
      array(select user_id from public.admins where user_id is not null),
      '🏆 Yeni turnuva talebi · ' || v_code
        || case when p_info_only then ' (bilgi almak istiyor)' else '' end
        || E'\n' || v_name || ' · ' || public.format_phone_raw10(v_raw)
        || coalesce(' · ' || nullif(btrim(p_organization), ''), '')
        || coalesce(E'\n' || nullif(btrim(p_name), ''), '')
        || coalesce(' · ' || nullif(btrim(p_city), ''), '')
        || coalesce(' / ' || nullif(btrim(p_district), ''), '')
        || E'\n' || concat_ws(' · ',
             v_kind,
             p_team_count || ' takım',
             case when coalesce(p_group_count, 1) > 1 then p_group_count || ' grup' else 'tek lig' end,
             case when p_double_round then 'çift devre' else 'tek devre' end,
             case when p_knockout then 'eleme var' end,
             case btrim(coalesce(p_players_format, ''))
               when '' then null
               when '11' then '11''e 11'
               else p_players_format end,
             case when p_est_matches is not null then '~' || p_est_matches || ' maç' end)
        || coalesce(E'\nEleme: ' || v_ko, '')
        || coalesce(E'\nBaşlangıç: ' || nullif(btrim(p_start_hint), ''), '')
        || case p_live_stream
             when 'yes' then E'\nCanlı yayın: var'
             when 'planned' then E'\nCanlı yayın: planlıyor'
             when 'no' then E'\nCanlı yayın: yok' else '' end
        || coalesce(E'\nEk hizmet teklifi: ' || (
             select string_agg(
               case k when 'live' then 'Canlı yayın' else 'Fotoğrafçı' end
               || ' (' || case v when 'all' then 'tüm maçlar'
                  when 'knockout' then 'eleme maçları' else 'görüşelim' end || ')',
               ', ' order by k)
             from jsonb_each_text(v_services) as s(k, v)), '')
        || case when cardinality(p_extras) > 0
             then E'\nEk: ' || array_to_string(p_extras, ', ') else '' end
        || coalesce(E'\n\n' || left(nullif(btrim(p_note), ''), 1500), ''),
      null,
      null
    );
  exception when others then
    raise warning 'submit_tournament_request telegram: %', sqlerrm;
  end;
  return v_code;
end;
$function$;

revoke all on function public.submit_tournament_request(
  boolean, text, text, text, text, int, int, boolean, boolean, text, int,
  text[], text, text, text, text, text, text, text, text, int, int, boolean, boolean, jsonb) from public;
grant execute on function public.submit_tournament_request(
  boolean, text, text, text, text, int, int, boolean, boolean, text, int,
  text[], text, text, text, text, text, text, text, text, int, int, boolean, boolean, jsonb) to anon, authenticated;

commit;
