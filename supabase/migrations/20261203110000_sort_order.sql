-- Sıralama: patron listeyi sürükleyerek sıralar, sıra tek çağrıda kaydedilir.
create or replace function public.set_sort_order(p_table text, p_ids uuid[])
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  i int;
begin
  s := public.require_role('owner');
  if p_table not in ('menu_categories', 'menu_items', 'payment_methods', 'areas', 'tables') then
    raise exception 'Sıralanamayan tablo: %', p_table;
  end if;
  for i in 1 .. coalesce(array_length(p_ids, 1), 0) loop
    execute format(
      'update public.%I set sort_order = $1 where id = $2 and business_id = $3', p_table)
      using i, p_ids[i], s.business_id;
  end loop;
end
$$;
