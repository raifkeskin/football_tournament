-- 20261217120000_poster_templates_styled geri alma: tasarımları kaldırır;
-- seçmiş turnuvaların türleri turnuva genel tasarımına / kodlu afişe düşer.
begin;
delete from public.poster_templates where key in ('dalga', 'forma', 'bolme');
commit;
