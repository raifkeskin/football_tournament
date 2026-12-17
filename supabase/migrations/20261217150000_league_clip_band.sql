-- Gol / önemli an MP4 bandı turnuvaya göre (B tasarımı sezonlarında):
-- null = mevcut B, 'serit' = Şerit, 'tabela' = Yayın Tabelası,
-- 'devdakika' = Dev Dakika. Yeni bantlar turnuvanın theme_primary /
-- theme_secondary renklerini kullanır. Seçim Turnuva Yönetimi › Tasarım'da
-- (admin). Yalnız ekleme: eski sürümler sütunu seçmez, etkilenmez.
alter table public.leagues add column if not exists clip_band text;
alter table public.leagues drop constraint if exists leagues_clip_band_chk;
alter table public.leagues add constraint leagues_clip_band_chk
  check (clip_band is null or clip_band in ('serit', 'tabela', 'devdakika'));
grant select (clip_band) on public.leagues to anon, authenticated;
grant update (clip_band) on public.leagues to authenticated;

-- Bosphorus: Yayın Tabelası (kullanıcı kararı 2026-12-17); diğerleri mevcut.
update public.leagues set clip_band = 'tabela' where name = 'Master Bosphorus Legends';
