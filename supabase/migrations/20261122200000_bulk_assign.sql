-- Toplu hakem / saha atama + sezon ayarları (2026-11-22).
--  * seasons.referees_tracked: false ise sezonda hakem uyarısı / bildirimi yok.
--  * seasons.single_pitch_id: tüm maçlar aynı sahada; yeni maça kendiliğinden
--    yazılır (eski sürümlerden eklenen maçlar dahil, tetikleyici).
--  * bulk_assign_list / bulk_assign_matches: Yönetim Paneli toplu atama ekranı.
--  * Kapı: bulk_assign_enabled (kapalıyken yalnız admin).

alter table public.seasons
  add column if not exists referees_tracked boolean not null default true,
  add column if not exists single_pitch_id uuid references public.pitches(id) on delete set null;

insert into public.app_settings (key, value)
values ('bulk_assign_enabled', 'false'::jsonb)
on conflict (key) do nothing;

create or replace function public.bulk_assign_on()
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select public.is_admin() or coalesce((
    select value = 'true'::jsonb from public.app_settings
     where key = 'bulk_assign_enabled'), false)
$function$;
grant execute on function public.bulk_assign_on() to authenticated;

-- Yeni maç: sahası boşsa sezonun ortak sahası yazılır.
create or replace function public.matches_single_pitch()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if new.pitch_id is null and new.season_id is not null then
    select s.single_pitch_id into new.pitch_id
      from public.seasons s where s.id = new.season_id;
  end if;
  return new;
end;
$function$;

drop trigger if exists matches_single_pitch on public.matches;
create trigger matches_single_pitch
  before insert on public.matches
  for each row execute function public.matches_single_pitch();

-- Sezonun ortak sahası, sahası boş (başlamamış) maçlara yazılır. Sayı döner.
create or replace function public.season_apply_single_pitch(p_season_id uuid)
returns int
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_pitch uuid;
  v_n int;
begin
  if not public.owns_season(p_season_id) or not public.bulk_assign_on() then
    raise exception 'Yetkiniz yok.';
  end if;
  select single_pitch_id into v_pitch from public.seasons where id = p_season_id;
  if v_pitch is null then return 0; end if;
  update public.matches
     set pitch_id = v_pitch, updated_at = now()
   where season_id = p_season_id
     and deleted_at is null
     and pitch_id is null
     and status in ('notStarted', 'postponed');
  get diagnostics v_n = row_count;
  return v_n;
end;
$function$;
grant execute on function public.season_apply_single_pitch(uuid) to authenticated;

-- Sezonda sahası boş, başlamamış maç sayısı (kayıtta "uygulansın mı?" sorusu).
create or replace function public.season_empty_pitch_count(p_season_id uuid)
returns int
language sql
stable
security definer
set search_path to ''
as $function$
  select count(*)::int from public.matches m
   where m.season_id = p_season_id
     and public.owns_season(p_season_id)
     and m.deleted_at is null
     and m.pitch_id is null
     and m.status in ('notStarted', 'postponed')
$function$;
grant execute on function public.season_empty_pitch_count(uuid) to authenticated;

-- Toplu atama listesi: turnuvanın (bölgenin) aktif sezonlarındaki,
-- başlamamış maçlar; yöneticinin yetkili olduğu maçlar.
create or replace function public.bulk_assign_list(p_league_id uuid, p_region_id uuid default null)
returns table (
  id uuid, season_id uuid, week int, match_date date, match_time text,
  home_name text, away_name text,
  referee_id uuid, referee_name text, pitch_id uuid, pitch_name text,
  referees_tracked boolean
)
language sql
stable
security definer
set search_path to ''
as $function$
  select m.id, m.season_id, m.week, m.match_date::date, m.match_time::text,
         th.name, ta.name,
         m.referee_id,
         coalesce(nullif(trim(m.referee_name), ''), trim(rf.name)),
         m.pitch_id, p.name,
         s.referees_tracked
    from public.matches m
    join public.seasons s on s.id = m.season_id
    left join public.groups g on g.id = m.group_id
    left join public.teams th on th.id = m.home_team_id
    left join public.teams ta on ta.id = m.away_team_id
    left join public.referees rf on rf.id = m.referee_id
    left join public.pitches p on p.id = m.pitch_id
   where m.league_id = p_league_id
     and public.bulk_assign_on()
     and m.deleted_at is null
     and coalesce(s.is_active, true) and s.deleted_at is null
     and m.status in ('notStarted', 'postponed')
     and (p_region_id is null or g.region_id = p_region_id)
     and public.owns_match(m.id)
   order by m.week nulls last, m.match_date nulls last, m.match_time nulls last
$function$;
grant execute on function public.bulk_assign_list(uuid, uuid) to authenticated;

-- Toplu atama: p_kind = 'referee' (orta hakem) | 'pitch'. Atanan maç sayısı.
create or replace function public.bulk_assign_matches(
  p_match_ids uuid[], p_kind text, p_value uuid)
returns int
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_id uuid;
  v_league uuid;
  v_n int := 0;
