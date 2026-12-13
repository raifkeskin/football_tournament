-- Kimlik eşleşmesi: kendi profili (telefonla giriş) ya da 01.01 yer tutucu
-- tarih + ad soyad tutuyorsa tam eşleşme; doğrulamada tarih karttan düzelir.
begin;
CREATE OR REPLACE FUNCTION public.identity_candidates(p_first text, p_last text, p_birth date, p_tc text)
 RETURNS TABLE(player_id uuid, name text, surname text, birth_date date, photo_url text, teams text, match_kind text, verified boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_hash text;
  v_first text := public._id_fold(p_first);
  v_first1 text := split_part(public._id_fold(p_first), ' ', 1);
  v_last text := public._id_fold(p_last);
  v_wide boolean := public._identity_wide();
begin
  perform public._identity_guard(p_tc);
  insert into public.identity_events (action, user_id)
  values ('lookup', auth.uid());
  v_hash := public._identity_hash(p_tc);

  return query
  with base as (
    select p.*, v.tc_hash,
           public._id_fold(p.surname) as f_last,
           public._id_fold(p.name) as f_first,
           split_part(public._id_fold(p.name), ' ', 1) as f_first1
      from public.players p
      left join public.player_verifications v on v.player_id = p.id
  ),
  c as (
    select b.*,
           case
             when b.tc_hash = v_hash then 'tc'
             when b.birth_date = p_birth
                  and b.f_last = v_last
                  and (b.f_first = v_first
                       or v_first like b.f_first || ' %'
                       or b.f_first like v_first || ' %')
               then 'exact'
             -- Ad soyad tutuyor ve profil kişinin kendisi (telefonla giriş)
             -- ya da profilde yalnız yıl var (01.01, aynı yıl) / tarih yok.
             when b.f_last = v_last and b.f_first1 = v_first1
                  and (b.auth_uid = auth.uid()
                       or b.birth_date is null
                       or (extract(month from b.birth_date) = 1
                           and extract(day from b.birth_date) = 1
                           and extract(year from b.birth_date) = extract(year from p_birth)))
               then 'exact'
             when b.birth_date = p_birth then 'near'
             when b.f_last = v_last and b.f_first1 = v_first1 then 'year'
             else 'name'
           end as m
      from base b
     where b.tc_hash = v_hash
        or (b.birth_date = p_birth
            and (b.f_last = v_last or b.f_first1 = v_first1))
        or (v_wide and b.f_last = v_last and b.f_first1 = v_first1)
        or (b.f_last = v_last and b.f_first1 = v_first1
            and (b.auth_uid = auth.uid()
                 or b.birth_date is null
                 or (extract(month from b.birth_date) = 1
                     and extract(day from b.birth_date) = 1
                     and extract(year from b.birth_date) = extract(year from p_birth))))
        or (v_wide
            and extract(year from b.birth_date) = extract(year from p_birth)
            and extensions.levenshtein(b.f_first1, v_first1) <= 1)
  ),
  strong as (
    select exists (select 1 from c where c.m in ('tc', 'exact', 'year')) as yes
  )
  select c.id, c.name::text, c.surname, c.birth_date, c.photo_url,
         (select string_agg(distinct t.name, ', ')
            from public.season_team_players stp
            join public.teams t on t.id = stp.team_id
           where stp.player_id = c.id and stp.is_active),
         c.m, c.tc_hash is not null and c.tc_hash <> v_hash
    from c, strong
   where c.m <> 'name' or not strong.yes
   order by case c.m when 'tc' then 0 when 'exact' then 1 when 'year' then 2
                     when 'near' then 3 else 4 end,
            c.surname, c.name
   limit 10;
end;
$function$;

CREATE OR REPLACE FUNCTION public.identity_verify(p_player_id uuid, p_first text, p_last text, p_birth date, p_tc text, p_chipless boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_hash text;
  p record;
  v_other record;
  v_wide boolean := public._identity_wide();
  v_name_ok boolean;
  v_wide_ok boolean;
  v_soft_ok boolean;
begin
  perform public._identity_guard(p_tc);
  v_hash := public._identity_hash(p_tc);

  select * into p from public.players where id = p_player_id;
  if not found then
    raise exception 'Profil bulunamadı.';
  end if;

  v_name_ok := public._id_fold(p.surname) = public._id_fold(p_last)
     or split_part(public._id_fold(p.name), ' ', 1)
        = split_part(public._id_fold(p_first), ' ', 1);
  v_wide_ok := v_wide and (
       (public._id_fold(p.surname) = public._id_fold(p_last)
        and split_part(public._id_fold(p.name), ' ', 1)
            = split_part(public._id_fold(p_first), ' ', 1))
    or (extract(year from p.birth_date) = extract(year from p_birth)
        and extensions.levenshtein(
              split_part(public._id_fold(p.name), ' ', 1),
              split_part(public._id_fold(p_first), ' ', 1)) <= 1));

  -- Ad soyad tam tutuyor; tarih farkı kabul: kendi profili (telefon
  -- eşleşmiş) ya da profilde yalnız yıl (01.01, aynı yıl) / tarih yok.
  v_soft_ok := public._id_fold(p.surname) = public._id_fold(p_last)
    and split_part(public._id_fold(p.name), ' ', 1)
        = split_part(public._id_fold(p_first), ' ', 1)
    and (p.auth_uid = auth.uid()
         or p.birth_date is null
         or (extract(month from p.birth_date) = 1 and extract(day from p.birth_date) = 1
             and extract(year from p.birth_date) = extract(year from p_birth)));
  v_wide_ok := v_wide_ok or v_soft_ok;

  if not v_wide_ok then
    if p.birth_date is distinct from p_birth then
      raise exception 'Kimlikteki doğum tarihi profille eşleşmiyor.';
    end if;
    if not v_name_ok then
      raise exception 'Kimlikteki ad soyad profille eşleşmiyor.';
    end if;
  end if;

  select v.player_id, pl.name, pl.surname into v_other
    from public.player_verifications v
    join public.players pl on pl.id = v.player_id
   where v.tc_hash = v_hash and v.player_id <> p_player_id;
  if found then
    raise exception 'Bu kimlik başka bir profile onaylı: % %.',
      v_other.name, v_other.surname;
  end if;
  if exists (select 1 from public.player_verifications
              where player_id = p_player_id and tc_hash <> v_hash) then
    raise exception 'Bu profil başka bir kimlikle onaylı. Önce onayın kaldırılması gerekir.';
  end if;

  if v_wide_ok then
    update public.players
       set birth_date = p_birth,
           name = case when public._id_fold(name) = public._id_fold(p_first)
                       then name else coalesce(public.tr_name_fix(p_first), '') end,
           surname = case when public._id_fold(surname) = public._id_fold(p_last)
                          then surname else coalesce(public.tr_name_fix(p_last), '') end
     where id = p_player_id
       and (birth_date is distinct from p_birth
            or public._id_fold(name) <> public._id_fold(p_first)
            or public._id_fold(surname) <> public._id_fold(p_last));
    if found then
      insert into public.identity_events (player_id, action, user_id)
      values (p_player_id,
              'correct: ' || coalesce(p.name, '') || ' ' || coalesce(p.surname, '')
                || ' ' || coalesce(p.birth_date::text, '-'),
              auth.uid());
    end if;
  end if;

  insert into public.player_verifications (player_id, tc_hash, method, verified_by)
  values (p_player_id, v_hash, case when p_chipless then 'ibraz' else 'nfc' end, auth.uid())
  on conflict (player_id) do update
     set method = excluded.method, verified_at = now(), verified_by = excluded.verified_by
   where public.player_verifications.method = 'ibraz' and excluded.method = 'nfc';
  insert into public.identity_events (player_id, action, user_id)
  values (p_player_id, case when p_chipless then 'verify_mrz' else 'verify' end, auth.uid());
end;
$function$;
commit;
