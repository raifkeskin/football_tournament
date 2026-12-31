-- Röportaj düzenleme: takımı sonradan değiştir (ev / deplasman / genel=null).
-- Yalnız yeni fonksiyon; mevcut veri değişmez. Eski sürümler etkilenmez.

create or replace function public.video_set_team(p_id uuid, p_team uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v record;
begin
  select vi.*, m.home_team_id, m.away_team_id into v
    from public.videos vi
    left join public.matches m on m.id = vi.match_id
   where vi.id = p_id;
  if v.id is null or v.match_id is null
     or not public.can_manage_season_media(v.season_id) then
    raise exception 'Yetkiniz yok.';
  end if;
  if p_team is not null and p_team not in (v.home_team_id, v.away_team_id) then
    raise exception 'Takım bu maçta yok.';
  end if;
  update public.videos set team_id = p_team where id = p_id;
  perform public._interview_news_sync(v.match_id, v.kind);
end;
$$;

create or replace function public.video_file_set_team(p_id uuid, p_team uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v record;
begin
  if not public.video_file_can_edit(p_id) then
    raise exception 'Yetkiniz yok.';
  end if;
  select f.match_id, m.home_team_id, m.away_team_id into v
    from public.video_files f
    join public.matches m on m.id = f.match_id
   where f.id = p_id;
  if v.match_id is null then
    raise exception 'Yalnız maç röportajının takımı değiştirilebilir.';
  end if;
  if p_team is not null and p_team not in (v.home_team_id, v.away_team_id) then
    raise exception 'Takım bu maçta yok.';
  end if;
  update public.video_files set team_id = p_team where id = p_id;
end;
$$;

revoke all on function public.video_set_team(uuid, uuid) from public, anon;
revoke all on function public.video_file_set_team(uuid, uuid) from public, anon;
grant execute on function public.video_set_team(uuid, uuid) to authenticated;
grant execute on function public.video_file_set_team(uuid, uuid) to authenticated;
