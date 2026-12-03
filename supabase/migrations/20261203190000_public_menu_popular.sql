-- QR menü: "En çok tercih edilenler" için son 30 günün en çok satan ürünleri.

create or replace function public.public_menu(p_code text, p_table_token text default null)
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare
  b public.businesses;
  st public.business_settings;
  v_table jsonb := null;
begin
  select * into b from public.businesses
   where code = lower(trim(p_code)) and status in ('trial', 'active');
  if not found then
    raise exception 'İşletme bulunamadı' using errcode = 'P0002';
  end if;
  select * into st from public.business_settings where business_id = b.id;

  if p_table_token is not null and length(trim(p_table_token)) > 0 then
    select jsonb_build_object('name', t.name, 'area', a.name) into v_table
      from public.tables t join public.areas a on a.id = t.area_id
     where t.business_id = b.id and t.qr_token = trim(p_table_token)
       and t.active and a.active;
    if v_table is null then
      raise exception 'Masa bulunamadı' using errcode = 'P0002';
    end if;
  end if;

  return jsonb_build_object(
    'business', jsonb_build_object('code', b.code, 'name', b.name, 'currency', coalesce(b.currency, 'TRY'),
                                   'logo_url', nullif(trim(coalesce(st.receipt_logo_url, '')), '')),
    'table', v_table,
    'info', jsonb_strip_nulls(jsonb_build_object(
      'wifi_name', nullif(trim(coalesce(st.qr_wifi_name, '')), ''),
      'wifi_password', nullif(trim(coalesce(st.qr_wifi_password, '')), ''),
      'address', nullif(trim(coalesce(st.qr_address, '')), ''),
      'phone', nullif(trim(coalesce(st.qr_phone, '')), ''),
      'email', nullif(trim(coalesce(st.qr_email, '')), ''))),
    'features', jsonb_build_object(
      'ordering', coalesce(st.qr_ordering_enabled, false) and v_table is not null,
      'waiter_call', coalesce(st.qr_waiter_call_enabled, false) and v_table is not null),
    -- En çok tercih edilenler: son 30 günde en çok satılan (iptal hariç) 8 ürün.
    'popular', coalesce((
      select jsonb_agg(x.menu_item_id order by x.qty desc)
        from (select oi.menu_item_id, sum(oi.quantity) as qty
                from public.order_items oi
                join public.menu_items mi on mi.id = oi.menu_item_id and mi.active
               where oi.business_id = b.id and oi.status <> 'cancelled'
                 and oi.created_at >= now() - interval '30 days'
               group by oi.menu_item_id
               order by qty desc
               limit 8) x), '[]'::jsonb),
    'categories', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', c.id, 'parent_id', c.parent_id, 'name', c.name, 'image_path', c.image_path)
             order by c.sort_order, c.name)
        from public.menu_categories c
       where c.business_id = b.id and c.active), '[]'::jsonb),
    'items', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', i.id, 'category_id', i.category_id, 'name', i.name,
               'description', i.description, 'price_kurus', i.price_kurus,
               'available', i.available, 'image_path', i.image_path,
               'favorite', i.is_favorite, 'translations', i.translations)
             order by i.sort_order, i.name)
        from public.menu_items i
       where i.business_id = b.id and i.active), '[]'::jsonb)
  );
end
$$;

