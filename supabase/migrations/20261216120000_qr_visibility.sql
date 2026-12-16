-- QR menüde görünürlük: kategori ve ürün bazında "QR menüde göster".
-- Kategori gizliyse içindeki ürünler ve alt kategoriler de QR menüde görünmez.
-- Varsayılan açık (mevcut menüler aynen görünmeye devam eder). Adisyonda
-- (garson/kasa) her şey görünür; yalnız QR menü ve QR sipariş etkilenir.

alter table public.menu_categories add column show_in_qr boolean not null default true;
alter table public.menu_items add column show_in_qr boolean not null default true;

create or replace function public.qr_item_visible(p_item_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select coalesce((
    select i.show_in_qr and c.show_in_qr and c.active
           and (p.id is null or (p.show_in_qr and p.active))
      from public.menu_items i
      join public.menu_categories c on c.id = i.category_id
      left join public.menu_categories p on p.id = c.parent_id
     where i.id = p_item_id), false)
$$;

-- Toplu görünürlük (QR Menü İçeriği ekranı): patron.
create or replace function public.set_qr_visibility(p_category_ids uuid[], p_item_ids uuid[], p_show boolean)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
begin
  s := public.require_role('owner');
  update public.menu_categories set show_in_qr = coalesce(p_show, true)
   where business_id = s.business_id and id = any (coalesce(p_category_ids, '{}'));
  update public.menu_items set show_in_qr = coalesce(p_show, true)
   where business_id = s.business_id and id = any (coalesce(p_item_ids, '{}'));
end
$$;
grant execute on function public.set_qr_visibility(uuid[], uuid[], boolean) to authenticated;

create or replace function public.qr_order(
  p_code text, p_table_token text, p_items jsonb, p_note text default null)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  t public.tables;
  r record;
  m record;
  v_items jsonb := '[]'::jsonb;
  v_total bigint := 0;
  v_price bigint;
  v_id uuid;
begin
  t := public.qr_table(p_code, p_table_token);
  if not coalesce((select qr_ordering_enabled from public.business_settings
                    where business_id = t.business_id), false) then
    raise exception 'Bu işletmede QR sipariş kapalı' using errcode = '42501';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array'
     or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 30 then
    raise exception 'Sepet hatalı';
  end if;
  if (select count(*) from public.table_calls
       where table_id = t.id and kind = 'order' and status = 'open') >= 3 then
    raise exception 'Bekleyen siparişleriniz var, personel onaylayınca yeniden deneyin';
  end if;

  for r in select * from jsonb_to_recordset(p_items) as x(menu_item_id uuid, quantity int)
  loop
    if r.quantity is null or r.quantity < 1 or r.quantity > 20 then
      raise exception 'Adet hatalı';
    end if;
    select mi.id, mi.name, mi.price_kurus into m
      from public.menu_items mi
     where mi.id = r.menu_item_id and mi.business_id = t.business_id
       and mi.active and mi.available and public.qr_item_visible(mi.id);
    if not found then
      raise exception 'Sepetteki bir ürün artık satışta değil';
    end if;
    v_price := (select c.price from public.campaign_price(t.business_id, m.id, m.price_kurus) c);
    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'menu_item_id', m.id, 'name', m.name, 'quantity', r.quantity,
      'unit_price_kurus', v_price));
    v_total := v_total + v_price * r.quantity;
  end loop;

  insert into public.table_calls (business_id, table_id, kind, items, total_kurus, note)
  values (t.business_id, t.id, 'order', v_items, v_total,
          nullif(left(trim(coalesce(p_note, '')), 300), ''))
  returning id into v_id;
  return v_id;
end
$$;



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
                                          and public.qr_item_visible(mi.id)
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
        left join public.menu_categories p on p.id = c.parent_id
       where c.business_id = b.id and c.active and c.show_in_qr
         and (p.id is null or (p.active and p.show_in_qr))), '[]'::jsonb),
    'items', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', i.id, 'category_id', i.category_id, 'name', i.name,
               'description', i.description, 'price_kurus', i.price_kurus,
               'available', i.available, 'image_path', i.image_path,
               'favorite', i.is_favorite, 'translations', i.translations,
               'campaign_price', nullif((select c.price from public.campaign_price(b.id, i.id, i.price_kurus) c), i.price_kurus),
               'campaign_name', (select c.name from public.campaign_price(b.id, i.id, i.price_kurus) c where c.campaign_id is not null))
             order by i.sort_order, i.name)
        from public.menu_items i
       where i.business_id = b.id and i.active and public.qr_item_visible(i.id)), '[]'::jsonb)
  );
end
$$;

