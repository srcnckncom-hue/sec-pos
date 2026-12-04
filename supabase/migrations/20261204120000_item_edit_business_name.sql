-- 1) Gönderilmiş kalemde adet ve birim fiyat düzeltme (tuş takımı).
-- 2) Sepette siparişe özel fiyat (add_order_items: unit_price_kurus).
-- 3) Şirket adını yalnız SEC POS yönetimi (platform admin) değiştirir.

-- 2) ----------------------------------------------------------------------
create or replace function public.add_order_items(p_order_id uuid, p_items jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  r record;
  m record;
  v_extra int;
  v_base bigint;
begin
  s := public.require_role('owner', 'cashier', 'waiter');
  perform public.lock_open_order(s, p_order_id);

  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'Ürün seçilmedi';
  end if;

  for r in select * from jsonb_to_recordset(p_items)
             as x(menu_item_id uuid, quantity int, note text, extra_kurus int, unit_price_kurus bigint)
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

    v_base := m.price_kurus;
    if r.unit_price_kurus is not null and r.unit_price_kurus <> m.price_kurus then
      if s.role not in ('owner', 'cashier') then
        raise exception 'Fiyatı yalnız patron ya da kasa değiştirebilir' using errcode = '42501';
      end if;
      if r.unit_price_kurus < 0 or r.unit_price_kurus > 100000000 then
        raise exception 'Fiyat hatalı';
      end if;
      v_base := r.unit_price_kurus;
    end if;

    insert into public.order_items
      (business_id, order_id, menu_item_id, name, unit_price_kurus, extra_kurus, quantity, note, station, added_by)
    values
      (s.business_id, p_order_id, m.id, m.name, v_base + v_extra, v_extra, r.quantity,
       nullif(trim(r.note), ''), m.station, s.id);

    if v_base <> m.price_kurus then
      perform public.log_action(s, 'custom_price', 'order', p_order_id,
        jsonb_build_object('name', m.name, 'menu_price', m.price_kurus, 'price', v_base));
    end if;
  end loop;
end
$$;

-- 1) ----------------------------------------------------------------------
-- Adet azalırsa fark iptal olarak kaydedilir (raporlarda iptal görünür).
-- Adet artışı tüm satış personeli; azaltma ve fiyat patron/kasa.
create or replace function public.update_order_item(
  p_item_id uuid, p_quantity int, p_unit_price_kurus bigint default null)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  it public.order_items;
  v_paid int;
begin
  s := public.require_role('owner', 'cashier', 'waiter');
  select * into it from public.order_items
   where id = p_item_id and business_id = s.business_id for update;
  if not found or it.status = 'cancelled' then
    raise exception 'Kalem bulunamadı';
  end if;
  perform public.lock_open_order(s, it.order_id);
  v_paid := public.item_paid_quantity(it.id);

  if p_quantity is null or p_quantity <= 0 or p_quantity > 999 then
    raise exception 'Adet hatalı';
  end if;
  if p_quantity < v_paid then
    raise exception 'Bu kalemin % adedi ödendi; adet bundan az olamaz', v_paid;
  end if;

  if p_unit_price_kurus is not null and p_unit_price_kurus <> it.unit_price_kurus then
    if s.role not in ('owner', 'cashier') then
      raise exception 'Fiyatı yalnız patron ya da kasa değiştirebilir' using errcode = '42501';
    end if;
    if v_paid > 0 then
      raise exception 'Ödemesi alınmış kalemin fiyatı değiştirilemez';
    end if;
    if p_unit_price_kurus < 0 or p_unit_price_kurus > 100000000 then
      raise exception 'Fiyat hatalı';
    end if;
    update public.order_items
       set unit_price_kurus = p_unit_price_kurus,
           discount_kurus = least(discount_kurus, p_unit_price_kurus * quantity)
     where id = it.id;
    perform public.log_action(s, 'change_price', 'order_item', it.id,
      jsonb_build_object('order_id', it.order_id, 'name', it.name,
                         'old', it.unit_price_kurus, 'new', p_unit_price_kurus));
  end if;

  if p_quantity > it.quantity then
    update public.order_items set quantity = p_quantity where id = it.id;
    perform public.log_action(s, 'increase_quantity', 'order_item', it.id,
      jsonb_build_object('order_id', it.order_id, 'name', it.name, 'old', it.quantity, 'new', p_quantity));
  elsif p_quantity < it.quantity then
    perform public.cancel_order_item(it.id, it.quantity - p_quantity, 'Adet düzeltildi');
  end if;
end
$$;
grant execute on function public.update_order_item(uuid, int, bigint) to authenticated;

-- 3) ----------------------------------------------------------------------
create or replace function public.businesses_name_guard()
returns trigger language plpgsql as $$
begin
  if new.name is distinct from old.name and auth.uid() is not null and not public.is_platform_admin() then
    raise exception 'Şirket adını yalnız SEC POS yönetimi değiştirebilir' using errcode = '42501';
  end if;
  return new;
end
$$;
create trigger businesses_name_guard before update of name on public.businesses
  for each row execute function public.businesses_name_guard();

create or replace function public.admin_rename_business(p_business_id uuid, p_name text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_platform_admin() then
    raise exception 'Yetki yok' using errcode = '42501';
  end if;
  if p_name is null or length(trim(p_name)) = 0 or length(trim(p_name)) > 120 then
    raise exception 'Şirket adı hatalı';
  end if;
  update public.businesses set name = trim(p_name) where id = p_business_id;
  if not found then
    raise exception 'İşletme bulunamadı';
  end if;
end
$$;
revoke all on function public.admin_rename_business(uuid, text) from public, anon;
grant execute on function public.admin_rename_business(uuid, text) to authenticated;
