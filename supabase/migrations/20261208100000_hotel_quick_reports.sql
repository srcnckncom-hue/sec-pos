-- 1) Otel fiyatı: ürüne isteğe bağlı otel fiyatı; adisyon "otel müşterisi"
--    işaretliyse o ürünler otel fiyatıyla yazılır (kampanyanın yerine geçer).
-- 2) Hızlı sipariş: masasız satış için gizli "Hızlı Sipariş" masası.
-- 3) Raporlar: masa bölümü (alan) ve alt kategori kırılımı, otel satışları,
--    rapor sıfırlama (veri silinmez; raporlar sıfırlama anından başlar).

-- 1) ----------------------------------------------------------------------
alter table public.menu_items
  add column hotel_price_kurus bigint check (hotel_price_kurus is null or hotel_price_kurus >= 0);

alter table public.orders
  add column is_hotel boolean not null default false,
  add column hotel_room text check (hotel_room is null or length(hotel_room) <= 40);

alter table public.order_items
  add column hotel_price boolean not null default false;

-- orders.* görünümde sabitlendiği için yeni sütunlarla yeniden kurulur.
drop view public.order_summaries;
create view public.order_summaries with (security_invoker = true) as
select
  o.*,
  t.name as table_name,
  t.area_id,
  coalesce(l.total_kurus, 0)::bigint as total_kurus,
  coalesce(p.paid_kurus, 0)::bigint as paid_kurus,
  (coalesce(l.total_kurus, 0) - coalesce(p.paid_kurus, 0))::bigint as remaining_kurus,
  coalesce(l.item_count, 0)::int as item_count,
  coalesce(l.qr_item_count, 0)::int as qr_item_count
from public.orders o
left join public.tables t on t.id = o.table_id
left join lateral (
  select sum(line_total_kurus) as total_kurus,
         sum(quantity) filter (where status <> 'cancelled') as item_count,
         sum(quantity) filter (where status <> 'cancelled' and source = 'qr') as qr_item_count
  from public.order_item_lines where order_id = o.id
) l on true
left join lateral (
  select sum(amount_kurus) as paid_kurus from public.payments where order_id = o.id
) p on true;
grant select on public.order_summaries to authenticated;

