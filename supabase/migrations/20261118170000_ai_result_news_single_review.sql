-- Maç sonu haberi tek onay: spor editörü (ai_news_post_mode = flash|pro)
-- açıkken kurallarla yazılan kısa skor haberi yayınlanmaz ve onaya düşmez;
-- news.ai_hold_until'e kadar bekler. Editörün uzun metni gelince haber bir
-- kez onaya düşer (news_approval_enabled açıksa; onaylanmaz/reddedilmezse
-- 1 saat sonra kendiliğinden yayınlanır). Editör yazamazsa (hata, pasif
-- turnuva, kapalı) süre dolunca kısa metin eskisi gibi onaya düşer.

alter table public.news add column if not exists ai_hold_until timestamptz;

create or replace function public.news_hold_for_approval()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_approval boolean := coalesce((select s.value = 'true'::jsonb from public.app_settings s
                                   where s.key = 'news_approval_enabled'), false);
begin
  if tg_op = 'INSERT' then
    if new.auto_kind = 'match_result'
       and coalesce(new.is_published, false)
       and (select v.value from public.app_private_settings v
             where v.key = 'ai_news_post_mode') in ('flash', 'pro') then
      -- Editörün metnini bekler (7 saat sonra yazılır; 2 saat pay).
      new.is_published := false;
      new.pending_until := null;
      new.ai_hold_until := now() + interval '9 hours';
    elsif new.auto_kind in ('match_result', 'week_results')
       and coalesce(new.is_published, false)
       and v_approval then
      new.is_published := false;
      new.pending_until := now() + interval '2 hours';
    end if;
  elsif coalesce(new.is_published, false)
        and not coalesce(old.is_published, false) then
    -- Yayınlandı (onay ya da süre doldu): bekleme biter.
    new.pending_until := null;
    new.ai_hold_until := null;
  end if;
  return new;
end;
$$;

-- Süresi dolan bekleme: kısa metin onaya düşer (onay kapalıysa yayınlanır).
-- Maç bitmiş değilse beklemeye devam eder.
create or replace function public.release_ai_held_news()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_approval boolean := coalesce((select s.value = 'true'::jsonb from public.app_settings s
                                   where s.key = 'news_approval_enabled'), false);
begin
  update public.news n
     set ai_hold_until = null,
         pending_until = case when v_approval then now() + interval '1 hour' end,
         is_published = not v_approval
   where n.ai_hold_until is not null
     and n.ai_hold_until <= now()
     and not n.is_published
     and not n.auto_hidden
     and exists (select 1 from public.matches m
                  where m.id = n.match_id and m.status = 'finished'
                    and m.deleted_at is null);
exception when others then
  raise warning 'release_ai_held_news: %', sqlerrm;
end;
$$;
revoke all on function public.release_ai_held_news() from public, anon, authenticated;

select cron.schedule('news-ai-hold-release', '*/5 * * * *',
                     'select public.release_ai_held_news()');
