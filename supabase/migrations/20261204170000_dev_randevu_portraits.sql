-- Dev Randevu afişi (Kapışma'nın son hâli): kişi başına yön başına görsel.
--  * right: sağa bakan kafa kafaya görseli (afişte ev sahibi tarafı)
--  * left:  sola bakan kafa kafaya görseli (deplasman tarafı; aynalanmış
--           poz kalıbıyla üretilir, logo / arma ters dönmesin diye ayrı)
--  * front: önden dekupe (yapay zekâ yok; telefonda kişinin fotoğrafından)
-- Kafa kafaya görselleri artık kişinin formasıyla üretilir; siyah tişörtlü
-- deneme kaydı (yalnız Raif, 2026-12-04) silinir.
--
-- Geri alma: supabase/manual/rollback_20261204170000_dev_randevu_portraits.sql

delete from public.player_h2h_portraits;

alter table public.player_h2h_portraits
  add column if not exists facing text not null default 'right';
alter table public.player_h2h_portraits
  drop constraint if exists player_h2h_portraits_facing_check;
alter table public.player_h2h_portraits
  add constraint player_h2h_portraits_facing_check
  check (facing in ('right', 'left', 'front'));
alter table public.player_h2h_portraits
  drop constraint if exists player_h2h_portraits_pkey;
alter table public.player_h2h_portraits
  add constraint player_h2h_portraits_pkey primary key (player_id, facing);

-- Maçın iki takımında seçilebilecek kişiler (sorumlular + fotoğraflı aktif
-- oyuncular) ve yön başına hazır görselleri:
-- portraits = {right|left|front: {url, anchor, source, can_redo}}.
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
           'portraits', coalesce((
             select jsonb_object_agg(h.facing, jsonb_build_object(
               'url', h.cutout_url,
               'anchor', h.anchor,
               'source', h.source_url,
               'can_redo', v_admin or h.attempts < 2
             ))
             from public.player_h2h_portraits h
             where h.player_id = x.player_id and h.cutout_url is not null
           ), '{}'::jsonb)
         ) order by x.is_manager desc, x.since nulls last, p.name, p.surname),
         '[]'::jsonb)
    into v_rows
  from ppl x
  join public.players p on p.id = x.player_id
  where nullif(trim(p.photo_url), '') is not null;

  return jsonb_build_object('can_make', true, 'people', v_rows);
end;
$$;

-- h2h-portrait işlevinin kontrolü (yön başına kayıt).
drop function if exists public.h2h_make_check(uuid, uuid);
create or replace function public.h2h_make_check(
  p_match_id uuid,
  p_player_id uuid,
  p_facing text default 'right'
)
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
  if p_facing not in ('right', 'left', 'front') then
    raise exception 'Geçersiz yön.';
  end if;
  select * into m from public.matches where id = p_match_id;
  if not found then
    raise exception 'Maç bulunamadı.';
  end if;
  if not public.h2h_can_make(p_match_id) then
    raise exception 'Bu maç için afiş görseli hazırlama yetkiniz yok.'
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

  select * into h from public.player_h2h_portraits
  where player_id = p_player_id and facing = p_facing;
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
revoke execute on function public.h2h_make_check(uuid, uuid, text) from public, anon;
grant execute on function public.h2h_people(uuid) to authenticated;
grant execute on function public.h2h_make_check(uuid, uuid, text) to authenticated;

notify pgrst, 'reload schema';
