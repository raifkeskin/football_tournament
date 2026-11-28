-- Uygulama içi satın alma altyapısı (faz 1): turnuva sezon ücreti (maç
-- paketi) + premium abonelik. Hepsi KAPALI kurulur; uygulamada ekran yok.
-- Yalnız ekleme: mevcut tablo/fonksiyon/kural değişmez (seasons'a boş
-- sütun eklenir). Geri alma: supabase/manual/rollback_20261128120000_iap_foundation.sql
--
-- Ödeme kaydını YALNIZ sunucu yazar (edge function iap-verify / iap-notify,
-- service role): istemcinin insert/update yetkisi yok. Makbuz mağazaya
-- sorulmadan hiçbir sezon açılmaz, abonelik başlamaz.

-- 1) Ayarlar (kapılar kapalı). Ürün kimlikleri mağazada aynı adla açılır;
--    fiyat mağazada belirlenir, maç sayısı burada.
insert into public.app_settings (key, value) values
  ('iap_tournament_enabled', 'false'::jsonb),
  ('iap_premium_enabled', 'false'::jsonb),
  ('iap_billing_lock_enabled', 'false'::jsonb),
  ('iap_preview_users', '[]'::jsonb),
  ('iap_products', '{
    "tournament": [
      {"id": "mac_paketi_1",  "matches": 1},
      {"id": "mac_paketi_5",  "matches": 5},
      {"id": "mac_paketi_10", "matches": 10},
      {"id": "mac_paketi_20", "matches": 20},
      {"id": "mac_paketi_50", "matches": 50}
    ],
    "premium": [
      {"id": "premium_aylik",  "period": "month"},
      {"id": "premium_yillik", "period": "year"}
    ],
    "premium_features": []
  }'::jsonb)
on conflict (key) do nothing;

-- 2) Sezonun maç başı ücreti. Boş = ücretsiz sezon (bugünkü tüm sezonlar).
alter table public.seasons
  add column if not exists fee_per_match numeric(10,2)
  check (fee_per_match is null or fee_per_match >= 0);

-- 3) Satın alımlar (turnuva paketi + abonelik dönemleri). Aynı mağaza
--    işlemi iki kez sayılamaz: unique (platform, transaction_id).
create table if not exists public.iap_purchases (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  platform text not null check (platform in ('ios', 'android', 'manual')),
  kind text not null check (kind in ('tournament', 'premium')),
  product_id text not null,
  transaction_id text not null,
  original_transaction_id text,
  season_id uuid references public.seasons(id) on delete restrict,
  matches integer check (matches is null or matches > 0),
  price_micros bigint,
  currency text,
  environment text,
  purchased_at timestamptz,
  expires_at timestamptz,
  refunded_at timestamptz,
  note text,
  raw jsonb,
  created_at timestamptz not null default now(),
  unique (platform, transaction_id),
  check (kind <> 'tournament' or (season_id is not null and matches is not null))
);
create index if not exists iap_purchases_season_idx
  on public.iap_purchases (season_id) where season_id is not null;
create index if not exists iap_purchases_user_idx on public.iap_purchases (user_id);

alter table public.iap_purchases enable row level security;
revoke all on public.iap_purchases from anon, authenticated;
grant select on public.iap_purchases to authenticated;
create policy iap_purchases_read on public.iap_purchases
  for select to authenticated
  using (
    user_id = auth.uid()
    or public.is_admin()
    or (season_id is not null and public.owns_season(season_id))
  );

-- 4) Premium abonelik durumu (abonelik başına tek satır; yenileme/iptal/iade
--    bildirimiyle sunucu günceller).
create table if not exists public.premium_subscriptions (
  platform text not null check (platform in ('ios', 'android', 'manual')),
  original_transaction_id text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  product_id text not null,
  status text not null check (status in ('active', 'grace', 'expired', 'revoked')),
  expires_at timestamptz,
  auto_renew boolean,
  environment text,
  updated_at timestamptz not null default now(),
  primary key (platform, original_transaction_id)
);
create index if not exists premium_subscriptions_user_idx
  on public.premium_subscriptions (user_id);

alter table public.premium_subscriptions enable row level security;
revoke all on public.premium_subscriptions from anon, authenticated;
grant select on public.premium_subscriptions to authenticated;
create policy premium_subscriptions_read on public.premium_subscriptions
  for select to authenticated
  using (user_id = auth.uid() or public.is_admin());

-- 5) Premium mi? (kendi hesabı; admin başkasını sorabilir)
create or replace function public.has_premium(p_user uuid default null)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select exists (
    select 1 from public.premium_subscriptions s
    where s.user_id = coalesce(p_user, auth.uid())
      and (p_user is null or p_user = auth.uid() or public.is_admin())
      and s.status in ('active', 'grace')
      and (s.expires_at is null or s.expires_at > now())
  )
$$;
revoke all on function public.has_premium(uuid) from public, anon;
grant execute on function public.has_premium(uuid) to authenticated;

-- 6) Sezon ücret durumu: fikstürdeki maç (silinmemiş, iptal edilmemiş) ×
--    maç başı ücret; ödenen = iade edilmemiş paketlerin maç toplamı.
--    Yalnız sezon sahibi / admin görür; başkasına boş döner.
create or replace function public.season_billing(p_season uuid)
returns table (
  season_id uuid,
  fee_per_match numeric,
  total_matches integer,
  paid_matches integer,
  due_matches integer,
  due_amount numeric
)
language sql
stable
security definer
set search_path to ''
as $$
  with s as (
    select id, fee_per_match from public.seasons
    where id = p_season and deleted_at is null and public.owns_season(p_season)
  ),
  t as (
    select count(*)::int n from public.matches m
    where m.season_id = p_season and m.deleted_at is null
      and m.status <> 'cancelled'
  ),
  p as (
    select coalesce(sum(matches), 0)::int n from public.iap_purchases
    where season_id = p_season and kind = 'tournament' and refunded_at is null
  )
  select s.id, s.fee_per_match, t.n, p.n,
         greatest(t.n - p.n, 0),
         case when s.fee_per_match is null then 0
              else greatest(t.n - p.n, 0) * s.fee_per_match end
  from s, t, p
$$;
revoke all on function public.season_billing(uuid) from public, anon;
grant execute on function public.season_billing(uuid) to authenticated;

-- 7) Admin elle maç kredisi (indirim, havale istisnası, iade düzeltmesi).
create or replace function public.admin_season_credit(
  p_season uuid, p_matches integer, p_note text
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $$
declare v_id uuid;
begin
  if not public.is_admin() then raise exception 'yetki yok'; end if;
  if p_matches is null or p_matches <= 0 then raise exception 'maç sayısı'; end if;
  insert into public.iap_purchases
    (user_id, platform, kind, product_id, transaction_id, season_id,
     matches, purchased_at, note)
  values
    (auth.uid(), 'manual', 'tournament', 'elle',
     'manual-' || gen_random_uuid(), p_season, p_matches, now(), p_note)
  returning id into v_id;
  return v_id;
end $$;
revoke all on function public.admin_season_credit(uuid, integer, text) from public, anon;
grant execute on function public.admin_season_credit(uuid, integer, text) to authenticated;
