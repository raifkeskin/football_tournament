-- Kadro geçmişi: season_team_players'taki her değişiklik (ekleme, çıkarma,
-- yeniden ekleme, takım ve forma numarası değişikliği, silme) kim tarafından,
-- hangi rolle ve ne zaman yapıldı. Kayıt veritabanı tetikleyicisiyle tutulur:
-- eski uygulama sürümleri, web paneli ve sunucu işlemleri dahil hiçbir yol
-- atlanamaz. İsteğe bağlı kaynak notu: set_config('roster.source', '…', true).
-- Okuma: admin, kurucu, takımın bölge sorumlusu ve takım sorumlusu.
-- Bugünden önceki değişikliklerin kimin elinden çıktığı bilinmez; eldeki
-- tarihler "geçmiş kayıt" olarak bir kez eklenir.

create table if not exists public.roster_history (
  id bigserial primary key,
  player_id uuid not null,
  season_id uuid not null,
  team_id uuid not null,
  action text not null,          -- added | removed | readded | team_changed | jersey_changed | deleted
  old_team_id uuid,
  old_jersey int,
  new_jersey int,
  actor uuid,
  actor_role text not null default 'sistem',
  source text,
  at timestamptz not null default now()
);
create index if not exists roster_history_team_idx on public.roster_history (season_id, team_id, at desc);
create index if not exists roster_history_player_idx on public.roster_history (player_id, at desc);
alter table public.roster_history enable row level security;
revoke all on public.roster_history from anon, authenticated;
grant select on public.roster_history to authenticated;
drop policy if exists roster_history_read on public.roster_history;
create policy roster_history_read on public.roster_history
  for select to authenticated
  using (public.owns_season_team(season_id, team_id)
         or public.attendance_is_manager(season_id, team_id));

-- İşlemi yapanın rolü (o takım ve sezon için).
create or replace function public.roster_actor_role(p_season_id uuid, p_team_id uuid)
returns text
language sql
stable
security definer
set search_path to ''
as $$
  select case
    when auth.uid() is null then 'sistem'
    when public.is_admin() then 'admin'
    when exists (select 1 from public.seasons s
                   join public.league_owners o on o.league_id = s.league_id
                  where s.id = p_season_id and o.user_id = auth.uid()) then 'kurucu'
    when exists (select 1 from public.season_teams st
                   join public.groups g on g.id = st.group_id
                   join public.region_owners ro on ro.region_id = g.region_id
                  where st.season_id = p_season_id and st.team_id = p_team_id
                    and ro.user_id = auth.uid()) then 'bölge sorumlusu'
    when public.attendance_is_manager(p_season_id, p_team_id) then 'takım sorumlusu'
    else 'kullanıcı'
  end
$$;
revoke all on function public.roster_actor_role(uuid, uuid) from public, anon, authenticated;

create or replace function public.roster_history_log()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_src text := nullif(current_setting('roster.source', true), '');
  v_uid uuid := auth.uid();
begin
  begin
    if tg_op = 'INSERT' then
      insert into public.roster_history (player_id, season_id, team_id, action, new_jersey,
                                         actor, actor_role, source)
      values (new.player_id, new.season_id, new.team_id,
              case when new.is_active then 'added' else 'removed' end, new.jersey_number,
              v_uid, public.roster_actor_role(new.season_id, new.team_id), v_src);
    elsif tg_op = 'DELETE' then
      insert into public.roster_history (player_id, season_id, team_id, action, old_jersey,
                                         actor, actor_role, source)
      values (old.player_id, old.season_id, old.team_id, 'deleted', old.jersey_number,
              v_uid, public.roster_actor_role(old.season_id, old.team_id), v_src);
    else
      if new.team_id is distinct from old.team_id then
        insert into public.roster_history (player_id, season_id, team_id, action, old_team_id,
                                           actor, actor_role, source)
        values (new.player_id, new.season_id, new.team_id, 'team_changed', old.team_id,
                v_uid, public.roster_actor_role(new.season_id, new.team_id), v_src);
      end if;
      if new.is_active is distinct from old.is_active then
        insert into public.roster_history (player_id, season_id, team_id, action,
                                           actor, actor_role, source)
        values (new.player_id, new.season_id, new.team_id,
                case when new.is_active then 'readded' else 'removed' end,
                v_uid, public.roster_actor_role(new.season_id, new.team_id), v_src);
      end if;
      if new.jersey_number is distinct from old.jersey_number then
        insert into public.roster_history (player_id, season_id, team_id, action,
                                           old_jersey, new_jersey, actor, actor_role, source)
        values (new.player_id, new.season_id, new.team_id, 'jersey_changed',
                old.jersey_number, new.jersey_number,
                v_uid, public.roster_actor_role(new.season_id, new.team_id), v_src);
      end if;
    end if;
  exception when others then
    -- Geçmiş yazılamasa da kadro işlemi engellenmez.
    raise warning 'roster_history_log: %', sqlerrm;
  end;
  return coalesce(new, old);
end;
$$;
revoke all on function public.roster_history_log() from public, anon, authenticated;

drop trigger if exists roster_history on public.season_team_players;
create trigger roster_history
  after insert or update or delete on public.season_team_players
  for each row execute function public.roster_history_log();

-- Geçmiş kayıt (bir kez): eklenme ve (pasifse) son değişiklik tarihi; kim bilinmiyor.
insert into public.roster_history (player_id, season_id, team_id, action, new_jersey, actor_role, source, at)
select stp.player_id, stp.season_id, stp.team_id, 'added', stp.jersey_number,
       'bilinmiyor', 'geçmiş kayıt', stp.created_at
  from public.season_team_players stp
 where not exists (select 1 from public.roster_history h where h.source = 'geçmiş kayıt');
insert into public.roster_history (player_id, season_id, team_id, action, actor_role, source, at)
select stp.player_id, stp.season_id, stp.team_id, 'removed', 'bilinmiyor', 'geçmiş kayıt',
       stp.updated_at
  from public.season_team_players stp
 where not stp.is_active
   and not exists (select 1 from public.roster_history h
                    where h.source = 'geçmiş kayıt' and h.action = 'removed');
