-- Yeni futbolcu eklerken girilen telefon başka bir futbolcuya kayıtlıysa
-- yetkiliye kimin olduğu gösterilir (yalnız futbolcu ekleyebilenler).
begin;
create or replace function public.player_phone_owner(p_phone text)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_raw text := public.phone_raw10(p_phone);
  v jsonb;
begin
  if auth.uid() is null or v_raw is null or not public.player_add_allowed() then
    return null;
  end if;
  select jsonb_build_object(
           'id', p.id,
           'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
           'teams', (select string_agg(distinct t.name, ', ')
                       from public.season_team_players s
                       join public.teams t on t.id = s.team_id
                      where s.player_id = p.id and s.is_active))
    into v
    from public.players p
   where public.phone_raw10(p.phone) = v_raw
   limit 1;
  return v;
end;
$function$;
revoke all on function public.player_phone_owner(text) from public, anon;
grant execute on function public.player_phone_owner(text) to authenticated;
commit;