begin
  if not public.bulk_assign_on() then
    raise exception 'Yetkiniz yok.';
  end if;
  if p_kind not in ('referee', 'pitch') or p_value is null then
    raise exception 'Geçersiz atama.';
  end if;
  if cardinality(coalesce(p_match_ids, '{}')) > 300 then
    raise exception 'Bir seferde en çok 300 maç.';
  end if;
  if p_kind = 'pitch' and not exists (select 1 from public.pitches where id = p_value) then
    raise exception 'Saha bulunamadı.';
  end if;
  if p_kind = 'referee' and not public.referees_feature_on() then
    raise exception 'Yetkiniz yok.';
  end if;

  foreach v_id in array p_match_ids loop
    if not public.owns_match(v_id) then
      raise exception 'Yetkiniz olmayan maç var.';
    end if;
    if p_kind = 'referee' then
      select coalesce(m.league_id, s.league_id) into v_league
        from public.matches m left join public.seasons s on s.id = m.season_id
       where m.id = v_id;
      if not exists (select 1 from public.league_referees lr
                      where lr.league_id = v_league and lr.referee_id = p_value) then
        raise exception 'Seçilen hakem bu turnuvanın listesinde değil.';
      end if;
      update public.matches
         set referee_id = p_value,
             assistant_referee1_id = nullif(assistant_referee1_id, p_value),
             assistant_referee2_id = nullif(assistant_referee2_id, p_value),
             updated_at = now()
       where id = v_id and deleted_at is null
         and status in ('notStarted', 'postponed')
         and referee_id is distinct from p_value;
    else
      update public.matches
         set pitch_id = p_value, updated_at = now()
       where id = v_id and deleted_at is null
         and status in ('notStarted', 'postponed')
         and pitch_id is distinct from p_value;
    end if;
    if found then v_n := v_n + 1; end if;
  end loop;
  return v_n;
end;
$function$;
grant execute on function public.bulk_assign_matches(uuid[], text, uuid) to authenticated;

-- Hakem bilgisi tutulmayan sezonda uyarı yok.
create or replace function public.unassigned_referee_matches(p_league_id uuid)
returns table (id uuid, home_name text, away_name text, match_date date, match_time text)
language sql
stable
security definer
set search_path to ''
as $function$
  select m.id, th.name, ta.name, m.match_date::date, m.match_time::text
    from public.matches m
    left join public.seasons s on s.id = m.season_id
    left join public.teams th on th.id = m.home_team_id
    left join public.teams ta on ta.id = m.away_team_id
   where m.league_id = p_league_id
     and public.referees_feature_on()
     and public.owns_match(m.id)
     and m.deleted_at is null
     and m.status = 'notStarted'
     and coalesce(s.referees_tracked, true)
     and m.referee_id is null
     and coalesce(trim(m.referee_name), '') = ''
     and m.match_date is not null
     and m.match_date::date between (now() at time zone 'Europe/Istanbul')::date
                                and (now() at time zone 'Europe/Istanbul')::date + 5
     and not public.is_demo_league(m.league_id)
   order by m.match_date, m.match_time
$function$;

create or replace function public.referee_reminder_tick()
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  r record;
  v_users uuid[];
  v_today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  if not coalesce((select value = 'true'::jsonb from public.app_settings
                    where key = 'referees_enabled'), false) then
    return;
  end if;
  for r in
    select m.id, m.league_id, m.group_id, m.match_date::date as d,
           left(coalesce(m.match_time::text, ''), 5) as t,
           coalesce(th.name, '') || ' - ' || coalesce(ta.name, '') as title
      from public.matches m
      left join public.seasons s on s.id = m.season_id
      left join public.teams th on th.id = m.home_team_id
      left join public.teams ta on ta.id = m.away_team_id
     where m.deleted_at is null
       and m.status = 'notStarted'
       and coalesce(s.referees_tracked, true)
       and m.referee_id is null
       and coalesce(trim(m.referee_name), '') = ''
       and m.match_date::date between v_today and v_today + 5
       and not public.is_demo_league(m.league_id)
       and not exists (select 1 from public.referee_reminders x where x.match_id = m.id)
     limit 200
  loop
    insert into public.referee_reminders (match_id) values (r.id)
    on conflict do nothing;
    select array_agg(distinct u) into v_users from (
      select lo.user_id u from public.league_owners lo where lo.league_id = r.league_id
      union
      select ro.user_id from public.groups g
        join public.region_owners ro on ro.region_id = g.region_id
       where g.id = r.group_id
    ) x;
    if v_users is not null then
      perform public.push_send(
        v_users,
        'Hakem atanmadı',
        r.title || ' · ' || to_char(r.d, 'DD.MM') ||
          case when r.t <> '' then ' ' || r.t else '' end ||
          ' maçına henüz hakem seçilmedi. Dokun, hemen ata.',
        '/?n=referee-' || r.id,
        'referee-' || r.id
      );
    end if;
  end loop;
end;
$function$;
revoke all on function public.referee_reminder_tick() from public, anon, authenticated;
