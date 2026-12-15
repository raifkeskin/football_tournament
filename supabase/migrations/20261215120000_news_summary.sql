-- Haber özeti: paylaşım görselindeki (Instagram hikâyesi / WhatsApp) küpür
-- için 3-4 cümle. Spor editörü (news-editor) manşet ve metinle aynı istekte
-- yazar. Eski uygulama sürümleri sütunları tek tek seçtiği için etkilenmez.
alter table public.news add column if not exists summary text;
alter table public.news drop constraint if exists news_summary_len;
alter table public.news add constraint news_summary_len
  check (summary is null or char_length(summary) between 1 and 900);
grant select (summary) on public.news to anon, authenticated;

-- Metin elle düzenlenince özet eskir. Editörün kendi yazımında editor_meta da
-- değişir; yalnız elle düzenlemede özet silinir (paylaşımda spot kullanılır).
create or replace function public.news_summary_stale() returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.summary is not null
     and new.article is distinct from old.article
     and new.editor_meta is not distinct from old.editor_meta then
    new.summary := null;
  end if;
  return new;
end
$$;

drop trigger if exists news_summary_stale on public.news;
create trigger news_summary_stale
  before update of article on public.news
  for each row execute function public.news_summary_stale();
