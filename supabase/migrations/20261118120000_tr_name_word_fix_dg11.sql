-- Ad düzeltme (2026-11-18): kimlik çipinin DG11'i adı Türkçe karakterli ve
-- büyük harfle verir ("KAĞAN", "ÖZDEMİR"): artık doğrudan Türkçe kurala göre
-- "Kağan" / "Özdemir" yazılır (eskiden Türkçe harfli kelime olduğu gibi
-- kalıyordu). DG1 / arka yüz yazımında Ö ve Ü, OE ve UE olabilir
-- ("OEZDEMIR"): sözlükte Ö / Ü'lü karşılığı aranır, yoksa Ö / Ü'ye çevrilir.
create or replace function public.tr_name_word_fix(p_word text)
 returns text
 language plpgsql
 stable security definer
 set search_path to ''
as $function$
declare
  w text := btrim(coalesce(p_word, ''));
  f text;
  best text;
  low text;
  vowels text;
  c text;
begin
  if w = '' or w !~ '^[A-Za-zÇĞİIÖŞÜçğıöşü]+$' then
    return w;
  end if;
  -- Küçük harfli ve Türkçe harfli: kullanıcının yazımı, dokunulmaz.
  if w ~ '[çğöşüÇĞÖŞÜ]' and w ~ '[a-zçğıöşü]' then
    return w;
  end if;
  -- Tamamı büyük ve Türkçe harfli (DG11): doğrudan Türkçe küçük harf.
  if w ~ '[ÇĞİÖŞÜ]' and w !~ '[a-zçğıöşü]' then
    low := lower(replace(replace(w, 'I', 'ı'), 'İ', 'i'));
    c := left(low, 1);
    return case c when 'i' then 'İ' when 'ı' then 'I' else upper(c) end
           || substr(low, 2);
  end if;
  f := public._id_fold(w);
  -- Sözlük: oyuncu ad ve soyadlarındaki kelimeler (en sık yazım).
  select t.word into best
    from (
      select regexp_split_to_table(btrim(p.name), '\s+') as word from public.players p
      union all
      select regexp_split_to_table(btrim(p.surname), '\s+') from public.players p
    ) t
   where public._id_fold(t.word) = f
     and t.word ~ '^[A-ZÇĞİÖŞÜ][a-zçğıöşü]+$'
   group by t.word
   order by (t.word ~ '[çğöşüıiÇĞÖŞÜİ]') desc, count(*) desc, t.word
   limit 1;
  if best is not null then
    return best;
  end if;
  -- OE / UE (Ö / Ü'nün harfsiz yazımı): sözlükte Ö / Ü'lü karşılık.
  if upper(w) ~ '(OE|UE)' then
    select t.word into best
      from (
        select regexp_split_to_table(btrim(p.name), '\s+') as word from public.players p
        union all
        select regexp_split_to_table(btrim(p.surname), '\s+') from public.players p
      ) t
     where public._id_fold(t.word)
             = replace(replace(f, 'OE', 'O'), 'UE', 'U')
       and t.word ~ '^[A-ZÇĞİÖŞÜ][a-zçğıöşü]+$'
       and t.word ~ '[öüÖÜ]'
     group by t.word
     order by count(*) desc, t.word
     limit 1;
    if best is not null then
      return best;
    end if;
  end if;
  -- Sözlükte yok: Türkçe küçük harf, ı/i ünlü uyumuyla.
  low := replace(replace(w, 'I', 'ı'), 'İ', 'i');
  low := lower(low);
  if w !~ '[a-z]' then
    low := replace(replace(low, 'oe', 'ö'), 'ue', 'ü');
  end if;
  vowels := regexp_replace(low, '[^aeıioöuü]', '', 'g');
  if position('ı' in low) > 0 then
    if regexp_replace(vowels, '[ıi]', '', 'g') ~ '^[eöü]+$' then
      low := replace(low, 'ı', 'i');
    end if;
  end if;
  c := left(low, 1);
  return case c when 'i' then 'İ' when 'ı' then 'I' else upper(c) end || substr(low, 2);
end;
$function$;
