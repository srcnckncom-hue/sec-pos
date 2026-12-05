-- Kampanyalar (happy hour vb.): belirli günlerde ve saat aralığında, seçili
-- kategori / ürünlerde yüzde indirim. Fiyat sunucuda hesaplanır: personel
-- siparişi, QR sipariş ve QR menüde gösterilen fiyat aynı kuralı kullanır.

create table public.campaigns (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  active boolean not null default false,
  percent int not null check (percent between 1 and 100),
  -- ISO haftanın günleri: 1 Pazartesi ... 7 Pazar. Boş: her gün.
  days int[] not null default '{1,2,3,4,5,6,7}' check (days <@ array[1,2,3,4,5,6,7]),
  -- Saat aralığı (işletme saat dilimiyle). Boş: tüm gün. Bitiş başlangıçtan
  -- küçükse gece yarısını geçer (ör. 22:00 - 02:00).
  start_time time,
  end_time time,
  valid_from date,
  valid_to date,
  all_items boolean not null default false,
  category_ids uuid[] not null default '{}',
  item_ids uuid[] not null default '{}',
  sort_order int not null default 0,
  created_at timestamptz not null default now()
);
create index on public.campaigns (business_id, active);

alter table public.campaigns enable row level security;
create policy "aynı işletme okur" on public.campaigns for select to authenticated
  using (business_id = public.app_business_id());
create policy "patron ekler" on public.campaigns for insert to authenticated
  with check (business_id = public.app_business_id() and public.app_has_role('owner'));
create policy "patron günceller" on public.campaigns for update to authenticated
  using (business_id = public.app_business_id() and public.app_has_role('owner'))
  with check (business_id = public.app_business_id());
create policy "patron siler" on public.campaigns for delete to authenticated
  using (business_id = public.app_business_id() and public.app_has_role('owner'));

alter table public.order_items
  add column campaign_id uuid references public.campaigns (id) on delete set null;

-- Ürünün şu anki fiyatı: geçerli kampanyalardan en yüksek indirimli olan.
-- Kampanya yoksa liste fiyatı ve campaign_id null döner.
create or replace function public.campaign_price(p_business_id uuid, p_item_id uuid, p_price bigint,
                                                  p_at timestamptz default now())
returns table (price bigint, campaign_id uuid, name text)
language sql stable security definer set search_path = public
as $$
  with b as (
    select (p_at at time zone coalesce(bz.timezone, 'Europe/Istanbul')) as local_ts
      from public.businesses bz where bz.id = p_business_id
  ),
  it as (
    select mi.id, mi.category_id, mc.parent_id
      from public.menu_items mi
      left join public.menu_categories mc on mc.id = mi.category_id
     where mi.id = p_item_id
  ),
  best as (
    select c.id, c.name, c.percent
      from public.campaigns c, b, it
     where c.business_id = p_business_id and c.active
       and (cardinality(c.days) = 0 or extract(isodow from b.local_ts)::int = any(c.days))
       and (c.valid_from is null or b.local_ts::date >= c.valid_from)
       and (c.valid_to is null or b.local_ts::date <= c.valid_to)
       and (
         c.start_time is null or c.end_time is null
         or (c.start_time <= c.end_time and b.local_ts::time >= c.start_time and b.local_ts::time < c.end_time)
         or (c.start_time > c.end_time and (b.local_ts::time >= c.start_time or b.local_ts::time < c.end_time))
       )
       and (c.all_items or it.id = any(c.item_ids) or it.category_id = any(c.category_ids)
            or it.parent_id = any(c.category_ids))
     order by c.percent desc, c.created_at
     limit 1
  )
  select coalesce((select round(p_price * (100 - percent) / 100.0)::bigint from best), p_price),
         (select id from best),
         (select best.name from best)
$$;
grant execute on function public.campaign_price(uuid, uuid, bigint, timestamptz) to authenticated;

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
  v_campaign uuid;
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

    -- Kampanya (happy hour vb.) şu an geçerliyse indirimli fiyat.
    select c.price, c.campaign_id into v_base, v_campaign
      from public.campaign_price(s.business_id, m.id, m.price_kurus) c;
    if r.unit_price_kurus is not null and r.unit_price_kurus <> m.price_kurus then
      if s.role not in ('owner', 'cashier') then
        raise exception 'Fiyatı yalnız patron ya da kasa değiştirebilir' using errcode = '42501';
      end if;
      if r.unit_price_kurus < 0 or r.unit_price_kurus > 100000000 then
        raise exception 'Fiyat hatalı';
      end if;
      v_base := r.unit_price_kurus;
      v_campaign := null;
    end if;

    insert into public.order_items
      (business_id, order_id, menu_item_id, name, unit_price_kurus, extra_kurus, quantity, note, station, added_by, campaign_id)
    values
      (s.business_id, p_order_id, m.id, m.name, v_base + v_extra, v_extra, r.quantity,
       nullif(trim(r.note), ''), m.station, s.id, v_campaign);

    if v_base <> m.price_kurus and v_campaign is null then
      perform public.log_action(s, 'custom_price', 'order', p_order_id,
        jsonb_build_object('name', m.name, 'menu_price', m.price_kurus, 'price', v_base));
    end if;
  end loop;
end
$$;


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
       and mi.active and mi.available;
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
               'favorite', i.is_favorite, 'translations', i.translations,
               'campaign_price', nullif((select c.price from public.campaign_price(b.id, i.id, i.price_kurus) c), i.price_kurus),
               'campaign_name', (select c.name from public.campaign_price(b.id, i.id, i.price_kurus) c where c.campaign_id is not null))
             order by i.sort_order, i.name)
        from public.menu_items i
       where i.business_id = b.id and i.active), '[]'::jsonb)
  );
end
$$;

