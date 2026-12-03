-- Geri alma: 20261204100000_transfers (transfer haberleri kalır; istenirse
-- en alttaki satır açılır).
begin;
drop trigger if exists roster_transfer_log on public.season_team_players;
drop function if exists public.roster_transfer_log();
drop function if exists public.transfer_player(uuid, uuid, uuid, integer, boolean);
drop function if exists public.roster_transfer_candidates(uuid, uuid, text, integer);
drop function if exists public.season_transfers(uuid);
drop function if exists public.transfer_publish_news(uuid);
CREATE OR REPLACE FUNCTION public.review_pending_action(p_action_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  a         public.pending_actions;
  v_player  uuid;
  v_jersey  smallint;
  v_p       jsonb;
  v_current public.season_team_players;
begin
  select * into a from public.pending_actions
  where id = p_action_id
  for update;

  if not found then
    raise exception 'Talep bulunamadı.';
  end if;
  if not (public.owns_league(a.league_id)
          or public.owns_season_team(a.season_id, a.team_id)) then
    raise exception 'Bu talebi inceleme yetkiniz yok.';
  end if;
  if a.status <> 'pending' then
    raise exception 'Talep zaten sonuçlanmış (%).', a.status;
  end if;

  if p_approve then
    v_player := nullif(a.payload ->> 'player_id', '')::uuid;
    v_jersey := nullif(a.payload ->> 'jersey_number', '')::smallint;

    if a.action_type = 'roster_add' then
      if v_player is null then
        v_p := a.payload -> 'player';
        if v_p is null
           or coalesce(trim(v_p ->> 'name'), '') = ''
           or coalesce(trim(v_p ->> 'surname'), '') = ''
           or nullif(v_p ->> 'birth_date', '') is null then
          raise exception 'Yeni oyuncu için ad, soyad ve doğum tarihi gerekli.';
        end if;
        if not public.manual_player_create_allowed() then
          raise exception 'Yeni futbolcu ekleme kapalı. Futbolcu uygulamadan kayıt olsun; sonra listeden seçin.';
        end if;
        insert into public.players (
          name, surname, birth_date, phone, main_position, preferred_foot
        ) values (
          trim(v_p ->> 'name'),
          trim(v_p ->> 'surname'),
          (v_p ->> 'birth_date')::date,
          public.phone_raw10(v_p ->> 'phone'),
          nullif(trim(v_p ->> 'main_position'), ''),
          nullif(trim(v_p ->> 'preferred_foot'), '')
        )
        returning id into v_player;
      end if;

      select * into v_current from public.season_team_players
      where season_id = a.season_id and player_id = v_player;

      if found and v_current.is_active and v_current.team_id <> a.team_id
         and coalesce((a.payload ->> 'transfer')::boolean, false) is not true then
        raise exception 'Oyuncu bu sezon başka bir takımda kayıtlı.';
      end if;

      if found then
        update public.season_team_players
        set team_id = a.team_id,
            is_active = true,
            jersey_number = coalesce(v_jersey, jersey_number)
        where id = v_current.id;
      else
        insert into public.season_team_players (
          season_id, team_id, player_id, jersey_number, is_active
        ) values (a.season_id, a.team_id, v_player, v_jersey, true);
      end if;

      -- Esameden (kimlikle) gelen talep: oyuncu o maçın esamesine de yazılır
      -- (maç başlamış ya da bitmiş olsa da; yedek olarak, listenin sonuna).
      if nullif(a.payload ->> 'match_id', '') is not null then
        insert into public.match_rosters (
          match_id, league_id, season_id, team_id, player_id, is_home,
          is_starting, jersey_number, list_order
        )
        select m.id, m.league_id, m.season_id, a.team_id, v_player,
               (m.home_team_id = a.team_id)::text, false,
               coalesce(v_jersey, (select stp.jersey_number
                                     from public.season_team_players stp
                                    where stp.season_id = a.season_id
                                      and stp.player_id = v_player
                                      and stp.is_active limit 1)),
               (select coalesce(max(mr.list_order) + 1, 0)
                  from public.match_rosters mr
                 where mr.match_id = m.id and mr.team_id = a.team_id)
          from public.matches m
         where m.id = (a.payload ->> 'match_id')::uuid
           and a.team_id in (m.home_team_id, m.away_team_id)
           and not exists (select 1 from public.match_rosters mr
                            where mr.match_id = m.id and mr.player_id = v_player);
      end if;

    elsif a.action_type = 'roster_remove' then
      update public.season_team_players
      set is_active = false
      where season_id = a.season_id
        and team_id = a.team_id
        and player_id = v_player;
      if not found then
        raise exception 'Oyuncu bu takımın kadrosunda değil.';
      end if;

    elsif a.action_type = 'jersey_change' then
      if v_jersey is not null and exists (
        select 1 from public.season_team_players
        where season_id = a.season_id and team_id = a.team_id
          and jersey_number = v_jersey and is_active
          and player_id <> v_player
      ) then
        raise exception 'Bu forma numarası takımda kullanılıyor.';
      end if;
      update public.season_team_players
      set jersey_number = v_jersey
      where season_id = a.season_id
        and team_id = a.team_id
        and player_id = v_player
        and is_active;
      if not found then
        raise exception 'Oyuncu bu takımın aktif kadrosunda değil.';
      end if;
    end if;
  end if;

  update public.pending_actions
  set status = case when p_approve then 'approved' else 'rejected' end,
      review_note = p_note,
      reviewed_by = auth.uid(),
      reviewed_at = now(),
      payload = case
        when p_approve and a.action_type = 'roster_add' and v_player is not null
          then payload || jsonb_build_object('player_id', v_player)
        else payload
      end
  where id = a.id;
end;
$function$;
CREATE OR REPLACE FUNCTION public.pending_action_text(a pending_actions)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select concat_ws(' · ',
    (select t.name from public.teams t where t.id = a.team_id),
    coalesce(
      (select nullif(trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), '')
         from public.players p
        where p.id = nullif(a.payload ->> 'player_id', '')::uuid),
      nullif(trim(coalesce(a.payload -> 'player' ->> 'name', '') || ' '
                  || coalesce(a.payload -> 'player' ->> 'surname', '')), ''),
      'Futbolcu'
    ),
    case a.action_type
      when 'roster_add' then 'kadroya ekleme'
      when 'roster_remove' then 'kadrodan çıkarma'
      when 'jersey_change' then 'forma numarası'
      else a.action_type
    end
  )
$function$;
drop table if exists public.player_transfers;
drop function if exists public.tr_ek(text, text);
drop function if exists public.in_transfer_window(uuid, timestamptz);
-- delete from public.news where auto_kind = 'transfer';
-- alter table public.news drop constraint if exists news_auto_kind_check;
-- alter table public.news add constraint news_auto_kind_check CHECK ((auto_kind = ANY (ARRAY['match_result'::text, 'week_results'::text, 'instagram'::text, 'match_preview'::text, 'day_preview'::text, 'goal_of_week'::text, 'player_of_week'::text, 'team_of_week'::text, 'week_awards'::text, 'interviews'::text, 'video'::text, 'poll'::text])));
commit;
