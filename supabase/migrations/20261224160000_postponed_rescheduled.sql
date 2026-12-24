-- Ertelenen maça yeni tarih + saat girilince maç normal oynanacak maç olur
-- (fikstür, Sana Özel, Bugün, katılım, afiş, bildirim diğer maçlar gibi);
-- yalnız "ERTELEME MAÇI" işareti için was_postponed = true kalır.
-- Bildirim (matches_push_notify) old.status = 'postponed' → notStarted
-- geçişini zaten "Ertelenen maçın yeni tarihi" olarak gönderiyor.
alter table public.matches
  add column if not exists was_postponed boolean not null default false;

create or replace function public.matches_postponed_rescheduled()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
begin
  if old.status = 'postponed' and new.status = 'postponed'
     and new.match_date is not null
     and coalesce(new.match_time, '') <> ''
     and (new.match_date is distinct from old.match_date
          or new.match_time is distinct from old.match_time) then
    new.status := 'notStarted';
    new.was_postponed := true;
    new.postpone_reason := null;
    new.postpone_note := null;
  end if;
  return new;
end;
$function$;

drop trigger if exists matches_postponed_rescheduled on public.matches;
create trigger matches_postponed_rescheduled
  before update of status, match_date, match_time on public.matches
  for each row execute function public.matches_postponed_rescheduled();

-- Tarihi girilmiş ama "ertelendi" kalmış maçlar.
update public.matches
   set status = 'notStarted', was_postponed = true,
       postpone_reason = null, postpone_note = null
 where status = 'postponed' and deleted_at is null
   and match_date >= current_date and coalesce(match_time, '') <> '';
