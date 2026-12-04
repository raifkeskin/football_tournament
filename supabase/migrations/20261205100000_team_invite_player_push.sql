-- Takım daveti: kayıtlı oyuncuya bildirim (2026-12-05, kullanıcı onayı).
-- Takım sorumlusu uygulamada kayıtlı bir numarayı davet ettiğinde (ya da
-- cron, eski sürümle kaydolanı eşleştirdiğinde) oyuncuya telefon + uygulama
-- içi bildirim gider: "Kadroya eklendin" / "Kadro daveti onayda".
-- Oyuncu davetini (bildirimden kadro sayfasını açmak için) okuyabilir.
-- Geri alma: supabase/manual/rollback_20261205100000_team_invite_player_push.sql

create or replace function public.team_invite_resolve(p_invite_id uuid, p_player_id uuid)
 returns text
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  inv public.team_invites;
  v_cur public.season_team_players;
  v_started boolean;
  v_team text;
  v_player text;
  v_pa uuid;
  v_result text;
  v_staff uuid[];
  v_player_uid uuid;
  v_season text;
begin
  select * into inv from public.team_invites where id = p_invite_id for update;
  if not found or inv.status <> 'pending' then
    return coalesce(inv.status, 'missing');
  end if;

  select t.name into v_team from public.teams t where t.id = inv.team_id;
  select trim(concat_ws(' ', p.name, p.surname)), p.auth_uid
    into v_player, v_player_uid
    from public.players p where p.id = p_player_id;
  select trim(concat_ws(' · ', l.name, s.name)) into v_season
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = inv.season_id;

  select * into v_cur from public.season_team_players
   where season_id = inv.season_id and player_id = p_player_id;

  if found and v_cur.is_active and v_cur.team_id = inv.team_id then
    v_result := 'already';
  elsif found and v_cur.is_active then
    v_result := 'blocked';
  else
    select s.start_date is not null
           and (now() at time zone 'Europe/Istanbul')::date >= s.start_date
      into v_started
      from public.seasons s where s.id = inv.season_id;

    if not coalesce(v_started, false) then
      if v_cur.id is not null then
        update public.season_team_players
           set team_id = inv.team_id, is_active = true
         where id = v_cur.id;
      else
        insert into public.season_team_players (season_id, team_id, player_id, is_active)
        values (inv.season_id, inv.team_id, p_player_id, true);
      end if;
      v_result := 'joined';
    else
      -- Açık talebi varsa yenisi açılmaz (tek açık talep kuralı).
      select pa.id into v_pa from public.pending_actions pa
       where pa.status = 'pending' and pa.action_type = 'roster_add'
         and pa.season_id = inv.season_id
         and pa.payload ->> 'player_id' = p_player_id::text
       limit 1;
      if v_pa is null then
        perform set_config('app.team_invite', 'on', true);
        insert into public.pending_actions (action_type, season_id, team_id, payload)
        values ('roster_add', inv.season_id, inv.team_id,
                jsonb_build_object('player_id', p_player_id,
                                   'invite_id', inv.id,
                                   'source', 'invite'))
        returning id into v_pa;
        perform set_config('app.team_invite', '', true);
      end if;
      v_result := 'awaiting';
    end if;
  end if;

  update public.team_invites
     set status = case v_result when 'already' then 'joined' else v_result end,
         player_id = p_player_id,
         pending_action_id = v_pa,
         note = case v_result
                  when 'blocked' then 'Oyuncu bu sezon başka bir takımda kayıtlı.'
                  else null end,
         resolved_at = now()
   where id = inv.id;

  -- Bildirimler (hata akışı bozmasın).
  begin
    if v_result = 'joined' then
      v_staff := public.team_invite_staff(inv.season_id, inv.team_id);
      perform public.push_send(
        v_staff,
        'Kadroya yeni oyuncu',
        coalesce(v_player, 'Bir oyuncu') || ', ' || coalesce(v_team, 'takım')
          || ' kadrosuna davetle katıldı.',
        '/', 'teaminv-' || inv.id);
      perform public.push_send(
        array[inv.created_by],
        'Davetin kabul edildi',
        coalesce(v_player, 'Oyuncu') || ' ' || coalesce(v_team, 'takımın')
          || ' kadrosuna eklendi.',
        '/', 'teaminv-' || inv.id);
    elsif v_result = 'awaiting' then
      perform public.push_send(
        array[inv.created_by],
        'Davet onay bekliyor',
        coalesce(v_player, 'Oyuncu') || ' kaydoldu; lig başladığı için kadroya '
          || 'ekleme turnuva sorumlusunun onayını bekliyor.',
        '/', 'teaminv-' || inv.id);
    elsif v_result = 'blocked' then
      perform public.push_send(
        array[inv.created_by],
        'Davet tamamlanamadı',
        coalesce(v_player, 'Oyuncu') || ' bu sezon başka bir takımda kayıtlı.',
        '/', 'teaminv-' || inv.id);
    end if;
  exception when others then
    raise warning 'team_invite_resolve push: %', sqlerrm;
  end;

  -- Oyuncunun kendisine (hesabı varsa): takım sorumlusu kayıtlı numarayı
  -- davet ettiğinde ve cron eşleştirdiğinde. Uygulamadan kendi kabulünde
  -- sonuç ekranda gösterildiği için bildirim gönderilmez.
  begin
    if v_player_uid is not null
       and v_result in ('joined', 'awaiting')
       and (auth.uid() is distinct from v_player_uid
            or coalesce(current_setting('app.team_invite_cron', true), '') = 'on') then
      perform public.push_send(
        array[v_player_uid],
        case v_result when 'joined' then 'Kadroya eklendin'
                      else 'Kadro daveti onayda' end,
        case v_result
          when 'joined' then coalesce(v_team, 'Takım') || ' seni '
            || coalesce(v_season || ' ', '') || 'kadrosuna ekledi.'
          else coalesce(v_team, 'Takım') || ' seni kadrosuna davet etti; lig '
            || 'başladığı için turnuva onayı bekleniyor.'
        end,
        '/', 'teaminv-' || inv.id, true);
    end if;
  exception when others then
    raise warning 'team_invite_resolve player push: %', sqlerrm;
  end;

  return v_result;
