alter table public.seasons
  drop column if exists clip_style,
  drop column if exists clip_cutout_goals,
  drop column if exists clip_cutout_moments,
  drop column if exists clip_story_zoom;
