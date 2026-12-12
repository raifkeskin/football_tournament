-- 20261212150000_poster_templates geri alma.
begin;
create or replace function public.guard_league_poster_bg()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  if (new.poster_bg_url is distinct from old.poster_bg_url
      or new.poster_bgs is distinct from old.poster_bgs)
     and coalesce(auth.role(), '') in ('authenticated', 'anon')
     and not (public.is_admin() or public.owns_league(new.id)) then
    raise exception 'Afiş arka planını yalnızca admin ve kurucu başkan değiştirebilir.'
      using errcode = '42501';
  end if;
  return new;
end;
$function$;
alter table public.leagues drop column if exists poster_template;
drop table if exists public.poster_templates;
commit;
