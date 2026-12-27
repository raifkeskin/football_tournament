-- 2026-12-27: Turnuva adları standart: baş harfler büyük ("Champions Master
-- League"). Afişler adı yine BÜYÜK harfle yazar (uygulamada trUpper).
-- Tamamı büyük harfle girilen ad / kısa ad kayıtta Türkçe baş harf büyüğe
-- çevrilir; karışık yazılmış ad olduğu gibi kalır. Rakam içeren kelime
-- (U19) ve kısaltmalar (FK, SK, TFF …) korunur.
-- Geri alma: rollback/turnuva-ad-standart-2026-12-27/geri_al.sql

create or replace function public.tr_title_case(t text)
returns text
language plpgsql
immutable
as $$
declare
  w text;
  out text[] := '{}';
  up constant text := 'ABCÇDEFGĞHIİJKLMNOÖPQRSŞTUÜVWXYZ';
  lo constant text := 'abcçdefgğhıijklmnoöpqrsştuüvwxyz';
  -- İngilizce "I" → "i" (CHAMPIONS → Champions); Türkçe yazımda (adda
  -- ya da kelimede Ç Ğ İ Ö Ş Ü varsa) "I" → "ı" (IŞIK → Işık).
  tr_name boolean := t ~ '[ÇĞİÖŞÜ]';
  tr_word boolean;
  rest text;
begin
  if t is null then
    return null;
  end if;
  foreach w in array regexp_split_to_array(btrim(t), '\s+') loop
    if w ~ '[0-9]' or w in ('FK', 'SK', 'GSK', 'TFF', 'AŞ', 'FC', 'AFC', 'BB') then
      out := out || w;
    else
      tr_word := tr_name or w ~ '[ÇĞİÖŞÜ]';
      rest := substr(w, 2);
      if not tr_word then
        rest := replace(rest, 'I', 'i');
      end if;
      out := out || (translate(substr(w, 1, 1), lo, up)
                     || translate(rest, up, lo));
    end if;
  end loop;
  return array_to_string(out, ' ');
end;
$$;

create or replace function public.leagues_name_case()
returns trigger
language plpgsql
as $$
begin
  -- Yalnız küçük harf içermeyen (tamamı büyük) ad çevrilir.
  if new.name is not null and new.name !~ '[a-zçğıöşü]' then
    new.name := public.tr_title_case(new.name);
  end if;
  if new.short_name is not null and new.short_name !~ '[a-zçğıöşü]' then
    new.short_name := public.tr_title_case(new.short_name);
  end if;
  return new;
end;
$$;

drop trigger if exists leagues_name_case on public.leagues;
create trigger leagues_name_case
  before insert or update of name, short_name on public.leagues
  for each row execute function public.leagues_name_case();

-- Mevcut tamamı büyük adlar.
update public.leagues
   set name = name, short_name = short_name
 where name !~ '[a-zçğıöşü]'
    or short_name !~ '[a-zçğıöşü]';
