-- 20261216120000_poster_designs geri alma.
create or replace function public.guard_league_poster_bg()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  if (new.poster_bg_url is distinct from old.poster_bg_url
      or new.poster_bgs is distinct from old.poster_bgs
      or new.poster_template is distinct from old.poster_template)
     and coalesce(auth.role(), '') in ('authenticated', 'anon')
     and not (public.is_admin() or public.owns_league(new.id)) then
    raise exception 'Afiş arka planını yalnızca admin ve kurucu başkan değiştirebilir.'
      using errcode = '42501';
  end if;
  return new;
end;
$function$;

update public.poster_templates
set spec = jsonb_set(spec, '{layouts}', (spec->'layouts') - 'standings' - 'king')
where key = 'arena';

alter table public.leagues drop column if exists poster_designs;
