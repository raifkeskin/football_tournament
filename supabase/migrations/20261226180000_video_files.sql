-- Uygulama içinde çekilen / yüklenen videolar (maç röportajı, turnuva
-- videosu, haber videosu). MP4 dosyası clips kovasında
-- interviews/<sezon>/<uuid>.mp4 (R2'ye taşınırsa anahtar aynı kalır).
--
-- Bilerek videos tablosundan AYRI: eski sürümler videos satırlarını
-- Instagram gömmesi sanıp bozuk kutu çizerdi; bu tabloyu yalnız yeni
-- sürüm okur. Eklemeli göç: mevcut hiçbir nesne değişmez.
--
-- Yetki (yazma yalnız RPC ile):
--   maç / turnuva videosu: can_manage_season_media (admin, kurucu başkan,
--   o sezonun bölge sorumlusu) — Instagram röportajıyla aynı.
--   haber videosu: haberi düzenleyebilen (owns_news).
-- Okuma: sezonu görebilen herkes (videos_read ile aynı).

create table if not exists public.video_files (
  id uuid primary key default gen_random_uuid(),
  season_id uuid not null references public.seasons(id) on delete cascade,
  match_id uuid references public.matches(id) on delete set null,
  news_id uuid references public.news(id) on delete cascade,
  team_id uuid references public.teams(id) on delete set null,
  kind text not null check (kind in ('tournament', 'pre', 'live', 'post', 'news')),
  title text check (title is null or char_length(title) <= 120),
  storage_key text not null unique
    check (storage_key ~ '^interviews/[0-9a-f-]{36}/[0-9a-f-]{36}\.mp4$'),
  url text not null,
  duration_sec integer check (duration_sec is null or duration_sec between 0 and 600),
  size_bytes bigint check (size_bytes is null or size_bytes between 0 and 104857600),
  cover_url text,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);

create index if not exists video_files_match_idx on public.video_files (match_id) where match_id is not null;
create index if not exists video_files_news_idx on public.video_files (news_id) where news_id is not null;
create index if not exists video_files_season_idx on public.video_files (season_id, created_at desc);

alter table public.video_files enable row level security;

drop policy if exists video_files_read on public.video_files;
create policy video_files_read on public.video_files
  for select using (season_id in (select public.rls_visible_season_ids()));

revoke all on public.video_files from anon, authenticated;
grant select on public.video_files to anon, authenticated;

-- Depo: interviews/<sezon>/… yolunu o sezonun medya yetkilisi yazar / siler.
create or replace function public.video_file_folder_season(p_name text)
returns uuid
language sql
immutable
set search_path to ''
as $function$
  select case
    when split_part(coalesce(p_name, ''), '/', 1) = 'interviews'
     and split_part(p_name, '/', 2) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then split_part(p_name, '/', 2)::uuid
  end
$function$;

drop policy if exists clips_interviews_insert on storage.objects;
create policy clips_interviews_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'clips'
    and public.video_file_folder_season(name) is not null
    and public.can_manage_season_media(public.video_file_folder_season(name))
  );

drop policy if exists clips_interviews_read on storage.objects;
create policy clips_interviews_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'clips'
    and public.video_file_folder_season(name) is not null
    and public.can_manage_season_media(public.video_file_folder_season(name))
  );

drop policy if exists clips_interviews_delete on storage.objects;
create policy clips_interviews_delete on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'clips'
    and public.video_file_folder_season(name) is not null
    and public.can_manage_season_media(public.video_file_folder_season(name))
  );

