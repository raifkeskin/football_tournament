-- Gol yorumlarında kullanıcı engelleme (Apple 1.2): yazar, haber yorumlarıyla
-- ortak engel listesine (news_comment_blocks) eklenir, yorum şikâyet edilir.
-- Geri dönüş: drop function public.goal_comment_block(uuid);

create or replace function public.goal_comment_block(p_comment_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_uid uuid := auth.uid();
  c record;
begin
  if v_uid is null then
    raise exception 'Engellemek için giriş yapın.';
  end if;
  select user_id, author_name into c
    from public.goal_comments where id = p_comment_id;
  if c.user_id is null then
    raise exception 'Yorum bulunamadı.';
  end if;
  if c.user_id = v_uid then
    raise exception 'Kendini engelleyemezsin.';
  end if;
  insert into public.news_comment_blocks (user_id, blocked_user_id, blocked_name)
  values (v_uid, c.user_id, coalesce(c.author_name, ''))
  on conflict (user_id, blocked_user_id) do nothing;
  perform public.goal_comment_report(p_comment_id);
end;
$function$;

revoke all on function public.goal_comment_block(uuid) from public;
grant execute on function public.goal_comment_block(uuid) to authenticated;
