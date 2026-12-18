-- Ana sayfa kart sırası.
-- * user_home_prefs: kişinin kendi kart sırası (hesapta; telefon değişse de
--   kalır). Satırı olmayan kişi varsayılan sırayı görür.
-- * Varsayılan sıra app_settings 'home_card_order' anahtarında (admin
--   Admin Paneli'nden ayarlar; yoksa uygulamadaki sıra).
-- Eski sürümler etkilenmez (yeni tablo; eski sürüm okumaz).
-- Geri alma: supabase/rollback/20261218200000_home_card_order_rollback.sql

create table if not exists public.user_home_prefs (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  card_order text[] not null default '{}',
  updated_at timestamptz not null default now()
);
alter table public.user_home_prefs enable row level security;
revoke all on public.user_home_prefs from anon;
grant select, insert, update, delete on public.user_home_prefs to authenticated;
drop policy if exists user_home_prefs_own on public.user_home_prefs;
create policy user_home_prefs_own on public.user_home_prefs for all
  to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()) and cardinality(card_order) <= 40);
drop trigger if exists set_updated_at on public.user_home_prefs;
create trigger set_updated_at before update on public.user_home_prefs
  for each row execute function public.set_updated_at();
