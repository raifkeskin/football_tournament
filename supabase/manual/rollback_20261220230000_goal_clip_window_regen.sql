-- Geri alma: gol kesiti saniye değişikliğinde yeniden hazırlama kaldırılır.
CREATE OR REPLACE FUNCTION public.match_clips_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  e record;
begin
  if new.kind = 'goal' then
    -- Geç bağlanan olay: kesitte atan yoksa olaydan alınır; MP4 atansız
    -- hazırlanmışsa yeniden hazırlanır.
    if tg_op = 'UPDATE' and new.match_event_id is not null
       and new.match_event_id is distinct from old.match_event_id
       and new.player_id is null then
      select player_id into e from public.match_events where id = new.match_event_id;
      if e.player_id is not null then
        new.player_id := e.player_id;
        -- Yayındaki video yenisi hazır olana kadar kalır (tools/goal_clips
        -- 'yeniden' işaretiyle doğrudan yayına yazar); yayına açılmamış
        -- (bekleme alanındaki) video atılır, normal yoldan hazırlanır.
        if old.story_url is not null then
          new.clip_tries := 0; new.clip_error := 'yeniden: gol düzenlendi';
        elsif old.staged_story_url is not null then
          new.staged_clip_url := null; new.staged_story_url := null;
          new.clip_tries := 0; new.clip_error := null;
        end if;
      end if;
    end if;
    -- Otomatik onay: atan bilinmiyorsa onay bekler.
    if new.status = 'approved'
       and (tg_op = 'INSERT' or old.status is distinct from 'approved')
       and auth.uid() is null
       and not public._goal_clip_scorer_known(new.match_id, new.match_event_id,
             new.player_id, new.team_id, new.minute) then
      new.status := 'pending';
    end if;
  elsif tg_op = 'UPDATE' and new.approve_after_clip
        and new.clip_url is not null
        and new.clip_url is distinct from old.clip_url
        and coalesce(new.clip_error, '') = '' then
    -- Önemli an yeniden hazırlandı: "Üret ve Onayla" ise onaylanır.
    new.approve_after_clip := false;
    if new.status = 'pending' then
      new.status := 'approved';
      new.reviewed_at := now();
    end if;
  end if;
  return new;
end;
$function$;
