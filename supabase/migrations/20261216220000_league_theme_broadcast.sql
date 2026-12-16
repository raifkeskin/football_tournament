-- Turnuvanın görünümü (tasarım, renk, logo, ad) değişince `league:<id>`
-- konusuna yayın: açık uygulamalar temayı anında yeniden okur.
-- Dinleme yetkisi mevcut match_topics_read politikasında (can_view_league).
create or replace function public.broadcast_league_theme()
 returns trigger language plpgsql security definer set search_path to ''
as $$
begin
  if (new.name, new.short_name, new.logo_url, new.theme_primary, new.theme_secondary,
      new.style_family, new.style_watermark)
     is distinct from
     (old.name, old.short_name, old.logo_url, old.theme_primary, old.theme_secondary,
      old.style_family, old.style_watermark) then
    begin
      perform realtime.broadcast_changes(
        'league:' || new.id, 'leagues', tg_op, 'leagues', tg_table_schema, new, old
      );
    exception when others then
      raise warning 'broadcast league theme: %', sqlerrm;
    end;
  end if;
  return null;
end;
$$;

drop trigger if exists broadcast_theme on public.leagues;
create trigger broadcast_theme after update on public.leagues
  for each row execute function public.broadcast_league_theme();
