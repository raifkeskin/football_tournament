-- Basketbol mevkisi oyuncu kaydından ayrı: aynı kişi hem futbol hem
-- basketbol oynayabilir; players.main_position (futbol) hiç değişmez.
-- Geri alma: supabase/manual/rollback_20261125130000_basketball_player_info.sql
-- Dosyada begin/commit yok.

create table if not exists public.basket_player_info (
  player_id uuid primary key references public.players(id) on delete cascade,
  position text check (position is null or position in ('PG', 'SG', 'SF', 'PF', 'C')),
  updated_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.basket_player_info enable row level security;

create policy basket_player_info_read on public.basket_player_info
  for select using (public.basketball_on());

-- Yazma: oyuncuyu düzenleyebilen (admin, kadrosundaki takımın / sezonun
-- yetkilisi) — players_update ile aynı kural.
create policy basket_player_info_write on public.basket_player_info
  for all to authenticated
  using (public.owns_player(player_id))
  with check (public.owns_player(player_id));

create trigger set_updated_at before update on public.basket_player_info
  for each row execute function public.set_updated_at();

-- Demo: basketbol demosundaki oyuncuların mevkisi.
insert into public.basket_player_info (player_id, position)
select distinct p.id, p.main_position
  from public.players p
  join public.season_team_players stp on stp.player_id = p.id
  join public.seasons s on s.id = stp.season_id
 where s.league_id = 'd0000000-0000-4000-8000-0000000000b1'
   and p.main_position in ('PG', 'SG', 'SF', 'PF', 'C')
on conflict (player_id) do nothing;
