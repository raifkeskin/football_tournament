-- Bosphorus krallık afişini Dalga'ya döndürür, özel tasarımı siler.
begin;
update leagues
   set poster_designs = jsonb_set(poster_designs, '{king,tpl}', '"dalga"')
 where id = '0f6166f3-2574-4654-b37a-07a00915e16a';
delete from poster_templates where key = 'bosphorus_krallik';
commit;
