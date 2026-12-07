-- Turnuva ödeme parçaları: üst sınır ₺11.000; ₺10.000 üstünde yalnız ₺500 katı
-- (Apple TRY fiyat basamaklarında ₺10.100–₺10.900 yok; ₺10.500 / ₺11.000 var).
-- Geri alma: supabase/manual/rollback_20261207210000_billing_parts_coarse.sql
update public.app_settings
   set value = value || '{"part_max": 11000, "part_fine_max": 10000, "part_coarse_step": 500}'::jsonb
 where key = 'tournament_pricing';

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
  v_fine int := coalesce((cfg ->> 'part_fine_max')::int, 10000);
  v_coarse int := coalesce((cfg ->> 'part_coarse_step')::int, 500);
  v_maxn int := coalesce((cfg ->> 'max_parts')::int, 10);
  v_pre text := coalesce(cfg ->> 'part_prefix', 'parca_');
  v_amt numeric := floor(greatest(coalesce(p_amount, 0), 0));
  v_n0 int;
  n int;
  v_unit int;
begin
  if v_amt <= 0 then
    return null;
  end if;
  if v_amt <= v_step then
    return jsonb_build_object('unit', v_step, 'qty', 1, 'product', v_pre || v_step, 'payable', v_step);
  end if;
  v_n0 := greatest(1, ceil(v_amt / v_max)::int);
  if v_n0 > v_maxn then
    raise exception 'Tutar tek ödemede alınamayacak kadar büyük.';
  end if;
  -- Eşit ve geçerli parçalar
  for n in v_n0 .. v_maxn loop
    if mod(v_amt, n) = 0 then
      v_unit := (v_amt / n)::int;
      if mod(v_unit, v_step) = 0 and v_unit <= v_max
         and (v_unit <= v_fine or mod(v_unit, v_coarse) = 0) then
        return jsonb_build_object('unit', v_unit, 'qty', n, 'product', v_pre || v_unit,
                                  'payable', v_unit * n);
      end if;
    end if;
  end loop;
  -- Tam bölünmüyor: parça ₺step'e aşağı yuvarlanır (küsurat alınmaz); geçersizse bir parça artar.
  for n in v_n0 .. v_maxn loop
    v_unit := (floor(v_amt / n / v_step) * v_step)::int;
    if v_unit > 0 and (v_unit <= v_fine or mod(v_unit, v_coarse) = 0) then
      return jsonb_build_object('unit', v_unit, 'qty', n, 'product', v_pre || v_unit,
                                'payable', v_unit * n);
    end if;
  end loop;
  raise exception 'Tutar parçalara bölünemedi.';
end $$;
grant execute on function public.billing_parts(numeric) to authenticated;
