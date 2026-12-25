-- R2 → Supabase geri dönüşü (not 50). ÇALIŞTIRMADAN ÖNCE: r2.env'e R2_KAPALI=1
-- (yeni yüklemeler yalnız Supabase). Her dosyanın Supabase kopyası durduğu için
-- adresteki Worker kökünü Supabase köküyle değiştirmek yeterli; yol aynı.
-- public şemasındaki bütün metin sütunlarını tarar, yalnız Worker adresi geçenleri günceller.
-- Kullanım: psql "$(cat ~/.config/football_tournament/db.env)" -f geri_al.sql
begin;
do $$
declare r record; n bigint;
begin
  for r in
    select c.table_name, c.column_name
      from information_schema.columns c
      join information_schema.tables t
        on t.table_schema = c.table_schema and t.table_name = c.table_name and t.table_type = 'BASE TABLE'
     where c.table_schema = 'public' and c.data_type in ('text', 'character varying')
  loop
    execute format(
      'update public.%I set %I = replace(%I, %L, %L) where %I like %L',
      r.table_name, r.column_name, r.column_name,
      'https://video.ligmasasi.workers.dev/', 'https://qxdjebzszikeslobrozf.supabase.co/',
      r.column_name, 'https://video.ligmasasi.workers.dev/%');
    get diagnostics n = row_count;
    if n > 0 then raise notice '%.%: % satır', r.table_name, r.column_name, n; end if;
  end loop;
end $$;
commit;
