-- Drive maç klasörlerini fikstürle güncel tutma (2026-12-16).
-- drive_folders: klasörün bizim verdiğimiz adı ve üst klasörü saklanır;
-- maçın takımı/haftası değişince ya da maç silinince klasör BOŞSA silinip
-- güncel haliyle yeniden açılır (dolu klasöre dokunulmaz).
-- drive_folder_leagues: {lig_id: kök_klasör_id | null}. Ligin silinmemiş
-- aktif sezonları otomatik izlenir (yeni sezon için elle ekleme yok);
-- kök null ise genel kök (drive_root_folder_id). Bir turnuva ya da
-- fotoğrafçı kendi Drive'ında "LigMasasi" klasörünü servis hesabına
-- Düzenleyen olarak paylaşınca o klasörün kimliği buraya yazılır.

alter table public.drive_folders
  add column if not exists name text,
  add column if not exists parent_id text;

insert into public.app_private_settings (key, value)
values ('drive_folder_leagues', '{"1bd295b3-0b80-4591-8d0d-48d6c260ec58": null}')
on conflict (key) do nothing;
