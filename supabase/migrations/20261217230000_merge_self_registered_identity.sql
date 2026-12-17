-- Birleştirmede kimlikten gelen ad/doğum tarihi: ibrazla ya da çiple kendi kaydı
-- yapılmış profil silinirken de taşınır (önceden yalnız tutulan profilde çip onayı
-- varsa). Örnek: Uğur Bostan 2026-12-17 (1978 yerine 1981 kaldı).

CREATE OR REPLACE FUNCTION public.merge_players(p_keep uuid, p_drop uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  fk record;
  ix record;
  cond text;
  d public.players%rowtype;
  k public.players%rowtype;
  keep_txt text := p_keep::text;
  drop_txt text := p_drop::text;
  v_self boolean;
begin
  if p_keep = p_drop then
    raise exception 'Aynı profil.';
  end if;
  select * into k from public.players where id = p_keep for update;
  select * into d from public.players where id = p_drop for update;
  if k.id is null or d.id is null then
    raise exception 'Profil bulunamadı.';
  end if;
  if k.auth_uid is not null and d.auth_uid is not null
     and k.auth_uid <> d.auth_uid then
    raise exception 'İki profilin de ayrı hesabı var; birleştirilemez.';
  end if;

  -- Silinecek profil kendi kaydıyla açıldıysa (kimlik çipi ya da ibraz) adı ve
  -- doğum tarihi kimlikten gelir; hesap sonradan silinmiş olsa bile kalan profile taşınır.
  v_self := exists (select 1 from public.player_verifications v where v.player_id = p_drop)
         or exists (select 1 from public.identity_events e
                     where e.player_id = p_drop and e.action in ('register', 'register_ibraz'));

  for fk in
    select c.conrelid::regclass as tbl, a.attname as col, c.conrelid as rel,
           a.attnum as num
      from pg_constraint c
      join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
     where c.contype = 'f' and c.confrelid = 'public.players'::regclass
  loop
    -- Bu kolonu içeren benzersiz indekslerde çakışacak p_drop satırları silinir.
    for ix in
      select i.indkey::int[] as keys
        from pg_index i
       where i.indrelid = fk.rel and i.indisunique
         and fk.num = any (i.indkey::int[]) and not (0 = any (i.indkey::int[]))
    loop
      select string_agg(format('t2.%I is not distinct from t.%I', at.attname, at.attname), ' and ')
        into cond
        from unnest(ix.keys) as kk(n)
        join pg_attribute at on at.attrelid = fk.rel and at.attnum = kk.n
       where kk.n <> fk.num;
      execute format(
        'delete from %s t where t.%I = $2 and exists (select 1 from %s t2 where t2.%I = $1%s)',
        fk.tbl, fk.col, fk.tbl, fk.col,
        case when cond is null then '' else ' and ' || cond end)
        using p_keep, p_drop;
    end loop;
    execute format('update %s set %I = $1 where %I = $2', fk.tbl, fk.col, fk.col)
      using p_keep, p_drop;
  end loop;

  update public.identity_events set player_id = p_keep where player_id = p_drop;
  update public.news set auto_data = replace(auto_data::text, drop_txt, keep_txt)::jsonb
   where auto_data::text like '%' || drop_txt || '%';
  update public.news set poll = replace(poll::text, drop_txt, keep_txt)::jsonb
   where poll::text like '%' || drop_txt || '%';
  update public.matches set shootout = replace(shootout::text, drop_txt, keep_txt)::jsonb
   where shootout::text like '%' || drop_txt || '%';
  update public.pending_actions set payload = replace(payload::text, drop_txt, keep_txt)::jsonb
   where payload::text like '%' || drop_txt || '%';

  -- Yeni profilin hesap ve kimlik bilgileri eskisine; önce yeni profil silinir
  -- (telefon / ad-soyad-doğum benzersizliği çakışmasın).
  delete from public.players where id = p_drop;
  update public.players
     set auth_uid = coalesce(d.auth_uid, k.auth_uid),
         phone = coalesce(d.phone, k.phone),
         photo_url = coalesce(k.photo_url, d.photo_url),
         main_position = coalesce(k.main_position, d.main_position),
         sub_position = coalesce(k.sub_position, d.sub_position),
         preferred_foot = coalesce(k.preferred_foot, d.preferred_foot),
         height = coalesce(k.height, d.height),
         weight = coalesce(k.weight, d.weight)
   where id = p_keep;
  -- Kimlikle onaylı yeni profilin adı ve doğum tarihi (çakışırsa eskisi kalır).
  if v_self or exists (select 1 from public.player_verifications v where v.player_id = p_keep) then
    begin
      update public.players
         set name = case when public._id_fold(name) = public._id_fold(d.name)
                         then name else d.name end,
             surname = case when public._id_fold(surname) = public._id_fold(d.surname)
                            then surname else d.surname end,
             birth_date = d.birth_date
       where id = p_keep;
    exception when unique_violation then
      null;
    end;
  end if;
end;
$function$;
