-- Yönetim Paneli bölge sekmeleri: pasif (gizli) bölge gösterilmez.
CREATE OR REPLACE FUNCTION public.admin_panel_scope()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with lg as (
    select l.id, l.name,
           public.owns_league(l.id) as can_all
      from public.leagues l
     where coalesce(l.status, 'active') = 'active'
       and (public.owns_league(l.id) or exists (
             select 1 from public.region_owners ro
             join public.season_regions r on r.id = ro.region_id
             join public.seasons s on s.id = r.season_id
            where ro.user_id = auth.uid() and s.league_id = l.id
              and r.id not in (select public.passive_region_ids())
              and coalesce(s.is_active, true) and s.deleted_at is null))
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'league_id', lg.id,
      'name', lg.name,
      'can_all', lg.can_all,
      'regions', coalesce((
        select jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name)
                         order by r.sort_order, r.name)
          from public.season_regions r
          join public.seasons s on s.id = r.season_id
         where s.league_id = lg.id and coalesce(s.is_active, true)
           and s.deleted_at is null
           and r.id not in (select public.passive_region_ids())
           and (lg.can_all or exists (
                 select 1 from public.region_owners ro
                  where ro.region_id = r.id and ro.user_id = auth.uid()))
      ), '[]'::jsonb)
    ) order by lg.name), '[]'::jsonb)
  from lg
  where auth.uid() is not null
$function$
;
