-- Geri alma: 20261207210000_billing_parts_coarse
update public.app_settings set value = value - 'part_fine_max' - 'part_coarse_step' where key = 'tournament_pricing';
create or replace function public.billing_parts(p_amount numeric)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  cfg jsonb := coalesce((select value from public.app_settings where key = 'tournament_pricing'), '{}');
  v_step int := coalesce((cfg ->> 'part_step')::int, 100);
  v_max int := coalesce((cfg ->> 'part_max')::int, 11000);
  v_maxn int := coalesce((cfg ->> 'max_parts')::int, 10);
  v_pre text := coalesce(cfg ->> 'part_prefix', 'parca_');
  v_amt numeric := floor(greatest(coalesce(p_amount, 0), 0));
  n int;
  v_unit int;
begin
  if v_amt <= 0 then
    return null;
  end if;
  if v_amt <= v_step then
    return jsonb_build_object('unit', v_step, 'qty', 1, 'product', v_pre || v_step, 'payable', v_step);
  end if;
  for n in greatest(1, ceil(v_amt / v_max)::int) .. v_maxn loop
    if mod(v_amt, n * v_step) = 0 then
      v_unit := (v_amt / n)::int;
      return jsonb_build_object('unit', v_unit, 'qty', n, 'product', v_pre || v_unit,
                                'payable', v_unit * n);
    end if;
  end loop;
  -- Tam bölünmüyor: parça ₺step'e aşağı yuvarlanır (birkaç liralık küsurat alınmaz).
  n := greatest(1, ceil(v_amt / v_max)::int);
  if n > v_maxn then
    raise exception 'Tutar tek ödemede alınamayacak kadar büyük.';
  end if;
  v_unit := (floor(v_amt / n / v_step) * v_step)::int;
  return jsonb_build_object('unit', v_unit, 'qty', n, 'product', v_pre || v_unit,
                            'payable', v_unit * n);
end $$;
grant execute on function public.billing_parts(numeric) to authenticated;
