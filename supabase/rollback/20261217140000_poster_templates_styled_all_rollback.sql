-- Geri alma: 3. aşama türleri kalkar (Dalga / Forma / Bölme 4 türe döner).
begin;
update public.poster_templates
set spec = spec - 'layouts_v3'
where key in ('dalga', 'forma', 'bolme');
commit;
