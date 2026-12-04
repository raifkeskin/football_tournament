-- Geri alma: 20261204200000_invite_links
-- Kişiye özel davet linki kaldırılır; katılım listesi ve davet fonksiyonu
-- 20261121110000'deki hâline döner (davet yalnız geçerli numaraya, /indir linki).
-- Gönderilmiş linkler (ligmasasi.com/p/<kod>) "bulunamadı" gösterir.

drop function if exists public.invite_page(text);

-- Katılım listesi: davet edilebilirlik ve son davet zamanı eklendi.
create or replace function public.team_app_adoption(p_season_id uuid, p_team_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if not public.team_adoption_allowed(p_season_id, p_team_id) then
    return null;
  end if;
  return (
    with r as (
      select p.id,
             trim(concat_ws(' ', nullif(trim(p.name), ''),
                                 nullif(trim(p.surname), ''))) as name,
             p.auth_uid is not null as registered,
             nullif(trim(coalesce(p.phone, '')), '') is not null as has_phone,
             p.auth_uid is null and coalesce(p.phone, '') ~ '^5[0-9]{9}$' as can_invite,
             (select max(i.created_at) from public.player_invites i
               where i.player_id = p.id) as invited_at
        from public.players p
       where p.id in (
         select stp.player_id from public.season_team_players stp
          where stp.season_id = p_season_id
            and stp.team_id = p_team_id
            and stp.is_active)
    )
    select jsonb_build_object(
      'total', (select count(*) from r),
      'registered', (select count(*) from r where registered),
      'with_phone', (select count(*) from r where has_phone),
      'players', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', id, 'name', name,
                 'registered', registered, 'has_phone', has_phone,
                 'can_invite', can_invite, 'invited_at', invited_at)
               order by registered, can_invite desc, has_phone desc, name)
          from r), '[]'::jsonb)
    )
  );
end;
$$;

-- Davet: yetki + kadro + kayıtsızlık + geçerli numara; kaydı yazar, mesajı
-- oluşturmak için numarayı ve adları döner.
create or replace function public.team_invite_player(
  p_season_id uuid, p_team_id uuid, p_player_id uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path to ''
as $$
declare
  v_phone text;
  v_name text;
  v_league text;
begin
  if not public.team_adoption_allowed(p_season_id, p_team_id) then
    raise exception 'Bu takımın futbolcularını davet edemezsiniz.';
  end if;
  select p.phone, trim(coalesce(p.name, ''))
    into v_phone, v_name
    from public.players p
   where p.id = p_player_id
     and p.auth_uid is null
     and exists (
       select 1 from public.season_team_players stp
        where stp.season_id = p_season_id and stp.team_id = p_team_id
          and stp.player_id = p.id and stp.is_active);
  if not found then
    raise exception 'Futbolcu bu kadroda değil ya da zaten uygulamada.';
  end if;
  if coalesce(v_phone, '') !~ '^5[0-9]{9}$' then
    raise exception 'Futbolcunun geçerli cep telefonu kayıtlı değil.';
  end if;
  select l.name into v_league
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = p_season_id;
  insert into public.player_invites (player_id, season_id, team_id, invited_by)
  values (p_player_id, p_season_id, p_team_id, auth.uid());
  return jsonb_build_object(
    'phone', v_phone,
    'name', v_name,
    'league', coalesce(v_league, ''));
end;
$$;


drop function if exists public._invite_goal_info(uuid, uuid);
drop function if exists public._invite_own_goal(uuid, uuid);
drop function if exists public._invite_code();
drop table if exists public.invite_links;
