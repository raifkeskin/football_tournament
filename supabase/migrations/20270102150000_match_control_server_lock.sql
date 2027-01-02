-- Maç yönetimi sunucu kilidi: canlı / devre arasındaki maçı başka bir
-- yetkili yönetiyorsa (match_control) olay, skor/durum/devre ve esame
-- değişikliği reddedilir. Girişsiz sunucu işleri (auth.uid() boş:
-- cron, edge function) etkilenmez. Maç bitince / iptalde kilit yok
-- (düzeltmeler serbest).

create or replace function public.match_control_guard(p_match_id uuid, p_status text)
returns void
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_me uuid := auth.uid();
  v_ctl uuid;
begin
  if v_me is null or p_match_id is null
     or coalesce(p_status, '') not in ('live', 'halftime') then
    return;
  end if;
  select c.user_id into v_ctl from public.match_control c
   where c.match_id = p_match_id;
  if v_ctl is not null and v_ctl <> v_me then
    raise exception 'Maçı % yönetiyor; değişiklik için önce yönetimi devralın.',
      public.person_display_name(v_ctl) using errcode = '42501';
  end if;
end;
$$;
revoke all on function public.match_control_guard(uuid, text) from public, anon, authenticated;

-- Olaylar ve esame: maçın şu anki durumuna göre.
create or replace function public.match_child_control_guard()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_match uuid := case when tg_op = 'DELETE' then old.match_id else new.match_id end;
  v_status text;
begin
  if auth.uid() is null then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  select m.status::text into v_status from public.matches m where m.id = v_match;
  perform public.match_control_guard(v_match, v_status);
  if tg_op = 'UPDATE' and old.match_id is distinct from new.match_id then
    select m.status::text into v_status from public.matches m where m.id = old.match_id;
    perform public.match_control_guard(old.match_id, v_status);
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;

drop trigger if exists a0_match_control_guard on public.match_events;
create trigger a0_match_control_guard
  before insert or update or delete on public.match_events
  for each row execute function public.match_child_control_guard();

drop trigger if exists a0_match_control_guard on public.match_rosters;
create trigger a0_match_control_guard
  before insert or update or delete on public.match_rosters
  for each row execute function public.match_child_control_guard();

-- Maç satırı: yalnız maçın akışını belirleyen alanlar (skor, durum, devre
-- saatleri, penaltılar, diziliş, yarıda kalma). Yayın linki, hakem vb.
-- serbest.
create or replace function public.matches_control_guard()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if auth.uid() is null then
    return new;
  end if;
  if new.home_score is distinct from old.home_score
     or new.away_score is distinct from old.away_score
     or new.status is distinct from old.status
     or new.is_completed is distinct from old.is_completed
     or new.kickoff_at is distinct from old.kickoff_at
     or new.second_half_at is distinct from old.second_half_at
     or new.extra_time_at is distinct from old.extra_time_at
     or new.phase_at is distinct from old.phase_at
     or new.shootout is distinct from old.shootout
     or new.home_pens is distinct from old.home_pens
     or new.away_pens is distinct from old.away_pens
     or new.home_formation is distinct from old.home_formation
     or new.away_formation is distinct from old.away_formation
     or new.abandoned_minute is distinct from old.abandoned_minute
     or new.abandon_reason is distinct from old.abandon_reason then
    perform public.match_control_guard(old.id, old.status::text);
  end if;
  return new;
end;
$$;

drop trigger if exists a0_match_control_guard on public.matches;
create trigger a0_match_control_guard
  before update on public.matches
  for each row execute function public.matches_control_guard();
