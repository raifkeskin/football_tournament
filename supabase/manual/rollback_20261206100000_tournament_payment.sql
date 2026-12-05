-- Geri alma: 20261206100000_tournament_payment (önceki fonksiyon tanımları canlıdan alındı 2026-12-06)
begin;
drop trigger if exists matches_billing_after_ins on public.matches;
drop trigger if exists matches_billing_after_upd on public.matches;
drop trigger if exists matches_billing_hold_date on public.matches;
drop policy if exists matches_read on public.matches;
create policy matches_read on public.matches for select using (((deleted_at IS NULL) AND ((league_id IN ( SELECT rls_visible_league_ids() AS rls_visible_league_ids)) OR ((league_id IS NULL) AND can_view_league(( SELECT s.league_id
   FROM seasons s
  WHERE (s.id = matches.season_id)))))));
update public.matches set match_date = coalesce(match_date, held_match_date) where billing_hold;
alter table public.matches drop column if exists billing_hold, drop column if exists held_match_date;
drop function if exists public.matches_billing_after(); drop function if exists public.matches_billing_hold_date();
drop function if exists public.iap_apply_season_payment(uuid); drop function if exists public.iap_apply_request_payment(uuid);
drop function if exists public.tournament_request_checkout(text, uuid); drop function if exists public.tournament_pricing();
drop function if exists public.tr_estimate_matches(int,int,boolean,int,boolean,boolean); drop function if exists public.billing_apply_holds(uuid);
drop function if exists public.billing_parts(numeric); drop function if exists public.admin_set_first_discount(numeric);
drop function if exists public.season_billing(uuid);
CREATE OR REPLACE FUNCTION public.season_billing(p_season uuid)
 RETURNS TABLE(season_id uuid, fee_per_match numeric, total_matches integer, paid_matches integer, due_matches integer, due_amount numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with s as (
    select id, fee_per_match from public.seasons
    where id = p_season and deleted_at is null and public.owns_season(p_season)
  ),
  t as (
    select count(*)::int n from public.matches m
    where m.season_id = p_season and m.deleted_at is null
      and m.status <> 'cancelled'
  ),
  p as (
    select coalesce(sum(matches), 0)::int n from public.iap_purchases
    where season_id = p_season and kind = 'tournament' and refunded_at is null
  )
  select s.id, s.fee_per_match, t.n, p.n,
         greatest(t.n - p.n, 0),
         case when s.fee_per_match is null then 0
              else greatest(t.n - p.n, 0) * s.fee_per_match end
  from s, t, p
$function$
;
CREATE OR REPLACE FUNCTION public.seasons_fee_admin_only()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  -- service role / SQL (auth.uid() yok) serbest
  if auth.uid() is null or public.is_admin() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.fee_per_match := null;
  elsif new.fee_per_match is distinct from old.fee_per_match then
    new.fee_per_match := old.fee_per_match;
  end if;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.ai_packages_list()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', p.id,
             'name', p.name,
             'features', to_jsonb(p.features),
             'seasons', (select count(*) from public.season_ai_settings st
                          where st.package_id = p.id)
           ) order by p.sort_order, p.created_at)
    from public.ai_packages p
  ), '[]'::jsonb);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.ai_packages_save(p_items jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  it   jsonb;
  i    integer := 0;
  v_id uuid;
  v_name text;
  v_features text[];
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  for it in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    i := i + 1;
    v_name := trim(coalesce(it ->> 'name', ''));
    if v_name = '' then
      raise exception 'Paket adı boş olamaz.';
    end if;
    select coalesce(array_agg(f order by array_position(public.ai_feature_keys(), f)), '{}')
      into v_features
      from (select distinct jsonb_array_elements_text(coalesce(it -> 'features', '[]'::jsonb)) as f) x
     where f = any (public.ai_feature_keys());
    v_id := nullif(it ->> 'id', '')::uuid;
    if v_id is null then
      insert into public.ai_packages (name, features, sort_order)
      values (v_name, v_features, i);
    else
      update public.ai_packages
         set name = v_name, features = v_features, sort_order = i, updated_at = now()
       where id = v_id;
    end if;
  end loop;
  -- İçerik değişince paketli sezonların eski sütunları güncellenir.
  perform public.ai_sync_season_flags(st.season_id)
     from public.season_ai_settings st where st.package_id is not null;
exception
  when unique_violation then
    raise exception 'Aynı adla iki paket olamaz.';
end;
$function$
;
revoke all on function public.season_billing(uuid) from public, anon; grant execute on function public.season_billing(uuid) to authenticated;
drop function if exists public._season_paid_amount(uuid);
drop trigger if exists seasons_fee_admin_only on public.seasons;
create trigger seasons_fee_admin_only before insert or update of fee_per_match on public.seasons for each row execute function public.seasons_fee_admin_only();
alter table public.seasons drop column if exists billing_enforced;
alter table public.iap_purchases drop constraint if exists iap_purchases_check;
delete from public.iap_purchases where request_id is not null and season_id is null;
alter table public.iap_purchases drop column if exists request_id, drop column if exists quantity, drop column if exists amount_try;
alter table public.iap_purchases add constraint iap_purchases_check check (kind <> 'tournament' or season_id is not null and matches is not null) not valid;
alter table public.tournament_requests drop column if exists package_id, drop column if exists quote, drop column if exists paid_amount, drop column if exists paid_at;
alter table public.ai_packages drop column if exists fee_per_match, drop column if exists show_in_request, drop column if exists short_desc;
delete from public.app_settings where key = 'tournament_pricing';
commit;
