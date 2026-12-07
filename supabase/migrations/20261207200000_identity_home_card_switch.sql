-- Yalnız ana sayfadaki "Kimliğini doğrula / ibraz onay bekliyor" kartı kapalı
-- (yeni sürüm okur; kimlik adımı ve gol/afiş yönlendirmesi identity_media_lock_enabled ile sürer).
insert into public.app_settings (key, value) values ('identity_home_card_enabled', 'false'::jsonb)
  on conflict (key) do update set value = excluded.value;
-- Geri açma: update public.app_settings set value = 'true'::jsonb where key = 'identity_home_card_enabled';
