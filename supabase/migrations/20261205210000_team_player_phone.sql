-- Takım sorumlusu kadrodaki futbolcunun telefonunu ekler / değiştirir.
--
-- Kural: futbolcu uygulamaya kayıtlı değilse (players.auth_uid boş) numarası
-- eklenebilir ya da değiştirilebilir; kayıtlıysa değiştirilemez. Yetki
-- team_app_adoption ile aynı (team_adoption_allowed: admin; kapı açıkken
-- kurucu, bölge sorumlusu, takım sorumlusu). Numara kaydedilince
-- players_link_auth tetikleyicisi o numarayla açılmış hesap varsa bağlar.
--
-- Her değişiklik player_phone_log'a yazılır (eski/yeni numara, kim);
-- tabloyu yalnız sunucu okur (RLS açık, politika yok).
--
-- team_app_adoption: telefon geçerliliği (phone_ok), kimlik onayı (verified),
-- sayıları ve takım adı/logosu eklendi (ana sayfa takım özeti kartı). Eski
-- sürümler yeni alanları yok sayar.

create table if not exists public.player_phone_log (
  id bigint generated always as identity primary key,
  player_id uuid not null references public.players(id) on delete cascade,
  season_id uuid,
  team_id uuid,
  old_phone text,
  new_phone text,
  linked boolean not null default false,
  actor uuid,
  at timestamptz not null default now()
);
alter table public.player_phone_log enable row level security;
revoke all on public.player_phone_log from public, anon, authenticated;
create index if not exists player_phone_log_player_idx
  on public.player_phone_log (player_id, at desc);

create or replace function public.team_set_player_phone(
  p_season_id uuid,
  p_team_id uuid,
  p_player_id uuid,
  p_phone text
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_old text;
  v_auth uuid;
  v_new_auth uuid;
begin
  if not public.team_adoption_allowed(p_season_id, p_team_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if not exists (
    select 1 from public.season_team_players stp
     where stp.season_id = p_season_id
       and stp.team_id = p_team_id
       and stp.player_id = p_player_id
       and stp.is_active
  ) then
    return jsonb_build_object('ok', false, 'error', 'not_in_roster');
  end if;

  select p.phone, p.auth_uid into v_old, v_auth
    from public.players p where p.id = p_player_id
     for update;
  if v_auth is not null then
    return jsonb_build_object('ok', false, 'error', 'registered');
  end if;
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid');
  end if;
  if public.phone_raw10(v_old) = v_raw then
    return jsonb_build_object('ok', true, 'linked', false, 'unchanged', true);
  end if;
  if exists (
    select 1 from public.players p
     where p.id <> p_player_id
       and public.phone_raw10(p.phone) = v_raw
  ) then
    return jsonb_build_object('ok', false, 'error', 'phone_taken');
  end if;

  update public.players
     set phone = v_raw
   where id = p_player_id
  returning auth_uid into v_new_auth;

  insert into public.player_phone_log
    (player_id, season_id, team_id, old_phone, new_phone, linked, actor)
  values
    (p_player_id, p_season_id, p_team_id, v_old, v_raw,
     v_new_auth is not null, auth.uid());

  return jsonb_build_object('ok', true, 'linked', v_new_auth is not null);
end;
$$;
revoke all on function public.team_set_player_phone(uuid, uuid, uuid, text)
  from public, anon;
grant execute on function public.team_set_player_phone(uuid, uuid, uuid, text)
  to authenticated;

create or replace function public.team_app_adoption(p_season_id uuid, p_team_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if not public.team_adoption_allowed(p_season_id, p_team_id) then
    return null;
  end if;
  return (
    with r as (
      select p.id,
             trim(concat_ws(' ', nullif(trim(p.name), ''),
                                 nullif(trim(p.surname), ''))) as name,
             p.auth_uid is not null as registered,
             nullif(trim(coalesce(p.phone, '')), '') is not null as has_phone,
             coalesce(public.phone_raw10(p.phone), '') ~ '^5[0-9]{9}$' as phone_ok,
             exists (select 1 from public.player_verifications v
                      where v.player_id = p.id) as verified,
             p.auth_uid is null and coalesce(p.phone, '') ~ '^5[0-9]{9}$' as can_invite,
             p.auth_uid is null as can_share,
             (select count(*) from public.match_highlights h
                join public.matches m on m.id = h.match_id
               where h.player_id = p.id
                 and h.kind = 'goal'
                 and h.status = 'approved'
                 and coalesce(h.video_id, '') <> ''
                 and m.season_id = p_season_id
                 and m.deleted_at is null
                 and public._invite_own_goal(h.match_event_id, h.player_id)) as videos,
             (select max(i.created_at) from public.player_invites i
               where i.player_id = p.id) as invited_at
        from public.players p
       where p.id in (
         select stp.player_id from public.season_team_players stp
          where stp.season_id = p_season_id
            and stp.team_id = p_team_id
            and stp.is_active)
    )
    select jsonb_build_object(
      'team_name', (select t.name from public.teams t where t.id = p_team_id),
      'logo_url', (select t.logo_url from public.teams t where t.id = p_team_id),
      'total', (select count(*) from r),
      'registered', (select count(*) from r where registered),
      'with_phone', (select count(*) from r where has_phone),
      'phone_ok', (select count(*) from r where phone_ok),
      'verified', (select count(*) from r where verified),
      'players', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', id, 'name', name,
                 'registered', registered, 'has_phone', has_phone,
                 'phone_ok', phone_ok, 'verified', verified,
                 'can_invite', can_invite, 'can_share', can_share,
                 'videos', videos, 'invited_at', invited_at)
               order by registered, videos desc, can_invite desc, has_phone desc, name)
          from r), '[]'::jsonb)
    )
  );
end;
$$;
