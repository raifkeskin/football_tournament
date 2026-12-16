-- Turnuvanın Drive kök klasörü değişince (ya da kaldırılınca) o turnuvanın
-- sezon / hafta / maç / takım klasör kayıtları unutulur; drive-sync yeni
-- kökte ağacı baştan açar. Eski Drive'daki klasörlere dokunulmaz.
-- Yalnız drive-folder fonksiyonu (servis rolü) çağırır.

create or replace function public.drive_forget_league(p_league uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  with s as (
    select id from public.seasons where league_id = p_league
  ), m as (
    select id from public.matches where season_id in (select id from s)
  )
  delete from public.drive_folders d
  where d.key in (select 'season:' || id from s)
     or exists (select 1 from s where d.key like 'week:' || s.id || ':%')
     or d.key in (select 'match:' || id from m)
     or exists (select 1 from m where d.key like 'team:' || m.id || ':%');
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

revoke all on function public.drive_forget_league(uuid) from public, anon, authenticated;
