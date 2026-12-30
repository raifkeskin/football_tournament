-- Forma numarası 0 da girilebilir (amatörde 0 kullanan takımlar var); aralık 0-999.
-- Geri alma: ~/Library/Application Support/LigMasasi/rollback/rollback_20261230160000_jersey_number_zero.sql
CREATE OR REPLACE FUNCTION public.set_jersey_number(p_season_id uuid, p_team_id uuid, p_player_id uuid, p_number integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not (public.owns_season_team(p_season_id, p_team_id)
          or public.manages_team(p_season_id, p_team_id)) then
    raise exception 'Bu takımın forma numaralarını değiştirme yetkiniz yok.'
      using errcode = '42501';
  end if;
  if p_number is not null and (p_number < 0 or p_number > 999) then
    raise exception 'Forma numarası 0 ile 999 arasında olmalı.';
  end if;
  if p_number is not null and exists (
    select 1 from public.season_team_players
    where season_id = p_season_id and team_id = p_team_id
      and jersey_number = p_number and is_active
      and player_id <> p_player_id
  ) then
    raise exception 'Bu forma numarası bu takımda zaten kullanılıyor.';
  end if;
  update public.season_team_players
     set jersey_number = p_number
   where season_id = p_season_id and team_id = p_team_id
     and player_id = p_player_id and is_active;
  if not found then
    raise exception 'Futbolcu bu takımın kadrosunda bulunamadı.';
  end if;
end;
$function$

;
