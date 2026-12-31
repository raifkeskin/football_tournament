-- Play-Off: 3.lük maçını sonradan aç / kapat (yayınlanmış ağaçta da).
-- Yapı yeniden kurulmaz (tur adı / rövanş / eşitlik ayarları, hükmen ve
-- kura korunur); yalnız 3.lük eşleşmesi eklenir ya da çıkarılır. Eşleşme
-- şablonu playoff_build'den alınır (kod hep son sırada, ör. M6).
create or replace function public.playoff_set_third(p_id uuid, p_on boolean)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  b public.playoff_brackets := public.playoff__own(p_id);
  v_built jsonb;
  v_tie jsonb;
  v_codes text[];
  v_has boolean;
begin
  select coalesce(array_agg(q.x ->> 'code'), '{}') into v_codes
    from jsonb_array_elements(b.definition -> 'ties') q(x)
   where coalesce((q.x ->> 'third')::boolean, false);
  v_has := cardinality(v_codes) > 0;

  if coalesce(p_on, false) = v_has then
    return jsonb_build_object('third', v_has);
  end if;

  if p_on then
    v_built := public.playoff_build(b.answers || jsonb_build_object('third', true));
    select q.x into v_tie
      from jsonb_array_elements(v_built -> 'ties') q(x)
     where coalesce((q.x ->> 'third')::boolean, false)
     limit 1;
    if v_tie is null then
      raise exception '3.lük maçı için yarı final olmalı (en az 4 takım).';
    end if;
    if exists (select 1 from jsonb_array_elements(b.definition -> 'ties') q(x)
                where q.x ->> 'code' = v_tie ->> 'code') then
      raise exception '3.lük eşleşmesinin kodu dolu (%).', v_tie ->> 'code';
    end if;
    update public.playoff_brackets
       set definition = jsonb_set(
             jsonb_set(definition, '{ties}', (definition -> 'ties') || jsonb_build_array(v_tie)),
             '{rows}', to_jsonb(greatest((definition ->> 'rows')::int, (v_built ->> 'rows')::int))),
           answers = answers || '{"third": true}'::jsonb,
           version = version + 1, updated_at = now()
     where id = p_id;
  else
    if cardinality(public.playoff__started(p_id, v_codes)) > 0 then
      raise exception '3.lük maçı başladı; kaldırılamaz.';
    end if;
    v_built := public.playoff_build(b.answers || jsonb_build_object('third', false));
    update public.playoff_brackets
       set definition = jsonb_set(
             jsonb_set(definition, '{ties}', (
               select coalesce(jsonb_agg(q.x order by q.o), '[]'::jsonb)
                 from jsonb_array_elements(definition -> 'ties') with ordinality q(x, o)
                where not coalesce((q.x ->> 'third')::boolean, false))),
             '{rows}', v_built -> 'rows'),
           answers = answers || '{"third": false}'::jsonb,
           overrides = overrides - v_codes,
           version = version + 1, updated_at = now()
     where id = p_id;
  end if;

  insert into public.playoff_draw_log (bracket_id, action, payload)
  values (p_id, 'third', jsonb_build_object('on', p_on));

  -- Yayınlanmışsa maçlar eklenir / başlamamış 3.lük maçı silinir.
  perform public.playoff_sync(p_id, false);
  return jsonb_build_object('third', p_on);
end;
$function$;

revoke all on function public.playoff_set_third(uuid, boolean) from public, anon;
grant execute on function public.playoff_set_third(uuid, boolean) to authenticated, service_role;
