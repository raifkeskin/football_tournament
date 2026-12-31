-- Beyaz Bant (2026-12-28): turnuva bandı beyaz zemin, turnuva renginde yazı
-- ve dolu düğmeler. Eski sürümler sütunu okumaz, bantları değişmez.
alter table public.leagues add column if not exists band_white boolean not null default false;
grant select (band_white) on public.leagues to anon, authenticated;
grant update (band_white) on public.leagues to authenticated;

-- Değişince açık uygulamalar temayı anında yeniden okusun.
create or replace function public.broadcast_league_theme()
 returns trigger language plpgsql security definer set search_path to ''
as $$
begin
  if (new.name, new.short_name, new.logo_url, new.theme_primary, new.theme_secondary,
      new.style_family, new.style_watermark, new.band_white)
     is distinct from
     (old.name, old.short_name, old.logo_url, old.theme_primary, old.theme_secondary,
      old.style_family, old.style_watermark, old.band_white) then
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
