-- Afiş ailesi 3. aşama: Dalga, Forma, Bölme bütün türlerde (krallık, takım
-- sonucu, kadro, maçın oyuncusu, bireysel sezon, cezalılar, anket).
-- Türler `layouts_v3`'te: 2. aşamanın test sürümleri `layouts_v2`'deki 4 türü
-- okumaya devam eder; mağaza sürümleri ikisini de okumaz.
begin;
update public.poster_templates
set spec = spec || jsonb_build_object(
  'layouts_v3',
  (spec -> 'layouts_v2') || (
    select jsonb_object_agg(k, '{"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}'::jsonb)
    from unnest(array['king', 'team_result', 'lineup', 'motm', 'player_season', 'suspended', 'poll']) as k
  )
)
where key in ('dalga', 'forma', 'bolme');
commit;
