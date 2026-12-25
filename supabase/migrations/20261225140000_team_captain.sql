-- Takım kaptanı: sezon kadrosunda Kaptan (1) ve 2. Kaptan (2).
--
-- Kaptanı takım sorumlusu, kurucu başkan, bölge sorumlusu ya da admin
-- kadroda belirler (set_team_captain). Esame ekranı (yeni sürüm) kaptan
-- İlk 11'deyse onu otomatik seçer, değilse 2. kaptanı; ikisi de yoksa kaptan
-- elle seçilir. Maçın kaptanı yine match_rosters.is_captain'de tutulur.
--
-- Yalnız ekleme: eski sürümler yeni sütunu okumaz; esamede kaptanı bugünkü
-- gibi elle seçer. Geri alma: supabase/manual/rollback_team_captain_20261225.sql

alter table public.season_team_players
  add column if not exists captain smallint
    constraint season_team_players_captain_check check (captain in (1, 2));

comment on column public.season_team_players.captain is
  'Takım kaptanı: 1 Kaptan, 2 2. Kaptan (takımda her biri en çok bir kişi).';

create unique index if not exists season_team_players_captain_uq
  on public.season_team_players (season_id, team_id, captain)
  where captain is not null;

-- Kadrodan çıkan (pasif) ya da takımı / sezonu değişen oyuncunun kaptanlığı
-- düşer; yeniden eklenince başka kaptanla çakışmaz.
create or replace function public.season_team_players_captain_clear()
returns trigger
language plpgsql
set search_path to ''
as $$
begin
  if new.captain is not null
     and (not coalesce(new.is_active, true)
          or (tg_op = 'UPDATE'
              and (new.team_id is distinct from old.team_id
                   or new.season_id is distinct from old.season_id
                   or new.player_id is distinct from old.player_id))) then
    new.captain := null;
  end if;
  return new;
end;
$$;

drop trigger if exists season_team_players_captain_clear on public.season_team_players;
create trigger season_team_players_captain_clear
  before insert or update on public.season_team_players
  for each row execute function public.season_team_players_captain_clear();

-- Kaptanı belirler / kaldırır. p_player_id null: o sıradaki kaptanlık
-- kaldırılır. Oyuncu öbür kaptanlıktaysa oradan alınır (2. kaptan kaptan
-- yapılınca 2. kaptanlık boşalır).
create or replace function public.set_team_captain(
  p_season_id uuid,
  p_team_id uuid,
  p_player_id uuid,
  p_rank int
)
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  if p_rank is null or p_rank not in (1, 2) then
    raise exception 'Geçersiz kaptan sırası.';
  end if;
  if not (public.owns_season_team(p_season_id, p_team_id)
          or public.manages_team(p_season_id, p_team_id)) then
    raise exception 'Kaptanı yalnızca takım sorumlusu, kurucu başkan ya da admin belirleyebilir.'
      using errcode = '42501';
  end if;
  if p_player_id is not null and not exists (
    select 1 from public.season_team_players
     where season_id = p_season_id and team_id = p_team_id
       and player_id = p_player_id and is_active
  ) then
    raise exception 'Oyuncu bu takımın kadrosunda değil.';
  end if;

  update public.season_team_players
     set captain = null
   where season_id = p_season_id and team_id = p_team_id
     and captain is not null
     and (captain = p_rank or player_id = p_player_id);

  if p_player_id is not null then
    update public.season_team_players
       set captain = p_rank
     where season_id = p_season_id and team_id = p_team_id
       and player_id = p_player_id and is_active;
  end if;
end;
$$;

revoke execute on function public.season_team_players_captain_clear() from public, anon, authenticated;
revoke execute on function public.set_team_captain(uuid, uuid, uuid, int) from public, anon;
grant execute on function public.set_team_captain(uuid, uuid, uuid, int) to authenticated;
