-- Afiş ailesi: Çapraz ve Hap'ın kodlu tasarımı olmayan türleri (sunucu
-- tasarımı, ailenin çerçevesiyle). Çapraz: krallık, takım sonucu, kadro,
-- maçın oyuncusu, bireysel sezon, cezalılar, anket. Hap: bunlar + maç öncesi
-- ve maç sonucu. Türler `layouts_v4`'te: önceki sürümler okumaz, görmez.
begin;
insert into public.poster_templates (key, name, spec, active, sort, league_id)
select v.key, v.name,
  jsonb_build_object(
    'style', v.key, 'font', v.font, 'use_theme', true,
    'colors', jsonb_build_object('bg', v.bg, 'accent', v.accent, 'ink', '#FFFFFF'),
    'layouts_v4', (select jsonb_object_agg(k, '{"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}'::jsonb) from unnest(v.kinds) as k)
  ),
  true, v.sort, null
from (values
  ('capraz', 'Çapraz', 'Audiowide', '#A3141A', '#F6C928', 50,
   array['king', 'team_result', 'lineup', 'motm', 'player_season', 'suspended', 'poll']),
  ('hap', 'Hap', 'Bowlby One SC', '#0C1640', '#EF5B53', 60,
   array['match', 'result', 'king', 'team_result', 'lineup', 'motm', 'player_season', 'suspended', 'poll'])
) as v(key, name, font, bg, accent, sort, kinds)
on conflict (key) do update
  set name = excluded.name, spec = excluded.spec, active = excluded.active,
      sort = excluded.sort;
commit;
