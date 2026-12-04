-- Puan durumu: varsayılan renkte olmayan takımlar (football-data.org adları).
create or replace function public.pro_standing_colors(p_name text, p_short text, out c1 text, out c2 text)
language plpgsql
stable
set search_path to ''
as $$
declare
  v_n text := public.pro_norm_name(p_name);
begin
  select t.c1, t.c2 into c1, c2
    from public.pro_team_colors t
   where t.c1 is not null
     and public.pro_norm_name(t.name) in (public.pro_norm_name(p_short), v_n)
   limit 1;
  if c1 is not null then
    return;
  end if;
  select x.a, x.b into c1, c2
    from (values
      ('hull', '#F5A12D', '#111111'),
      ('rennais', '#E13327', '#111111'),
      ('le mans', '#D7141A', '#FFD200'),
      ('troyes', '#1A3A8F', '#FFFFFF'),
      ('malaga', '#1E73BE', '#FFFFFF')
    ) x(k, a, b)
   where v_n like '%' || x.k || '%'
   limit 1;
  if c1 is not null then
    return;
  end if;
  select d.c1, d.c2 into c1, c2 from public.pro_default_colors(v_n) d;
  if c1 is null then
    select d.c1, d.c2 into c1, c2 from public.pro_default_colors(p_name) d;
  end if;
end;
$$;

update public.pro_standings s
   set c1 = (public.pro_standing_colors(s.team_name, s.short_name)).c1,
       c2 = (public.pro_standing_colors(s.team_name, s.short_name)).c2
 where s.c1 is null;
