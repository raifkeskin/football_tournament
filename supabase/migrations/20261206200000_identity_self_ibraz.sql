-- Kimliği doğrulanmamış futbolcu (telefonla eşleşip SMS ile giriş yapan):
-- kendi kaydı için kimlik ibrazı başlatır; durumunu okur. Yeni sürüm
-- kullanır; eski sürümler etkilenmez.
-- Ana sayfa kartı / gol-afiş yönlendirmesi anahtarı: identity_media_lock_enabled.
-- Geri alma: supabase/manual/rollback_20261206200000_identity_self_ibraz.sql

insert into public.app_settings (key, value)
values ('identity_media_lock_enabled', 'true'::jsonb)
on conflict (key) do nothing;

-- Kendi kimlik durumum: futbolcu kaydı, doğrulama (nfc / ibraz), ibraz
-- bekliyor mu, kadrodaki takım (son sezon).
create or replace function public.my_identity_state()
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select case when p.id is null then jsonb_build_object('player', false)
  else jsonb_build_object(
    'player', true,
    'player_id', p.id,
    'name', trim(coalesce(p.name::text, '') || ' ' || coalesce(p.surname, '')),
    'verified', (select v.method from public.player_verifications v
                  where v.player_id = p.id limit 1),
    'pending', exists (select 1 from public.identity_pending ip where ip.player_id = p.id),
    'team', (select jsonb_build_object('team', t.name, 'league', l.name,
                                       'season', s.name, 'jersey', stp.jersey_number)
               from public.season_team_players stp
               join public.teams t on t.id = stp.team_id
               join public.seasons s on s.id = stp.season_id
               join public.leagues l on l.id = s.league_id
              where stp.player_id = p.id and coalesce(stp.is_active, true)
              order by s.start_date desc nulls last limit 1)
  ) end
  from (select 1) x
  left join public.players p on p.auth_uid = auth.uid()
$$;
revoke all on function public.my_identity_state() from public, anon;
grant execute on function public.my_identity_state() to authenticated;

-- Kendi kaydım için kimlik ibrazı: TC kontrol edilir, onaya kadar açık
-- bekler (onay/ret'te silinir); onaylayan kimliği görüp ad/doğum tarihini
-- karşılaştırır.
create or replace function public.identity_self_ibraz(p_tc text, p_birth date default null)
returns text
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_uid uuid := auth.uid();
  v_player uuid;
  v_hash text;
begin
  if v_uid is null then
    return 'auth';
  end if;
  if not public.ibraz_flag('ibraz_enabled') then
    return 'closed';
  end if;
  select id into v_player from public.players where auth_uid = v_uid;
  if v_player is null then
    return 'no_player';
  end if;
  if exists (select 1 from public.player_verifications v where v.player_id = v_player) then
    return 'already_verified';
  end if;
  if not public.tc_valid(p_tc) then
    return 'invalid_tc';
  end if;
  v_hash := public._identity_hash(p_tc);
  if exists (select 1 from public.player_verifications v where v.tc_hash = v_hash) then
    return 'tc_taken';
  end if;
  if exists (select 1 from public.identity_pending ip
              where ip.tc_plain = p_tc and ip.player_id <> v_player) then
    return 'tc_pending';
  end if;
  if p_birth is not null then
    update public.players set birth_date = p_birth
     where id = v_player and birth_date is null;
  end if;
  insert into public.identity_pending (player_id, tc_plain)
  values (v_player, p_tc)
  on conflict (player_id) do update set tc_plain = excluded.tc_plain, requested_at = now();
  insert into public.identity_events (player_id, action, user_id)
  values (v_player, 'self_ibraz', v_uid);
  return 'ok';
end $$;
revoke all on function public.identity_self_ibraz(text, date) from public, anon;
grant execute on function public.identity_self_ibraz(text, date) to authenticated;