create or replace function public.add_order_items(p_order_id uuid, p_items jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  o public.orders;
  r record;
  m record;
  v_extra int;
  v_base bigint;
  v_campaign uuid;
  v_hotel boolean;
begin
  s := public.require_role('owner', 'cashier', 'waiter');
  o := public.lock_open_order(s, p_order_id);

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

    select mi.id, mi.name, mi.price_kurus, mi.hotel_price_kurus, mi.available, mc.station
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

    v_hotel := o.is_hotel and m.hotel_price_kurus is not null;
    if v_hotel then
      -- Otel müşterisi: ürünün otel fiyatı (kampanya uygulanmaz).
      v_base := m.hotel_price_kurus;
      v_campaign := null;
    else
      -- Kampanya (happy hour vb.) şu an geçerliyse indirimli fiyat.
      select c.price, c.campaign_id into v_base, v_campaign
        from public.campaign_price(s.business_id, m.id, m.price_kurus) c;
    end if;
    if r.unit_price_kurus is not null and r.unit_price_kurus <> m.price_kurus
       and r.unit_price_kurus <> v_base then
      if s.role not in ('owner', 'cashier') then
        raise exception 'Fiyatı yalnız patron ya da kasa değiştirebilir' using errcode = '42501';
      end if;
      if r.unit_price_kurus < 0 or r.unit_price_kurus > 100000000 then
        raise exception 'Fiyat hatalı';
      end if;
      v_base := r.unit_price_kurus;
      v_campaign := null;
      v_hotel := false;
    end if;

    insert into public.order_items
      (business_id, order_id, menu_item_id, name, unit_price_kurus, extra_kurus, quantity, note, station,
       added_by, campaign_id, hotel_price)
    values
      (s.business_id, p_order_id, m.id, m.name, v_base + v_extra, v_extra, r.quantity,
       nullif(trim(r.note), ''), m.station, s.id, v_campaign, v_hotel);

    if v_base <> m.price_kurus and v_campaign is null and not v_hotel then
      perform public.log_action(s, 'custom_price', 'order', p_order_id,
        jsonb_build_object('name', m.name, 'menu_price', m.price_kurus, 'price', v_base));
    end if;
  end loop;
end
$$;

-- Adisyonu otel müşterisi yapar / geri alır. Ödemesi alınmamış kalemler
-- yeniden fiyatlanır (elle fiyatı değiştirilmiş kalemler olduğu gibi kalır).
create or replace function public.set_order_hotel(p_order_id uuid, p_hotel boolean, p_room text default null)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  o public.orders;
  it record;
  v_new bigint;
  v_campaign uuid;
begin
  s := public.require_role('owner', 'cashier');
  o := public.lock_open_order(s, p_order_id);
  if p_room is not null and length(trim(p_room)) > 40 then
    raise exception 'Oda numarası çok uzun';
  end if;

  update public.orders
     set is_hotel = coalesce(p_hotel, false),
         hotel_room = case when coalesce(p_hotel, false) then nullif(trim(coalesce(p_room, '')), '') end
   where id = o.id;

  for it in
    select oi.id, oi.unit_price_kurus, oi.extra_kurus, oi.quantity, oi.discount_kurus,
           oi.campaign_id, oi.hotel_price, mi.id as menu_item_id, mi.price_kurus, mi.hotel_price_kurus
      from public.order_items oi
      join public.menu_items mi on mi.id = oi.menu_item_id
     where oi.order_id = o.id and oi.status <> 'cancelled'
       and public.item_paid_quantity(oi.id) = 0
     for update of oi
  loop
    v_new := null;
    v_campaign := null;
    if coalesce(p_hotel, false) then
      if not it.hotel_price and it.hotel_price_kurus is not null
         and (it.unit_price_kurus - it.extra_kurus = it.price_kurus or it.campaign_id is not null) then
        v_new := it.hotel_price_kurus;
      end if;
    elsif it.hotel_price then
      if it.unit_price_kurus - it.extra_kurus = coalesce(it.hotel_price_kurus, -1) then
        select c.price, c.campaign_id into v_new, v_campaign
          from public.campaign_price(s.business_id, it.menu_item_id, it.price_kurus) c;
      else
        update public.order_items set hotel_price = false where id = it.id;
      end if;
    end if;
    if v_new is not null then
      update public.order_items
         set unit_price_kurus = v_new + it.extra_kurus,
             discount_kurus = least(discount_kurus, (v_new + it.extra_kurus) * quantity),
             campaign_id = v_campaign,
             hotel_price = coalesce(p_hotel, false)
       where id = it.id;
    end if;
  end loop;

  perform public.log_action(s, case when coalesce(p_hotel, false) then 'hotel_on' else 'hotel_off' end,
    'order', o.id, jsonb_build_object('room', nullif(trim(coalesce(p_room, '')), '')));
end
$$;
grant execute on function public.set_order_hotel(uuid, boolean, text) to authenticated;

-- 2) ----------------------------------------------------------------------
alter table public.areas add column is_quick boolean not null default false;
alter table public.tables add column is_quick boolean not null default false;

-- Hızlı sipariş masası (yoksa oluşturur). Masa listelerinde görünmez.
create or replace function public.quick_order_table()
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  v_area uuid;
  t public.tables;
begin
  s := public.require_role('owner', 'cashier', 'waiter');
  perform pg_advisory_xact_lock(hashtext('quick:' || s.business_id::text));

  select * into t from public.tables
   where business_id = s.business_id and is_quick and active
   order by created_at limit 1;
  if not found then
    select id into v_area from public.areas
     where business_id = s.business_id and is_quick and active
     order by created_at limit 1;
    if v_area is null then
      insert into public.areas (business_id, name, sort_order, is_quick)
      values (s.business_id, 'Hızlı Sipariş', 100000, true)
      returning id into v_area;
    end if;
    insert into public.tables (business_id, area_id, name, sort_order, is_quick)
    values (s.business_id, v_area, 'Hızlı Sipariş', 100000, true)
    returning * into t;
  end if;
  return to_jsonb(t);
