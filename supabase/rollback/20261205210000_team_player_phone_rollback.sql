-- Geri alma: takım sorumlusunun telefon eklemesi (20261205210000).
-- team_app_adoption bir önceki tanıma (20261204200000_invite_links) döner;
-- player_phone_log kaydı silinmez (iz kalsın), yalnız işlev kaldırılır.
drop function if exists public.team_set_player_phone(uuid, uuid, uuid, text);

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
             p.auth_uid is null as can_share,
             (select count(*) from public.match_highlights h
                join public.matches m on m.id = h.match_id
               where h.player_id = p.id
                 and h.kind = 'goal'
                 and h.status = 'approved'
                 and coalesce(h.video_id, '') <> ''
                 and m.season_id = p_season_id
                 and m.deleted_at is null
                 and public._invite_own_goal(h.match_event_id, h.player_id)) as videos,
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
                 'can_invite', can_invite, 'can_share', can_share,
                 'videos', videos, 'invited_at', invited_at)
               order by registered, videos desc, can_invite desc, has_phone desc, name)
          from r), '[]'::jsonb)
    )
  );
end;
$$;
