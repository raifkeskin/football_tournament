-- Ceza Ekle'de açıklama boş bırakılınca uygulama penalty_reason = null
-- gönderiyor; sütun zorunlu olduğu için kayıt "violates not-null constraint"
-- ile düşüyordu. Boş açıklama '' olarak saklanır (tüm sürümler).
create or replace function public.player_penalties_reason_default()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
begin
  new.penalty_reason := coalesce(new.penalty_reason, '');
  return new;
end;
$function$;

drop trigger if exists a_player_penalties_reason_default on public.player_penalties;
create trigger a_player_penalties_reason_default
  before insert or update of penalty_reason on public.player_penalties
  for each row execute function public.player_penalties_reason_default();
