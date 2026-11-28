-- Geri alma: 20261129100000_iap_preview_admin (Üyelik Yönetimi deneme listesi).
-- Yalnız fonksiyonlar silinir; iap_preview_users listesi olduğu gibi kalır.
drop function if exists public.admin_iap_preview_add(text);
drop function if exists public.admin_iap_preview_remove(uuid);
drop function if exists public.admin_iap_preview_list();
