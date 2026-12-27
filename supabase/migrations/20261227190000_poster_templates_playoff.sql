-- Play-Off afişi: afiş ailelerine 'playoff' yerleşimi (2026-12-27).
-- Yeni anahtar layouts_v5 = ailenin güncel yerleşimleri + playoff. Önceki
-- sürümler layouts_v4/v3/v2/layouts okur; v5'i görmez, etkilenmez.
-- Geri alma: update public.poster_templates set spec = spec - 'layouts_v5';
update public.poster_templates
   set spec = spec || jsonb_build_object('layouts_v5',
         coalesce(spec -> 'layouts_v4', spec -> 'layouts_v3', spec -> 'layouts_v2', spec -> 'layouts')
         || jsonb_build_object('playoff',
              case when key = 'arena' then
                '{"post":[{"type":"head","rect":[0.07,0.035,0.86,0.17]},{"type":"bracket","rect":[0.05,0.225,0.9,0.65]},{"type":"brand","rect":[0.0,0.89,1.0,0.05]}],
                  "story":[{"type":"head","rect":[0.07,0.05,0.86,0.14]},{"type":"bracket","rect":[0.05,0.25,0.9,0.58]},{"type":"brand","rect":[0.0,0.89,1.0,0.035]}]}'::jsonb
              else
                '{"post":[{"rect":[0,0,1,1],"type":"styled"}],"story":[{"rect":[0,0,1,1],"type":"styled"}]}'::jsonb
              end))
 where key in ('arena', 'dalga', 'forma', 'bolme', 'capraz', 'hap');