end;
$function$;

create or replace function public.process_team_invites()
 returns integer
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  r record;
  n integer := 0;
begin
  update public.team_invites
     set status = 'expired', resolved_at = now()
   where status = 'pending' and expires_at <= now();

  for r in
    select distinct on (i.id) i.id, p.id as player_id, p.auth_uid
      from public.team_invites i
      join public.players p on public.phone_raw10(p.phone) = i.phone
     where i.status = 'pending' and i.expires_at > now()
       and p.auth_uid is not null
     order by i.id, p.created_at desc nulls last
  loop
    begin
      -- Oyuncunun kendi kabulü gibi işlenir: talep sahibi oyuncu olur (onay
      -- sonucu bildirimi ona gider), kadro kuralları onun yetkisiyle çalışır.
      perform set_config('request.jwt.claims',
        jsonb_build_object('sub', r.auth_uid, 'role', 'authenticated')::text,
        true);
      perform set_config('app.team_invite_cron', 'on', true);
      perform public.team_invite_resolve(r.id, r.player_id);
      n := n + 1;
    exception when others then
      raise warning 'process_team_invites %: %', r.id, sqlerrm;
    end;
    perform set_config('request.jwt.claims', '', true);
    perform set_config('app.team_invite_cron', '', true);
  end loop;
  return n;
end;
$function$;

drop policy if exists team_invites_read_own on public.team_invites;
create policy team_invites_read_own on public.team_invites
  for select to authenticated
  using (exists (select 1 from public.players p
                  where p.id = player_id and p.auth_uid = auth.uid()));

revoke all on function public.team_invite_resolve(uuid, uuid) from public, anon, authenticated;
revoke all on function public.process_team_invites() from public, anon, authenticated;
