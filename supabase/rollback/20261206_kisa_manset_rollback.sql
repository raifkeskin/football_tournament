begin;
update public.news n set headline = b.headline, editor_meta = b.editor_meta
from public.news_headline_backup_20261206 b where n.id = b.id;
commit;