end
$$;
grant execute on function public.quick_order_table() to authenticated;

-- 3) ----------------------------------------------------------------------
alter table public.business_settings add column report_reset_at timestamptz;

-- Raporları sıfırlar (yalnız patron). Veri silinmez: raporlar bu andan
-- sonrasını gösterir. p_undo: sıfırlamayı geri alır.
create or replace function public.reset_reports(p_undo boolean default false)
returns timestamptz
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  v_at timestamptz := case when coalesce(p_undo, false) then null else now() end;
begin
  s := public.require_role('owner');
  insert into public.business_settings (business_id, report_reset_at)
  values (s.business_id, v_at)
  on conflict (business_id) do update set report_reset_at = excluded.report_reset_at;
  perform public.log_action(s, case when v_at is null then 'reports_reset_undo' else 'reports_reset' end,
    'business', s.business_id, '{}'::jsonb);
  return v_at;
end
$$;
grant execute on function public.reset_reports(boolean) to authenticated;

create or replace function public.business_report(p_from timestamptz, p_to timestamptz)
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare
  s public.staff;
  v_biz uuid;
  v_tz constant text := 'Europe/Istanbul';
  v_reset timestamptz;
  v_result jsonb;
begin
  s := public.require_role('owner', 'cashier');
  v_biz := s.business_id;
  if p_from is null or p_to is null or p_to <= p_from then
    raise exception 'Tarih aralığı hatalı';
  end if;
  select report_reset_at into v_reset from public.business_settings where business_id = v_biz;
  if v_reset is not null and v_reset > p_from then
    p_from := v_reset;
  end if;

  with
  pay as (
    select p.*, pm.name as method_name, pm.kind as method_kind
    from public.payments p
    join public.payment_methods pm on pm.id = p.method_id
    where p.business_id = v_biz and p.created_at >= p_from and p.created_at < p_to
  ),
  closed as (
    select o.*
    from public.orders o
    where o.business_id = v_biz and o.status = 'closed'
      and o.closed_at >= p_from and o.closed_at < p_to
  ),
  lines as (
    select oi.*,
      case when oi.status = 'cancelled' or oi.is_complimentary then 0
           else oi.unit_price_kurus * oi.quantity - oi.discount_kurus end as total,
      coalesce(parent.name, mc.name, 'Diğer') as category_name,
      case when parent.id is null then null else mc.name end as sub_name
    from public.order_items oi
    join closed c on c.id = oi.order_id
    left join public.menu_items mi on mi.id = oi.menu_item_id
    left join public.menu_categories mc on mc.id = mi.category_id
    left join public.menu_categories parent on parent.id = mc.parent_id
  ),
  order_totals as (
    select c.id, c.table_id, c.opened_by, c.is_hotel, coalesce(sum(l.total), 0) as total,
           coalesce(sum(l.quantity) filter (where l.status <> 'cancelled'), 0) as qty
    from closed c
    left join lines l on l.order_id = c.id
    group by c.id, c.table_id, c.opened_by, c.is_hotel
  ),
  cancels as (
    select oi.*
    from public.order_items oi
    where oi.business_id = v_biz and oi.status = 'cancelled'
      and oi.cancelled_at >= p_from and oi.cancelled_at < p_to
  )
  select jsonb_build_object(
    'reset_at', v_reset,
    'payments_total', coalesce((select sum(amount_kurus) from pay), 0),
    'tips_total', coalesce((select sum(tip_kurus) from pay), 0),
    'payment_count', (select count(*) from pay),
    'open_table_payments', coalesce((
      select sum(p.amount_kurus) from pay p
      join public.orders o on o.id = p.order_id
      where o.status = 'open'), 0),
    'payment_methods', coalesce((
      select jsonb_agg(jsonb_build_object('name', name, 'kind', kind, 'amount_kurus', amount)
                       order by amount desc)
      from (select method_name as name, method_kind as kind, sum(amount_kurus) as amount
            from pay group by method_name, method_kind) x), '[]'::jsonb),
    'sales_total', coalesce((select sum(total) from lines), 0),
    'closed_orders', (select count(*) from closed),
    'items_sold', coalesce((select sum(quantity) from lines where status <> 'cancelled'), 0),
    'complimentary_kurus', coalesce((
      select sum(unit_price_kurus * quantity) from lines
      where is_complimentary and status <> 'cancelled'), 0),
    'discount_kurus', coalesce((
      select sum(discount_kurus) from lines where status <> 'cancelled'), 0),
    'cancelled_count', coalesce((select sum(quantity) from cancels), 0),
    'cancelled_kurus', coalesce((select sum(unit_price_kurus * quantity) from cancels), 0),
    'hotel_total', coalesce((select sum(total) from order_totals where is_hotel), 0),
    'hotel_orders', (select count(*) from order_totals where is_hotel),
    'top_products', coalesce((
      select jsonb_agg(jsonb_build_object(
               'name', name, 'category', category_name,
               'quantity', qty, 'amount_kurus', amount) order by amount desc, qty desc)
      from (select name, category_name, sum(quantity) as qty, sum(total) as amount
            from lines where status <> 'cancelled'
            group by name, category_name
            order by sum(total) desc, sum(quantity) desc
            limit 50) x), '[]'::jsonb),
    'categories', coalesce((
      select jsonb_agg(jsonb_build_object('name', category_name, 'amount_kurus', amount,
                                          'quantity', qty) order by amount desc)
      from (select category_name, sum(total) as amount, sum(quantity) as qty
            from lines where status <> 'cancelled'
            group by category_name) x), '[]'::jsonb),
    -- Alt kategori kırılımı (ana kategori adıyla).
    'subcategories', coalesce((
      select jsonb_agg(jsonb_build_object('parent', category_name, 'name', sub_name,
                                          'amount_kurus', amount, 'quantity', qty)
                       order by amount desc)
      from (select category_name, sub_name, sum(total) as amount, sum(quantity) as qty
            from lines where status <> 'cancelled' and sub_name is not null
            group by category_name, sub_name) x), '[]'::jsonb),
    -- Masa kategorisi (bölüm: Salon, Bahçe, Teras...).
    'areas', coalesce((
      select jsonb_agg(jsonb_build_object('name', name, 'orders', cnt, 'quantity', qty,
                                          'amount_kurus', amount) order by amount desc)
      from (select coalesce(a.name, '—') as name, count(*) as cnt, sum(ot.qty) as qty,
                   sum(ot.total) as amount
            from order_totals ot
            left join public.tables t on t.id = ot.table_id
            left join public.areas a on a.id = t.area_id
            group by a.name) x), '[]'::jsonb),
    'hourly', coalesce((
      select jsonb_agg(jsonb_build_object('hour', hour, 'amount_kurus', amount) order by hour)
      from (select extract(hour from created_at at time zone v_tz)::int as hour,
                   sum(amount_kurus) as amount
            from pay group by 1) x), '[]'::jsonb),
    'daily', coalesce((
      select jsonb_agg(jsonb_build_object('date', day, 'amount_kurus', amount) order by day)
      from (select (created_at at time zone v_tz)::date as day, sum(amount_kurus) as amount
            from pay group by 1) x), '[]'::jsonb),
    'staff', coalesce((
      select jsonb_agg(jsonb_build_object('name', name, 'orders', cnt, 'amount_kurus', amount)
                       order by amount desc)
      from (select coalesce(st.full_name, '—') as name, count(*) as cnt, sum(ot.total) as amount
            from order_totals ot
            left join public.staff st on st.id = ot.opened_by
            group by st.full_name) x), '[]'::jsonb),
    'tables', coalesce((
      select jsonb_agg(jsonb_build_object('name', name, 'orders', cnt, 'amount_kurus', amount)
                       order by amount desc)
      from (select coalesce(case when a.name is null or t.is_quick then t.name
                                 else a.name || ' > ' || t.name end, '—') as name,
                   count(*) as cnt, sum(ot.total) as amount
            from order_totals ot
            left join public.tables t on t.id = ot.table_id
            left join public.areas a on a.id = t.area_id
            group by 1) x), '[]'::jsonb)
  ) into v_result;

  return v_result;
end
$$;
