-- Gol kesitinin saniyeleri (başlangıç / bitiş) uygulamada değiştirilince MP4
-- yeniden hazırlanır. Önceden yalnız golcü / gol bağlantısı değişince
-- 'yeniden' işareti konuyordu; kesit düzeltmesi eski videoyu bırakıyordu.
-- Geri alma: supabase/manual/rollback_20261220230000_goal_clip_window_regen.sql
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
    -- Sorumlu kesitin başlangıç / bitiş saniyesini değiştirdi: MP4 yeni
    -- aralıktan yeniden hazırlanır (betiklerin güncellemeleri, auth.uid()
    -- boş, tetiklemez). Yayındaki video yenisi hazır olana kadar kalır.
    if tg_op = 'UPDATE' and auth.uid() is not null
       and (new.start_sec is distinct from old.start_sec
            or new.end_sec is distinct from old.end_sec) then
      if old.story_url is not null then
        new.clip_tries := 0; new.clip_error := 'yeniden: kesit düzenlendi';
      elsif old.staged_story_url is not null then
        new.staged_clip_url := null; new.staged_story_url := null;
        new.clip_tries := 0; new.clip_error := null;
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
