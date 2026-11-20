-- Turnuva fotoğrafı (2026-11-20): futbolcunun turnuva başına standart
-- fotoğrafı (o turnuvanın formasıyla, kılavuzlu kamerayla çekilir). Yalnız
-- takım sorumlusu, kurucu başkan, bölge sorumlusu ve admin ekler (kadrodaki
-- "Fotoğraf Çek"). Fotoğrafın çekildiği takım ve sezon saklanır: aynı
-- turnuvada başka takıma geçen futbolcu kadroda "takım değişti, yenile" diye
-- görünür. Genel profil fotoğrafı (players.photo_url) en son çekilen turnuva
-- fotoğrafı olur; fotoğraf izni yoksa mevcut tetikleyici onu bekletir.
-- Tabloya doğrudan erişim yok; yalnız aşağıdaki işlemler (yetki kontrollü).

create table if not exists public.player_league_photos (
  player_id uuid not null references public.players(id) on delete cascade,
  league_id uuid not null references public.leagues(id) on delete cascade,
  team_id uuid references public.teams(id) on delete set null,
  season_id uuid references public.seasons(id) on delete set null,
  photo_url text not null,
  created_by uuid,
  updated_at timestamptz not null default now(),
  primary key (player_id, league_id)
);

alter table public.player_league_photos enable row level security;
revoke all on public.player_league_photos from anon, authenticated;

-- Kadronun fotoğraf durumu (Fotoğraf Çek ekranı): fotoğrafı olmayanlar ve
-- takımı değişenler önce.
create or replace function public.team_photo_status(
  p_season_id uuid,
  p_team_id uuid
)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $function$
  select case
    when auth.uid() is null
      or not (public.is_admin()
              or public.owns_season_team(p_season_id, p_team_id)
              or public.manages_team(p_season_id, p_team_id)
              or public.attendance_is_manager(p_season_id, p_team_id))
      then '[]'::jsonb
    else coalesce((
      select jsonb_agg(jsonb_build_object(
               'player_id', x.id,
               'name', x.name,
               'surname', x.surname,
               'jersey', x.jersey_number,
               'photo_url', x.photo_url,
               'held', x.held,
               'league_photo', x.lp_url is not null,
               'league_photo_at', x.lp_at,
               'team_changed', x.lp_url is not null
                               and x.lp_team is distinct from p_team_id)
             order by (x.lp_url is null) desc,
                      (x.lp_url is not null and x.lp_team is distinct from p_team_id) desc,
                      x.name, x.surname)
        from (
          select p.id, p.name, p.surname, stp.jersey_number,
                 nullif(trim(p.photo_url), '') as photo_url,
                 exists (select 1 from public.player_photo_hold h
                          where h.player_id = p.id) as held,
                 lp.photo_url as lp_url, lp.updated_at as lp_at,
                 lp.team_id as lp_team
            from public.season_team_players stp
            join public.players p on p.id = stp.player_id
            join public.seasons s on s.id = stp.season_id
            left join public.player_league_photos lp
                   on lp.player_id = p.id and lp.league_id = s.league_id
           where stp.season_id = p_season_id
             and stp.team_id = p_team_id
             and coalesce(stp.is_active, true)
        ) x
    ), '[]'::jsonb)
  end
$function$;

-- Turnuva fotoğrafını kaydeder ve genel profil fotoğrafı yapar.
create or replace function public.set_player_league_photo(
  p_player_id uuid,
  p_season_id uuid,
  p_team_id uuid,
  p_photo_url text
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_league uuid;
  v_url text := nullif(trim(coalesce(p_photo_url, '')), '');
  v_visible boolean;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın.' using errcode = '42501';
  end if;
  if not (public.is_admin()
          or public.owns_season_team(p_season_id, p_team_id)
          or public.manages_team(p_season_id, p_team_id)
          or public.attendance_is_manager(p_season_id, p_team_id)) then
    raise exception 'Bu takımın fotoğraflarını ekleme yetkin yok.'
      using errcode = '42501';
  end if;
  if v_url is null then
    raise exception 'Fotoğraf yüklenemedi.';
  end if;
  select s.league_id into v_league
    from public.seasons s where s.id = p_season_id;
  if v_league is null then
    raise exception 'Sezon bulunamadı.';
  end if;
  if not exists (
    select 1 from public.season_team_players stp
     where stp.season_id = p_season_id
       and stp.team_id = p_team_id
       and stp.player_id = p_player_id
       and coalesce(stp.is_active, true)) then
    raise exception 'Futbolcu bu takımın kadrosunda değil.';
  end if;

  insert into public.player_league_photos
    (player_id, league_id, team_id, season_id, photo_url, created_by, updated_at)
  values
    (p_player_id, v_league, p_team_id, p_season_id, v_url, auth.uid(), now())
  on conflict (player_id, league_id) do update
    set team_id = excluded.team_id,
        season_id = excluded.season_id,
        photo_url = excluded.photo_url,
        created_by = excluded.created_by,
        updated_at = now();

  -- Genel profil fotoğrafı: fotoğraf izni yoksa tetikleyici bekletir.
  update public.players set photo_url = v_url where id = p_player_id;
  select coalesce(trim(p.photo_url), '') <> '' into v_visible
    from public.players p where p.id = p_player_id;
  return jsonb_build_object('visible', coalesce(v_visible, false));
end;
$function$;

revoke all on function public.team_photo_status(uuid, uuid) from public, anon;
revoke all on function public.set_player_league_photo(uuid, uuid, uuid, text)
  from public, anon;
grant execute on function public.team_photo_status(uuid, uuid) to authenticated;
grant execute on function public.set_player_league_photo(uuid, uuid, uuid, text)
  to authenticated;
