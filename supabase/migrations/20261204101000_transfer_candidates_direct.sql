-- Transfer adayları: doğrudan transfer yetkisi de döner ({direct, rows}).
-- Geri alma: supabase/manual/rollback_20261204101000_transfer_candidates_direct.sql
begin;
create or replace function public.roster_transfer_candidates(
  p_season_id uuid,
  p_team_id uuid,
  p_q text default null,
  p_limit integer default 60
)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_q text := nullif(lower(translate(btrim(coalesce(p_q, '')), 'İIÇŞĞÜÖ', 'iıçşğüö')), '');
begin
  if not (public.is_admin()
          or public.owns_season_team(p_season_id, p_team_id)
          or public.manages_team(p_season_id, p_team_id))
     or not public.roster_add_allowed(p_season_id) then
    return jsonb_build_object('direct', false, 'rows', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    -- Doğrudan transfer (talep değil): admin, kurucu, hedef takımın bölge
    -- sorumlusu.
    'direct', public.is_admin() or public.owns_season(p_season_id)
              or public.owns_season_team(p_season_id, p_team_id),
    'rows', coalesce((
    select jsonb_agg(x order by x->>'name', x->>'surname')
    from (
      select jsonb_build_object(
        'id', p.id, 'name', p.name, 'surname', p.surname,
        'photo_url', p.photo_url, 'main_position', p.main_position,
        'birth_date', p.birth_date, 'jersey_number', stp.jersey_number,
        'team_id', t.id, 'team_name', t.name, 'team_logo', t.logo_url,
        'team_color', t.first_color) as x
      from public.season_team_players stp
      join public.players p on p.id = stp.player_id
      join public.teams t on t.id = stp.team_id
     where stp.season_id = p_season_id and stp.is_active
       and stp.team_id <> p_team_id
       and not exists (select 1 from public.season_team_players me
                        where me.season_id = p_season_id and me.team_id = p_team_id
                          and me.player_id = p.id and me.is_active)
       and (v_q is null or lower(translate(coalesce(p.name, '') || ' ' || coalesce(p.surname, ''),
                                           'İIÇŞĞÜÖ', 'iıçşğüö')) like '%' || v_q || '%')
     limit greatest(1, least(coalesce(p_limit, 60), 200))
    ) q
  ), '[]'::jsonb));
end;
$function$;
commit;
