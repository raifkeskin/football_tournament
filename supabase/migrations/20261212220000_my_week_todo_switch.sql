-- Sana Özel "!" sekmesi (kimlik / sağlık beyanı ana sayfadan karta). Kapalıyken
-- yalnız admin görür. Geri alma: delete from public.app_settings where key = 'my_week_todo_enabled';
insert into public.app_settings (key, value) values ('my_week_todo_enabled', 'false'::jsonb)
on conflict (key) do nothing;
