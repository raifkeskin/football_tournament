-- Pasif bölge admin'den de gizlenebilir (hidden_all). İlk kullanım:
-- Master Bosphorus Legends 2026 · İstanbul (Anadolu). Geri almak için:
--   update public.season_regions set hidden_all = false where id = '417a6e1c-052f-4591-bb67-664ae7070eb6';

alter table public.season_regions add column if not exists hidden_all boolean not null default false;

create or replace function public.passive_region_ids()
 returns setof uuid
 language sql
 stable security definer
 set search_path to ''
as $function$
  select r.id from public.season_regions r
   where r.is_active = false
     and (not public.is_admin() or r.hidden_all)
$function$;

update public.season_regions set hidden_all = true
 where id = '417a6e1c-052f-4591-bb67-664ae7070eb6' and is_active = false;
