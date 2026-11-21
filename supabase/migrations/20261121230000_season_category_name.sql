-- Yaş kategorisi (veteran +40 / +47 gibi): sezonun alt başlığı "+" ile
-- başlıyorsa standart ada eklenir: "2026 Sezonu +40". Aynı turnuvada aynı yıl
-- birden çok kategori sezonu açılabilir. Alt başlığı başka (ör. "Yaz Ligi")
-- olan sezonların adı değişmez.
create or replace function public.seasons_standard_name()
returns trigger
language plpgsql
set search_path to ''
as $$
begin
  new.name := extract(year from new.start_date)::integer || ' Sezonu'
    || case when trim(coalesce(new.subtitle, '')) ~ '^\+[0-9]+'
            then ' ' || trim(new.subtitle) else '' end;
  return new;
end;
$$;
