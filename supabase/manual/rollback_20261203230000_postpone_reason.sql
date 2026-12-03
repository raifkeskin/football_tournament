-- Geri alma: 20261203230000_postpone_reason (sütunlar veri kaybı olmasın diye kalır).
begin;
CREATE OR REPLACE FUNCTION public.matches_push_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  -- Sonuç
  if tg_op = 'UPDATE' and new.status = 'finished'
     and old.status is distinct from 'finished' then
    -- Her maça bir kez: bitir → düzelt → yeniden bitir tekrar göndermez.
    if not public.match_push_once(new.id, 'result') then
      return new;
    end if;
    perform public.push_send_split(
      public.match_audience(new.id, true),
      public.push_match_targets(new.id, 1),
      'Maç sonucu',
      public.match_score_text(new.id, coalesce(new.home_score, 0), coalesce(new.away_score, 0)),
      '/',
      'result-' || new.id
    );
    return new;
  end if;

  -- Maç başladı
  if tg_op = 'UPDATE' and new.status = 'live'
     and old.status = 'notStarted' then
    if not public.match_push_once(new.id, 'live') then
      return new;
    end if;
    perform public.push_send_split(
      public.match_audience(new.id, false),
      public.push_match_targets(new.id, 2),
      'Maç başladı',
      public.match_title(new.id),
      '/',
      'live-' || new.id
    );
    return new;
  end if;

  -- İlk yarı sonucu
  if tg_op = 'UPDATE' and new.status = 'halftime'
     and old.status is distinct from 'halftime' then
    perform public.push_send_split(
      public.match_audience(new.id, false),
      public.push_match_targets(new.id, 2),
      'İlk yarı sonucu',
      public.match_score_text(new.id, coalesce(new.home_score, 0), coalesce(new.away_score, 0)),
      '/',
      'live-' || new.id
    );
    return new;
  end if;

  -- Tarih / saat belirlendi ya da değişti (yalnızca oynanmamış maç).
  -- Yeni eklenen maçta yalnızca 7 gün içindekiler bildirilir (toplu
  -- fikstür girişinde onlarca bildirim gitmesin).
  if new.status = 'notStarted' and new.match_date is not null
     and coalesce(new.match_time, '') <> ''
     and (
       (tg_op = 'INSERT' and new.match_date <= current_date + 7)
       or (tg_op = 'UPDATE' and (
         new.match_date is distinct from old.match_date
         or new.match_time is distinct from old.match_time))
     ) then
    -- Saat değişti: iki takımın futbolcu ve sorumlularına telefon (sessiz
    -- saat dışında); planlandı: yalnız uygulama içi.
    perform public.push_send_split(
      public.match_audience(new.id, false),
      case
        when tg_op = 'UPDATE' and old.match_date is not null
             and not public.push_quiet_now()
          then public.match_team_members(new.id)
        else '{}'::uuid[]
      end,
      case
        when tg_op = 'UPDATE' and old.match_date is not null
          then 'Maç saati değişti'
        else 'Maç planlandı'
      end,
      public.match_title(new.id) || E'\n' ||
        public.tr_match_when(new.match_date, new.match_time),
      '/',
      'schedule-' || new.id
    );
  end if;
  return new;
end;
$function$;
drop function if exists public.postpone_reason_label(text, text);
-- alter table public.matches drop column if exists postpone_reason, drop column if exists postpone_note;
commit;
