-- Takım ekranı İşlemler › Ayarlar: takımın renkleri, forma tipi ve
-- Instagram adresi. Takım sorumlusu (team_managers) yalnız bunları
-- değiştirir; admin / kurucu başkan / bölge sorumlusu (owns_team) ad ve
-- kısa adı da değiştirebilir. Boş metin = alanı temizle; null ad/kısa ad =
-- dokunma.
create or replace function public.team_settings_save(
  p_team_id uuid,
  p_first_color text,
  p_second_color text,
  p_jersey_style text,
  p_instagram_url text,
  p_name text default null,
  p_short_name text default null
) returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_owner boolean := public.owns_team(p_team_id);
  v_manager boolean := exists (
    select 1 from public.team_managers
    where team_id = p_team_id and user_id = auth.uid()
  );
  v_style text := nullif(trim(coalesce(p_jersey_style, '')), '');
  v_insta text := nullif(trim(coalesce(p_instagram_url, '')), '');
begin
  if auth.uid() is null or not (v_owner or v_manager) then
    raise exception 'team_settings:forbidden';
  end if;
  if v_style is not null and v_style not in ('stripes', 'plain', 'half') then
    raise exception 'team_settings:bad_style';
  end if;
  if v_insta is not null
     and v_insta !~ '^https://www\.instagram\.com/[A-Za-z0-9._]{1,30}$' then
    raise exception 'team_settings:bad_instagram';
  end if;
  if not v_owner and (p_name is not null or p_short_name is not null) then
    raise exception 'team_settings:forbidden_name';
  end if;
  if p_name is not null and length(trim(p_name)) < 2 then
    raise exception 'team_settings:bad_name';
  end if;

  update public.teams set
    first_color = nullif(trim(coalesce(p_first_color, '')), ''),
    second_color = nullif(trim(coalesce(p_second_color, '')), ''),
    jersey_style = v_style,
    instagram_url = v_insta,
    name = coalesce(nullif(trim(p_name), ''), name),
    short_name = case
      when p_short_name is null then short_name
      else nullif(trim(p_short_name), '')
    end
  where id = p_team_id;
end;
$$;

revoke all on function public.team_settings_save(uuid, text, text, text, text, text, text) from public, anon;
grant execute on function public.team_settings_save(uuid, text, text, text, text, text, text) to authenticated;