-- Satırı düzenleyebilir mi (haber videosu: haberin sahibi; diğerleri: medya
-- yetkilisi).
create or replace function public.video_file_can_edit(p_id uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select auth.uid() is not null and exists (
    select 1 from public.video_files f
      left join public.news n on n.id = f.news_id
     where f.id = p_id
       and case when f.news_id is not null
                then public.owns_news(n.season_id, n.region_id)
                else public.can_manage_season_media(f.season_id) end
  )
$function$;

create or replace function public.video_file_add(
  p_season uuid,
  p_match uuid,
  p_news uuid,
  p_kind text,
  p_team uuid,
  p_title text,
  p_key text,
  p_url text,
  p_duration integer,
  p_size bigint,
  p_cover text default null
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_season uuid := p_season;
  v_kind text := p_kind;
  v_news record;
  v_match record;
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapın.';
  end if;

  if p_news is not null then
    select id, season_id, region_id into v_news from public.news where id = p_news;
    if v_news.id is null then
      raise exception 'Haber bulunamadı.';
    end if;
    if not public.owns_news(v_news.season_id, v_news.region_id) then
      raise exception 'Yetkiniz yok.';
    end if;
    v_season := v_news.season_id;
    v_kind := 'news';
    if exists (select 1 from public.video_files where news_id = p_news) then
      raise exception 'Habere en çok bir video eklenir.';
    end if;
  else
    if v_season is null or not public.can_manage_season_media(v_season) then
      raise exception 'Yetkiniz yok.';
    end if;
    if p_match is not null then
      select id, season_id, home_team_id, away_team_id into v_match
        from public.matches where id = p_match;
      if v_match.id is null or v_match.season_id is distinct from v_season then
        raise exception 'Maç bu sezonda değil.';
      end if;
      if v_kind not in ('pre', 'live', 'post') then
        raise exception 'Geçersiz röportaj türü.';
      end if;
      if p_team is not null and p_team not in (v_match.home_team_id, v_match.away_team_id) then
        raise exception 'Takım bu maçta oynamıyor.';
      end if;
      if (select count(*) from public.video_files
           where match_id = p_match and kind = v_kind) >= 6 then
        raise exception 'Bu maça bu türde en çok 6 video eklenir.';
      end if;
    else
      v_kind := 'tournament';
    end if;
  end if;

  if v_season is null then
    raise exception 'Sezon bulunamadı.';
  end if;
  if coalesce(p_key, '') !~ ('^interviews/' || v_season::text || '/[0-9a-f-]{36}\.mp4$') then
    raise exception 'Geçersiz dosya.';
  end if;
  if coalesce(p_url, '') not like ('%/storage/v1/object/public/clips/' || p_key) then
    raise exception 'Geçersiz dosya adresi.';
  end if;
  if not exists (select 1 from storage.objects o
                  where o.bucket_id = 'clips' and o.name = p_key) then
    raise exception 'Video yüklenmemiş.';
  end if;
  if coalesce(p_duration, 0) > 130 then
    raise exception 'Video en çok 2 dakika olabilir.';
  end if;

  insert into public.video_files (season_id, match_id, news_id, team_id, kind,
                                  title, storage_key, url, duration_sec,
                                  size_bytes, cover_url)
  values (v_season,
          case when p_news is null then p_match end,
          p_news,
          case when p_news is null then p_team end,
          v_kind,
          nullif(trim(coalesce(p_title, '')), ''),
          p_key, p_url, p_duration, p_size,
          nullif(trim(coalesce(p_cover, '')), ''))
  returning id into v_id;
  return v_id;
end;
$function$;

-- Satırı siler ve depo anahtarını döner (dosyayı istemci Storage API ile
-- siler; storage.objects doğrudan silinemez).
create or replace function public.video_file_delete(p_id uuid)
returns text
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_key text;
begin
  if not public.video_file_can_edit(p_id) then
    raise exception 'Yetkiniz yok.';
  end if;
  delete from public.video_files where id = p_id returning storage_key into v_key;
  return v_key;
end;
$function$;

create or replace function public.video_file_set_kind(p_id uuid, p_kind text)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if not public.video_file_can_edit(p_id) then
    raise exception 'Yetkiniz yok.';
  end if;
  if p_kind not in ('pre', 'live', 'post') then
    raise exception 'Geçersiz röportaj türü.';
  end if;
  update public.video_files set kind = p_kind
   where id = p_id and match_id is not null;
end;
$function$;

create or replace function public.video_file_set_cover(p_id uuid, p_cover text)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if not public.video_file_can_edit(p_id) then
    raise exception 'Yetkiniz yok.';
  end if;
  update public.video_files
     set cover_url = nullif(trim(coalesce(p_cover, '')), '')
   where id = p_id;
end;
$function$;

revoke all on function public.video_file_can_edit(uuid) from public, anon;
revoke all on function public.video_file_add(uuid, uuid, uuid, text, uuid, text, text, text, integer, bigint, text) from public, anon;
revoke all on function public.video_file_delete(uuid) from public, anon;
revoke all on function public.video_file_set_kind(uuid, text) from public, anon;
revoke all on function public.video_file_set_cover(uuid, text) from public, anon;
grant execute on function public.video_file_can_edit(uuid) to authenticated;
grant execute on function public.video_file_add(uuid, uuid, uuid, text, uuid, text, text, text, integer, bigint, text) to authenticated;
grant execute on function public.video_file_delete(uuid) to authenticated;
grant execute on function public.video_file_set_kind(uuid, text) to authenticated;
grant execute on function public.video_file_set_cover(uuid, text) to authenticated;