-- Toplu yükleme: isteğe bağlı show_in_qr (yeni ürün ve kategorilere).
create or replace function public.import_menu_items(p_business_id uuid, p_rows jsonb)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  r record;
  v_parts text[];
  v_main text;
  v_sub text;
  v_cat uuid;
  v_parent uuid;
  v_item uuid;
  v_name text;
  v_image text;
  v_sort int;
  v_cats int := 0;
  v_new int := 0;
  v_upd int := 0;
begin
  if not public.is_platform_admin() then
    if p_business_id is distinct from public.app_business_id() or not public.app_has_role('owner') then
      raise exception 'Yetkiniz yok' using errcode = '42501';
    end if;
  end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then
    raise exception 'İşletme bulunamadı';
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'Yüklenecek satır yok';
  end if;
  if jsonb_array_length(p_rows) > 2000 then
    raise exception 'Bir seferde en çok 2000 ürün yüklenebilir';
  end if;

  for r in select * from jsonb_to_recordset(p_rows)
             as x(category text, name text, price_kurus bigint, image text, stock int, show_in_qr boolean)
  loop
    v_name := trim(coalesce(r.name, ''));
    if v_name = '' or length(v_name) > 120 then
      raise exception 'Ürün adı hatalı: %', coalesce(r.name, '(boş)');
    end if;
    if r.price_kurus is null or r.price_kurus < 0 or r.price_kurus > 100000000 then
      raise exception '% için fiyat hatalı', v_name;
    end if;
    v_parts := string_to_array(coalesce(r.category, ''), '>');
    v_main := trim(coalesce(v_parts[1], ''));
    v_sub := nullif(trim(coalesce(v_parts[2], '')), '');
    if v_main = '' then
      raise exception '% için kategori boş', v_name;
    end if;
    v_image := nullif(trim(coalesce(r.image, '')), '');
    if r.stock is not null and (r.stock < -100000 or r.stock > 100000) then
      raise exception '% için stok hatalı', v_name;
    end if;
    if v_image is not null and v_image !~* '^https?://'
       and split_part(v_image, '/', 1) <> p_business_id::text then
      raise exception '% için resim yolu hatalı', v_name;
    end if;

    -- Ana kategori
    select id into v_parent from public.menu_categories
     where business_id = p_business_id and active and parent_id is null
       and lower(name) = lower(v_main)
     order by created_at limit 1;
    if v_parent is null then
      select coalesce(max(sort_order), -1) + 1 into v_sort
        from public.menu_categories where business_id = p_business_id;
      insert into public.menu_categories (business_id, name, sort_order, show_in_qr)
      values (p_business_id, v_main, v_sort, coalesce(r.show_in_qr, true)) returning id into v_parent;
      v_cats := v_cats + 1;
    end if;
    v_cat := v_parent;

    -- Alt kategori (istasyon ana kategoriden)
    if v_sub is not null then
      select id into v_cat from public.menu_categories
       where business_id = p_business_id and active and parent_id = v_parent
         and lower(name) = lower(v_sub)
       order by created_at limit 1;
      if v_cat is null then
        select coalesce(max(sort_order), -1) + 1 into v_sort
          from public.menu_categories where business_id = p_business_id and parent_id = v_parent;
        insert into public.menu_categories (business_id, name, sort_order, parent_id, station, show_in_qr)
        select p_business_id, v_sub, v_sort, v_parent, station, coalesce(r.show_in_qr, true)
          from public.menu_categories where id = v_parent
        returning id into v_cat;
        v_cats := v_cats + 1;
      end if;
    end if;

    -- Ürün
    select id into v_item from public.menu_items
     where business_id = p_business_id and active and category_id = v_cat
       and lower(name) = lower(v_name)
     order by created_at limit 1;
    if v_item is null then
      select coalesce(max(sort_order), -1) + 1 into v_sort
        from public.menu_items where category_id = v_cat;
      insert into public.menu_items
        (business_id, category_id, name, price_kurus, image_path, sort_order, track_stock, stock_qty, show_in_qr)
      values (p_business_id, v_cat, v_name, r.price_kurus, v_image, v_sort,
              r.stock is not null, coalesce(r.stock, 0), coalesce(r.show_in_qr, true));
      v_new := v_new + 1;
    else
      update public.menu_items
         set price_kurus = r.price_kurus,
             image_path = coalesce(v_image, image_path),
             track_stock = track_stock or r.stock is not null,
             stock_qty = coalesce(r.stock, stock_qty)
       where id = v_item;
      v_upd := v_upd + 1;
    end if;
    v_item := null;
    v_parent := null;
  end loop;

  return jsonb_build_object('categories_created', v_cats, 'items_created', v_new, 'items_updated', v_upd);
end
$$;
