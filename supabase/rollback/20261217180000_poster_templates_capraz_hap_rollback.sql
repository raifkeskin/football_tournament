-- Geri alma: Çapraz / Hap sunucu tasarımları kalkar.
begin;
delete from public.poster_templates where key in ('capraz', 'hap');
commit;
