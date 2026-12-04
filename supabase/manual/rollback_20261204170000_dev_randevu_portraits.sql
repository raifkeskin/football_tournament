-- 20261204170000_dev_randevu_portraits geri alma: yön sütunu kalkar
-- (yalnız sağa bakan kayıtlar kalır), fonksiyonlar 20261204160000 hâline
-- döner.
begin;
delete from public.player_h2h_portraits where facing <> 'right';
alter table public.player_h2h_portraits drop constraint if exists player_h2h_portraits_pkey;
alter table public.player_h2h_portraits add constraint player_h2h_portraits_pkey primary key (player_id);
alter table public.player_h2h_portraits drop constraint if exists player_h2h_portraits_facing_check;
alter table public.player_h2h_portraits drop column if exists facing;
drop function if exists public.h2h_make_check(uuid, uuid, text);

-- Maçın iki takımında kapışmaya seçilebilecek kişiler: takım sorumluları ve
-- aktif oyuncular; yalnız fotoğrafı olanlar (fotoğraf izni olmayanın
-- photo_url'i boştur). Hazır kafa kafaya görseli varsa adresi ve hizası.
create or replace function public.h2h_people(p_match_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  m       public.matches;
  v_admin boolean := public.is_admin();
  v_rows  jsonb;
begin
  select * into m from public.matches where id = p_match_id;
  if not found or not public.h2h_can_make(p_match_id) then
    return jsonb_build_object('can_make', false, 'people', '[]'::jsonb);
  end if;

  with mgr as (
    select tm.team_id, p.id as player_id, min(tm.created_at) as since
    from public.team_managers tm
    join public.players p on p.auth_uid = tm.user_id
    where tm.season_id = m.season_id
      and tm.team_id in (m.home_team_id, m.away_team_id)
    group by tm.team_id, p.id
  ), roster as (
    select stp.team_id, stp.player_id
    from public.season_team_players stp
    where stp.season_id = m.season_id
      and stp.is_active
      and stp.team_id in (m.home_team_id, m.away_team_id)
  ), ppl as (
    select coalesce(r.team_id, g.team_id) as team_id,
           coalesce(r.player_id, g.player_id) as player_id,
           (g.player_id is not null) as is_manager,
           g.since
    from roster r
    full join mgr g on g.team_id = r.team_id and g.player_id = r.player_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'team_id', x.team_id,
           'player_id', x.player_id,
           'name', trim(concat_ws(' ', p.name, p.surname)),
           'photo_url', trim(p.photo_url),
           'manager', x.is_manager,
           'cutout_url', h.cutout_url,
           'raw_url', h.raw_url,
           'anchor', h.anchor,
           'can_redo', h.player_id is not null and (v_admin or h.attempts < 2)
         ) order by x.is_manager desc, x.since nulls last, p.name, p.surname),
         '[]'::jsonb)
    into v_rows
  from ppl x
  join public.players p on p.id = x.player_id
  left join public.player_h2h_portraits h on h.player_id = x.player_id
  where nullif(trim(p.photo_url), '') is not null;

  return jsonb_build_object('can_make', true, 'people', v_rows);
end;
$$;

-- h2h-portrait işlevinin kontrolü (kullanıcının JWT'siyle çağrılır): yetki,
-- kişi bu maçın takımlarında mı, fotoğrafı (izni) var mı; mevcut kayıt.
create or replace function public.h2h_make_check(p_match_id uuid, p_player_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  m       public.matches;
  v_team  uuid;
  v_photo text;
  h       public.player_h2h_portraits;
begin
  select * into m from public.matches where id = p_match_id;
  if not found then
    raise exception 'Maç bulunamadı.';
  end if;
  if not public.h2h_can_make(p_match_id) then
    raise exception 'Bu maç için kapışma görseli hazırlama yetkiniz yok.'
      using errcode = '42501';
  end if;

  select stp.team_id into v_team
  from public.season_team_players stp
  where stp.season_id = m.season_id
    and stp.player_id = p_player_id
    and stp.is_active
    and stp.team_id in (m.home_team_id, m.away_team_id)
  limit 1;
  if v_team is null then
    select tm.team_id into v_team
    from public.team_managers tm
    join public.players p on p.auth_uid = tm.user_id
    where tm.season_id = m.season_id
      and p.id = p_player_id
      and tm.team_id in (m.home_team_id, m.away_team_id)
    limit 1;
  end if;
  if v_team is null then
    raise exception 'Kişi bu maçın takımlarında değil.';
  end if;

  select nullif(trim(photo_url), '') into v_photo
  from public.players where id = p_player_id;
  if v_photo is null then
    raise exception 'Kişinin fotoğrafı yok ya da fotoğraf izni verilmemiş.';
  end if;

  select * into h from public.player_h2h_portraits where player_id = p_player_id;
  return jsonb_build_object(
    'season_id', m.season_id,
    'team_id', v_team,
    'photo_url', v_photo,
    'is_admin', public.is_admin(),
    'attempts', coalesce(h.attempts, 0),
    'raw_url', h.raw_url,
    'cutout_url', h.cutout_url
  );
end;
$$;

revoke execute on function public.h2h_people(uuid) from public, anon;
revoke execute on function public.h2h_make_check(uuid, uuid) from public, anon;
grant execute on function public.h2h_people(uuid) to authenticated;
grant execute on function public.h2h_make_check(uuid, uuid) to authenticated;
notify pgrst, 'reload schema';
commit;
