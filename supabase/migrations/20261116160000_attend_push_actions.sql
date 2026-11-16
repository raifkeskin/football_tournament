-- Katılım sorgusu bildiriminde Geliyorum / Gelemiyorum düğmeleri.
-- Düğme, uygulama açılmadan oyuncunun kalıcı kişisel anahtarıyla
-- (player_links.token) attendance_link_answer çağırır; anahtar yalnız o
-- oyuncunun cihazına giden bildirimin içinde taşınır.
--
-- Kapı: attend_push_actions_enabled (admin her zaman). Herkese açmak:
--   update app_settings set value = 'true' where key = 'attend_push_actions_enabled';
-- Eski derlemeler etkilenmez: düğmeli yerel bildirimi gösterebilen uygulama
-- sürümleri aboneliğine caps = {attend_actions} yazar; diğerlerine eski
-- bildirim gider.

insert into public.app_settings (key, value)
values ('attend_push_actions_enabled', 'false'::jsonb)
on conflict (key) do nothing;

alter table public.push_subscriptions
  add column if not exists caps text[] not null default '{}';

/** Uygulama: bu cihazın bildirim yetenekleri (yalnız kendi aboneliği). */
create or replace function public.set_push_caps(p_endpoint text, p_caps text[])
returns void
language sql
security definer
set search_path to ''
as $$
  update public.push_subscriptions
     set caps = coalesce(p_caps, '{}')
   where endpoint = p_endpoint
     and user_id = auth.uid();
$$;
revoke all on function public.set_push_caps(text, text[]) from public, anon;
grant execute on function public.set_push_caps(text, text[]) to authenticated;

/** send-push (service_role): katılım bildirimi alacak kullanıcıların kişisel
    anahtarı ve sorgusu. Kapı kapalıysa yalnız adminler döner.
    Dönüş: { "<user_id>": { "k": token, "poll": poll_id }, ... } */
create or replace function public.attendance_push_targets(p_match_id uuid, p_user_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_open boolean := coalesce(
    (select value from public.app_settings where key = 'attend_push_actions_enabled'),
    'false'::jsonb) = 'true'::jsonb;
  v_out jsonb := '{}'::jsonb;
  r record;
begin
  if p_match_id is null or p_user_ids is null then
    return v_out;
  end if;
  for r in
    select distinct on (pl.auth_uid) pl.auth_uid, pl.id as player_id, ap.id as poll_id
      from public.attendance_polls ap
      join public.players pl on pl.auth_uid = any (p_user_ids)
     where ap.match_id = p_match_id
       and ap.closed_at is null
       and public.attendance_in_roster(ap.season_id, ap.team_id, pl.id)
       and (v_open or exists (select 1 from public.admins a where a.user_id = pl.auth_uid))
     order by pl.auth_uid, ap.created_at
  loop
    insert into public.player_links (player_id) values (r.player_id)
    on conflict (player_id) do nothing;
    v_out := v_out || jsonb_build_object(r.auth_uid::text, jsonb_build_object(
      'k', (select token from public.player_links where player_id = r.player_id),
      'poll', r.poll_id));
  end loop;
  return v_out;
end;
$$;
revoke all on function public.attendance_push_targets(uuid, uuid[]) from public, anon, authenticated;
grant execute on function public.attendance_push_targets(uuid, uuid[]) to service_role;
