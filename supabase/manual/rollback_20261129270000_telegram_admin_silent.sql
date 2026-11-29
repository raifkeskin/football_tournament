-- Geri alma: eski telegram_notify ve clip_missing_alert.
CREATE OR REPLACE FUNCTION public.telegram_notify(p_user_ids uuid[], p_text text, p_buttons jsonb DEFAULT NULL::jsonb, p_photo text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_chat bigint;
  v_markup jsonb;
  v_id bigint;
  v_quiet boolean := public.telegram_quiet_now();
  v_until timestamptz := public.telegram_quiet_until();
begin
  if not exists (
    select 1 from public.app_private_settings
    where key = 'telegram_bot_token' and coalesce(value, '') <> ''
  ) then
    return;
  end if;

  v_markup := jsonb_build_object(
    'inline_keyboard',
    coalesce(p_buttons, '[]'::jsonb) || jsonb_build_array(jsonb_build_array(
      jsonb_build_object('text', 'Siteyi Aç', 'url', 'https://ligmasasi.com')
    ))
  );

  for v_chat in
    select distinct chat_id from public.telegram_links where user_id = any (p_user_ids)
  loop
    if coalesce(p_photo, '') <> '' then
      insert into public.telegram_outbox (method, body, status, send_after)
      values ('sendPhoto', jsonb_build_object('chat_id', v_chat, 'photo', p_photo,
                                              'caption', p_text, 'reply_markup', v_markup),
              case when v_quiet then 'queued' else 'pending' end,
              case when v_quiet then v_until end)
      returning id into v_id;
    else
      insert into public.telegram_outbox (method, body, status, send_after)
      values ('sendMessage', jsonb_build_object('chat_id', v_chat, 'text', p_text,
                                                'reply_markup', v_markup),
              case when v_quiet then 'queued' else 'pending' end,
              case when v_quiet then v_until end)
      returning id into v_id;
    end if;
    if not v_quiet then
      perform public.telegram_outbox_send(v_id);
    end if;
  end loop;
exception when others then
  raise warning 'telegram_notify: %', sqlerrm;
end;
$function$;

CREATE OR REPLACE FUNCTION public.clip_missing_alert()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_admins uuid[] := (select array_agg(user_id) from public.admins where user_id is not null);
  r record;
begin
  if v_admins is null or public.telegram_quiet_now() then
    return;
  end if;
  for r in
    select h.match_id,
           th.name as hn, ta.name as an,
           count(*) as n,
           string_agg(distinct h.minute::text, ', ') as mins,
           max(left(coalesce(h.clip_error, ''), 120)) as err,
           max(h.clip_tries) as tries
      from public.match_highlights h
      join public.matches m on m.id = h.match_id
      join public.leagues lg on lg.id = m.league_id
      join public.teams th on th.id = m.home_team_id
      join public.teams ta on ta.id = m.away_team_id
     where h.kind = 'goal' and h.status = 'approved'
       and h.video_id !~ '^http'
       and h.story_url is null
       and h.clip_alerted_at is null
       and m.status = 'finished'
       and lg.status = 'active' and coalesce(lg.is_active, true)
       and coalesce(h.reviewed_at, h.created_at) < now() - interval '3 hours'
       and coalesce(h.reviewed_at, h.created_at) > now() - interval '21 days'
     group by h.match_id, th.name, ta.name
  loop
    perform public.telegram_notify(
      v_admins,
      '⚠️ Gol videosu (MP4) üretilmedi: ' || r.hn || ' – ' || r.an
        || E'\n' || r.n || ' gol (' || r.mins || E'. dk) 3 saattir bekliyor.'
        || case when r.tries >= 3 then E'\n3 deneme de başarısız.' else E'\nMac işi kapalı olabilir.' end
        || case when r.err <> '' then E'\nSon hata: ' || r.err else '' end);
    update public.match_highlights h
       set clip_alerted_at = now()
     where h.match_id = r.match_id and h.kind = 'goal' and h.status = 'approved'
       and h.story_url is null and h.clip_alerted_at is null;
  end loop;
end;
$function$;
