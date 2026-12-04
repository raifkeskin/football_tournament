-- Kapışma afişi (not 28): kişi başına BİR KEZ hazırlanan kafa kafaya yan
-- profil görseli. Görsel h2h-portrait işlevinde üretilir (düz gri zemin),
-- arka planı telefonda silinir (Android ML Kit / iOS Vision) ve saydam PNG
-- olarak saklanır. Sonraki bütün afişler bu kaydı kullanır; maç başına
-- üretim yok.
--
-- Geri alma: supabase/manual/rollback_20261204160000_kapisma_portraits.sql

create table if not exists public.player_h2h_portraits (
  player_id  uuid primary key references public.players(id) on delete cascade,
  -- Görselin üretildiği fotoğraf (players.photo_url o anki hâli).
  source_url text not null,
  -- Üretilen görsel (düz zemin) ve telefonda arka planı silinmiş PNG.
  raw_url    text,
  cutout_url text,
  -- Afişte hizalama (PNG'ye göre 0..1): top = saçın üstü (y), front = yüzün
  -- ön kenarı (x; görselde kişi sağa bakar), len = baş yüksekliği (saçın
  -- üstünden çene altına, PNG yüksekliğine oranı), ar = PNG en/boy oranı.
  anchor     jsonb,
  -- Üretim sayısı (admin dışı en çok 2: ilk + bir yenileme).
  attempts   integer not null default 0,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Doğrudan erişim yok: okuma h2h_people ile, yazma h2h-portrait işlevinde
-- (service role).
alter table public.player_h2h_portraits enable row level security;
revoke all on public.player_h2h_portraits from anon, authenticated;

-- Çağıran bu maçın kapışma görselini hazırlayabilir mi: admin, turnuva
-- sahibi, maçın bölge sorumlusu (owns_match) ya da iki takımdan birinin
-- sorumlusu.
create or replace function public.h2h_can_make(p_match_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.owns_match(p_match_id) or exists (
    select 1 from public.matches m
    where m.id = p_match_id
      and (public.manages_team(m.season_id, m.home_team_id)
           or public.manages_team(m.season_id, m.away_team_id))
  )
$$;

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

revoke execute on function public.h2h_can_make(uuid) from public, anon;
revoke execute on function public.h2h_people(uuid) from public, anon;
revoke execute on function public.h2h_make_check(uuid, uuid) from public, anon;
grant execute on function public.h2h_can_make(uuid) to authenticated;
grant execute on function public.h2h_people(uuid) to authenticated;
grant execute on function public.h2h_make_check(uuid, uuid) to authenticated;

notify pgrst, 'reload schema';
