-- Bosphorus'a özel gol/asist krallığı afişi (kartlı liste). Yalnız Bosphorus:
-- satır league_id ile bağlı, seçim Bosphorus'un poster_designs.king'inde.
-- Yeni sürüm: kartlı görünüm + boyuta özel zemin. Eski sürüm: aynı zemin +
-- sade liste. Zeminler önce media/posters/<lig>/ altına yüklenir.
-- Geri alma: rollback/bosphorus_king_cards_geri_al.sql
begin;

insert into poster_templates (key, name, spec, active, sort, league_id)
values (
  'bosphorus_krallik',
  'Bosphorus Krallık',
  jsonb_build_object(
    'font', 'Barlow Condensed',
    'use_theme', false,
    'colors', jsonb_build_object('bg', '#061233', 'accent', '#FFC93C',
                                 'ink', '#FFFFFF', 'second', '#2D8CFF'),
    'background', jsonb_build_object(
      'image', 'https://qxdjebzszikeslobrozf.supabase.co/storage/v1/object/public/media/posters/0f6166f3-2574-4654-b37a-07a00915e16a/krallik_zemin_story.jpg',
      'image_story', 'https://qxdjebzszikeslobrozf.supabase.co/storage/v1/object/public/media/posters/0f6166f3-2574-4654-b37a-07a00915e16a/krallik_zemin_story.jpg',
      'image_post', 'https://qxdjebzszikeslobrozf.supabase.co/storage/v1/object/public/media/posters/0f6166f3-2574-4654-b37a-07a00915e16a/krallik_zemin_post.jpg'),
    'layouts', jsonb_build_object('king', jsonb_build_object(
      'story', jsonb_build_array(
        jsonb_build_object('type','title','style','gold','rect',jsonb_build_array(0.225,0.265,0.55,0.062)),
        jsonb_build_object('type','king','style','card','rect',jsonb_build_array(0.041,0.356,0.918,0.49)),
        jsonb_build_object('type','brand','rect',jsonb_build_array(0.62,0.955,0.36,0.03))),
      'post', jsonb_build_array(
        jsonb_build_object('type','title','style','gold','rect',jsonb_build_array(0.225,0.379,0.55,0.087)),
        jsonb_build_object('type','king','style','card','rect',jsonb_build_array(0.041,0.483,0.918,0.431)),
        jsonb_build_object('type','brand','rect',jsonb_build_array(0.62,0.945,0.36,0.04)))))
  ),
  true, 100, '0f6166f3-2574-4654-b37a-07a00915e16a'
)
on conflict (key) do update set spec = excluded.spec, league_id = excluded.league_id, active = true;

update leagues
   set poster_designs = jsonb_set(poster_designs, '{king,tpl}', '"bosphorus_krallik"')
 where id = '0f6166f3-2574-4654-b37a-07a00915e16a';

commit;
