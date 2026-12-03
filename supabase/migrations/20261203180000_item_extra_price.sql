-- Siparişe özel ekstra ücret: kalem eklenirken birim fiyata eklenir
-- (ör. ekstra peynir +20 ₺). Menü fiyatı değişmez; kalemde ayrıca saklanır.

alter table public.order_items
  add column extra_kurus int not null default 0 check (extra_kurus >= 0);

create or replace function public.add_order_items(p_order_id uuid, p_items jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  r record;
  m record;
  v_extra int;
begin
  s := public.require_role('owner', 'cashier', 'waiter');
  perform public.lock_open_order(s, p_order_id);

  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'Ürün seçilmedi';
  end if;

  for r in select * from jsonb_to_recordset(p_items)
             as x(menu_item_id uuid, quantity int, note text, extra_kurus int)
  loop
    if r.quantity is null or r.quantity <= 0 or r.quantity > 999 then
      raise exception 'Adet hatalı';
    end if;
    v_extra := coalesce(r.extra_kurus, 0);
    if v_extra < 0 or v_extra > 10000000 then
      raise exception 'Ekstra ücret hatalı';
    end if;

    select mi.id, mi.name, mi.price_kurus, mi.available, mc.station
      into m
      from public.menu_items mi
      join public.menu_categories mc on mc.id = mi.category_id
     where mi.id = r.menu_item_id and mi.business_id = s.business_id and mi.active;
    if not found then
      raise exception 'Ürün bulunamadı';
    end if;
    if not m.available then
      raise exception '% satışta değil', m.name;
    end if;

    insert into public.order_items
      (business_id, order_id, menu_item_id, name, unit_price_kurus, extra_kurus, quantity, note, station, added_by)
    values
      (s.business_id, p_order_id, m.id, m.name, m.price_kurus + v_extra, v_extra, r.quantity,
       nullif(trim(r.note), ''), m.station, s.id);
  end loop;
end
$$;
