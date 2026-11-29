-- Gol / önemli an MP4 tasarımı sezon bazlı (Mac'teki video hazırlayıcı okur;
-- uygulama okumaz, eski sürüm etkisi yok).
--   clip_style          'classic' = bugünkü tasarım, 'b' = B (dikey) + Y2 (yatay)
--   clip_cutout_goals   B'de gol videosunda dekupe (yoksa takım arması)
--   clip_cutout_moments B'de önemli an videosunda dekupe
--   clip_story_zoom     B'de dikey videoda maç görüntüsü büyütmesi (1 = kesim yok)
-- Geri alma: supabase/manual/rollback_20261129280000_season_clip_style.sql
alter table public.seasons
  add column if not exists clip_style text not null default 'classic'
    check (clip_style in ('classic', 'b')),
  add column if not exists clip_cutout_goals boolean not null default true,
  add column if not exists clip_cutout_moments boolean not null default true,
  add column if not exists clip_story_zoom numeric(3, 2) not null default 1.00
    check (clip_story_zoom between 1 and 1.3);
