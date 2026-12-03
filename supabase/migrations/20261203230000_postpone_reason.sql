-- Erteleme nedeni (not 38) + ertelenen maç bildirimi.
--
-- * matches.postpone_reason ('weather' | 'pitch' | 'team_request' | 'other')
--   ve postpone_note (kısa açıklama, en çok 60). Eski sürümler alanı görmez.
-- * postpone_reason_label(): "Hava durumu" … ("Diğer"de açıklama).
-- * matches_push_notify: maç ertelenince "Maç ertelendi" (neden + yeni tarih
--   ya da "daha sonra açıklanacak"), ertelenen maça tarih verilince "Ertelenen
--   maçın yeni tarihi". Telefon iki takımın futbolcu ve sorumlularına, sessiz
--   saatte yalnız uygulama içi (saat değişti bildirimiyle aynı kural).
-- Geri alma: supabase/manual/rollback_20261203230000_postpone_reason.sql

begin;

alter table public.matches
  add column if not exists postpone_reason text,
  add column if not exists postpone_note text;

alter table public.matches drop constraint if exists matches_postpone_reason_chk;
alter table public.matches add constraint matches_postpone_reason_chk
  check (postpone_reason is null
         or postpone_reason in ('weather', 'pitch', 'team_request', 'other'));
alter table public.matches drop constraint if exists matches_postpone_note_len;
alter table public.matches add constraint matches_postpone_note_len
  check (postpone_note is null or char_length(postpone_note) <= 60);

create or replace function public.postpone_reason_label(p_reason text, p_note text)
returns text
language sql
immutable
set search_path to ''
as $function$
  select case p_reason
    when 'weather' then 'Hava durumu'
    when 'pitch' then 'Saha'
    when 'team_request' then 'Takım talebi'
    when 'other' then coalesce(nullif(btrim(p_note), ''), 'Diğer')
  end
$function$;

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
  -- Ertelendi: neden ve (varsa) yeni tarih; telefon iki takıma (sessiz
  -- saat dışında), uygulama içi izleyenlere.
  if tg_op = 'UPDATE' and new.status = 'postponed'
     and old.status is distinct from 'postponed' then
    perform public.push_send_split(
      public.match_audience(new.id, false),
      case when not public.push_quiet_now()
        then public.match_team_members(new.id) else '{}'::uuid[] end,
      'Maç ertelendi',
      public.match_title(new.id)
        || coalesce(E'\nNeden: ' || public.postpone_reason_label(
             new.postpone_reason, new.postpone_note), '')
        || case
             when new.match_date is not null
               then E'\nYeni tarih: '
                 || public.tr_match_when(new.match_date, new.match_time)
             else E'\nYeni tarih daha sonra açıklanacak.'
           end,
      '/',
      'schedule-' || new.id
    );
    return new;
  end if;

  -- Ertelenen maça yeni tarih / saat verildi.
  if tg_op = 'UPDATE' and old.status = 'postponed'
     and new.status in ('postponed', 'notStarted')
     and new.match_date is not null
     and coalesce(new.match_time, '') <> ''
     and (new.match_date is distinct from old.match_date
          or new.match_time is distinct from old.match_time) then
    perform public.push_send_split(
      public.match_audience(new.id, false),
      case when not public.push_quiet_now()
        then public.match_team_members(new.id) else '{}'::uuid[] end,
      'Ertelenen maçın yeni tarihi',
      public.match_title(new.id) || E'\n' ||
        public.tr_match_when(new.match_date, new.match_time),
      '/',
      'schedule-' || new.id
    );
    return new;
  end if;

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

commit;
