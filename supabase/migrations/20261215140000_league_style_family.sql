-- Turnuva Kimliği (stil aileleri): turnuva sahibi uygulamanın görünümünü
-- seçer (Klasik dışında Keskin / Gece / Renk Blok / Açık). Yalnız futbolcu,
-- taraftar ve misafir ekranlarında uygulanır; yönetim ekranları değişmez.
-- null = Klasik (bugünkü görünüm). style_watermark: bandın altında soluk
-- turnuva logosu (Klasik'te gösterilmez).
-- Yalnız ekleme: eski uygulama sürümleri sütunları tek tek seçtiği için
-- etkilenmez.
alter table public.leagues add column if not exists style_family text;
alter table public.leagues drop constraint if exists leagues_style_family_chk;
alter table public.leagues add constraint leagues_style_family_chk
  check (style_family is null or style_family in ('keskin', 'gece', 'blok', 'acik'));
alter table public.leagues add column if not exists style_watermark boolean not null default true;
grant select (style_family, style_watermark) on public.leagues to anon, authenticated;
grant update (style_family, style_watermark) on public.leagues to authenticated;

-- Seçim kapısı: kapalıyken tasarım seçimini yalnız admin görür (geliştirme
-- bitene dek). Açmak: update app_settings set value = 'true' where key = ...
insert into public.app_settings (key, value)
values ('style_families_enabled', 'false'::jsonb)
on conflict (key) do nothing;
