-- Afiş ailesi 2. aşama: Dalga, Forma, Bölme sunucu tasarımları.
-- Görünüm uygulamada (spec.style); renkler / yazı tipi / türler burada.
-- Türler `layouts_v2`'de: eski sürümler okumaz, bu tasarımları görmez.
begin;
insert into public.poster_templates (key, name, spec, active, sort, league_id)
values
  ('dalga', 'Dalga', $spec${"style": "dalga", "font": "Anton", "use_theme": true, "colors": {"bg": "#003DA5", "accent": "#FFD200", "ink": "#FFFFFF"}, "layouts_v2": {"match": {"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}, "result": {"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}, "list": {"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}, "standings": {"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}}}$spec$::jsonb, true, 20, null),
  ('forma', 'Forma', $spec${"style": "forma", "font": "Bebas Neue", "use_theme": true, "colors": {"bg": "#003DA5", "accent": "#FFD200", "ink": "#FFFFFF"}, "layouts_v2": {"match": {"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}, "result": {"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}, "list": {"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}, "standings": {"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}}}$spec$::jsonb, true, 30, null),
  ('bolme', 'Bölme', $spec${"style": "bolme", "font": "Archivo Black", "use_theme": true, "colors": {"bg": "#003DA5", "accent": "#FFD200", "ink": "#FFFFFF"}, "layouts_v2": {"match": {"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}, "result": {"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}, "list": {"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}, "standings": {"post": [{"type": "styled", "rect": [0, 0, 1, 1]}], "story": [{"type": "styled", "rect": [0, 0, 1, 1]}]}}}$spec$::jsonb, true, 40, null)
on conflict (key) do update
  set name = excluded.name, spec = excluded.spec, active = excluded.active,
      sort = excluded.sort;
commit;
