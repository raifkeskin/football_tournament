-- 2026-12-27: Devir puan durumu. Uygulamaya ara haftadan alınan turnuvada
-- (ör. Major League 15. hafta) takımın o ana kadarki sayıları; puan
-- durumu bunlarla başlar, girilen maçlar üstüne eklenir. Puan ayrı (ceza
-- düşülmüş olabilir). Biçim: {"o":14,"g":9,"b":0,"m":5,"a":78,"y":67,"p":23}
-- Geri alma: alter table public.season_teams drop column base_stats;
alter table public.season_teams add column if not exists base_stats jsonb;
comment on column public.season_teams.base_stats is
  'Devir sayıları {o,g,b,m,a,y,p}; puan durumu bunlarla başlar';
