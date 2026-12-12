-- Turnuvaya özel afiş tasarımları (sürümsüz): tasarım kataloğu + turnuvanın
-- seçtiği tasarım. Yalnız ekleme; mevcut veriye dokunmaz.
-- Geri alma: supabase/rollback/20261212150000_poster_templates_rollback.sql

create table if not exists public.poster_templates (
  key text primary key check (key ~ '^[a-z0-9_-]{2,40}$'),
  name text not null,
  spec jsonb not null,
  active boolean not null default true,
  sort integer not null default 100,
  -- Dolu: yalnız bu turnuvaya özel tasarım.
  league_id uuid references public.leagues(id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.poster_templates enable row level security;

drop policy if exists poster_templates_read on public.poster_templates;
create policy poster_templates_read on public.poster_templates
  for select using (active or public.is_admin());

drop policy if exists poster_templates_admin on public.poster_templates;
create policy poster_templates_admin on public.poster_templates
  for all using (public.is_admin()) with check (public.is_admin());

grant select on public.poster_templates to anon, authenticated;
grant insert, update, delete on public.poster_templates to authenticated;

alter table public.leagues
  add column if not exists poster_template text
  references public.poster_templates(key) on update cascade on delete set null;

-- Afiş arka planı koruması tasarım seçimini de kapsar (admin + kurucu).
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

insert into public.poster_templates (key, name, spec, sort)
values ('arena', 'Arena', '{"font":"Oswald","colors":{"bg":"#0A1A33","accent":"#E0B341","ink":"#FFFFFF"},"background":{"rays":true,"frame":true},"use_theme":true,"layouts":{"match":{"post":[{"type":"head","rect":[0.07,0.045,0.86,0.19]},{"type":"team","side":"home","rect":[0.09,0.25,0.82,0.215]},{"type":"vs","rect":[0.43,0.475,0.14,0.09]},{"type":"team","side":"away","rect":[0.09,0.575,0.82,0.215]},{"type":"info","rect":[0.07,0.8,0.86,0.065]},{"type":"brand","rect":[0.0,0.89,1.0,0.05]}],"story":[{"type":"head","rect":[0.07,0.06,0.86,0.16]},{"type":"team","side":"home","rect":[0.09,0.25,0.82,0.2]},{"type":"vs","rect":[0.43,0.465,0.14,0.065]},{"type":"team","side":"away","rect":[0.09,0.545,0.82,0.2]},{"type":"info","rect":[0.07,0.79,0.86,0.05]},{"type":"brand","rect":[0.0,0.89,1.0,0.035]}]},"result":{"post":[{"type":"head","rect":[0.07,0.045,0.86,0.19]},{"type":"team","side":"home","rect":[0.05,0.26,0.3,0.3]},{"type":"score","rect":[0.37,0.32,0.26,0.13]},{"type":"team","side":"away","rect":[0.65,0.26,0.3,0.3]},{"type":"scorers","rect":[0.09,0.585,0.82,0.19]},{"type":"info","rect":[0.07,0.8,0.86,0.065]},{"type":"brand","rect":[0.0,0.89,1.0,0.05]}],"story":[{"type":"head","rect":[0.07,0.06,0.86,0.16]},{"type":"team","side":"home","rect":[0.05,0.27,0.3,0.3]},{"type":"score","rect":[0.37,0.335,0.26,0.1]},{"type":"team","side":"away","rect":[0.65,0.27,0.3,0.3]},{"type":"scorers","rect":[0.09,0.6,0.82,0.17]},{"type":"info","rect":[0.07,0.8,0.86,0.05]},{"type":"brand","rect":[0.0,0.89,1.0,0.035]}]},"list":{"post":[{"type":"head","rect":[0.07,0.04,0.86,0.18]},{"type":"list","rect":[0.07,0.235,0.86,0.64]},{"type":"brand","rect":[0.0,0.89,1.0,0.05]}],"story":[{"type":"head","rect":[0.07,0.05,0.86,0.15]},{"type":"list","rect":[0.07,0.215,0.86,0.66]},{"type":"brand","rect":[0.0,0.89,1.0,0.035]}]}}}'::jsonb, 10)
on conflict (key) do update set spec = excluded.spec, name = excluded.name;
