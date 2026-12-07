-- Kesitte "uzatma yok" 0 olarak gelirse null'a çevrilir (added_minute 1-30).
create or replace function public.match_clips_zero_added_minute()
returns trigger language plpgsql as $$
begin
  if new.added_minute is not null and new.added_minute <= 0 then
    new.added_minute := null;
  end if;
  return new;
end $$;
drop trigger if exists match_clips_zero_added_minute on public.match_clips;
create trigger match_clips_zero_added_minute
  before insert or update of added_minute on public.match_clips
  for each row execute function public.match_clips_zero_added_minute();
-- Geri alma:
-- drop trigger match_clips_zero_added_minute on public.match_clips;
-- drop function public.match_clips_zero_added_minute();
