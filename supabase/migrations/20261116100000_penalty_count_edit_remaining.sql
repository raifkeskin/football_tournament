-- Ceza maç sayısı düzenlenince kalan maç da güncellenir.
-- Önceden yalnız match_count değişiyordu; remaining_matches eski değerde
-- kalıyor, ekranda eski sayı görünüyordu (ör. 2 → 1 yapılan ceza 2 kalıyordu).
-- Oynanmış (çekilmiş) maç sayısı korunur: kalan = yeni sayı − çekilen.

create or replace function public.player_penalties_count_edit()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_served int;
begin
  if new.match_count is distinct from old.match_count
     and new.remaining_matches is not distinct from old.remaining_matches
     and old.remaining_matches is not null then
    v_served := greatest(old.match_count - old.remaining_matches, 0);
    new.remaining_matches := greatest(new.match_count - v_served, 0);
    if new.status = 'approved' then
      new.is_active := new.remaining_matches > 0;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists player_penalties_count_edit on public.player_penalties;
create trigger player_penalties_count_edit
  before update of match_count on public.player_penalties
  for each row execute function public.player_penalties_count_edit();

-- Mevcut tutarsız kayıtlar: kalan, toplamdan büyük olamaz.
update public.player_penalties
   set remaining_matches = match_count,
       is_active = case when status = 'approved' then match_count > 0 else is_active end
 where remaining_matches > match_count;
