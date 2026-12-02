-- Raporlar: tek çağrıda seçilen tarih aralığının tüm özetleri.
-- Satış = aralıkta KAPANAN adisyonların kalemleri; ödeme = aralıkta ALINAN
-- ödemeler. Saat/gün gruplaması Türkiye saatine göre.

create or replace function public.business_report(p_from timestamptz, p_to timestamptz)
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare
  s public.staff;
  v_biz uuid;
  v_tz constant text := 'Europe/Istanbul';
  v_result jsonb;
begin
  s := public.require_role('owner', 'cashier');
  v_biz := s.business_id;
  if p_from is null or p_to is null or p_to <= p_from then
    raise exception 'Tarih aralığı hatalı';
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
      coalesce(parent.name, mc.name, 'Diğer') as category_name
    from public.order_items oi
    join closed c on c.id = oi.order_id
    left join public.menu_items mi on mi.id = oi.menu_item_id
    left join public.menu_categories mc on mc.id = mi.category_id
    left join public.menu_categories parent on parent.id = mc.parent_id
  ),
  order_totals as (
    select c.id, c.table_id, c.opened_by, coalesce(sum(l.total), 0) as total
    from closed c
    left join lines l on l.order_id = c.id
    group by c.id, c.table_id, c.opened_by
  ),
  cancels as (
    select oi.*
    from public.order_items oi
    where oi.business_id = v_biz and oi.status = 'cancelled'
      and oi.cancelled_at >= p_from and oi.cancelled_at < p_to
  )
  select jsonb_build_object(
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
      from (select coalesce(t.name, '—') as name, count(*) as cnt, sum(ot.total) as amount
            from order_totals ot
            left join public.tables t on t.id = ot.table_id
            group by t.name) x), '[]'::jsonb)
  ) into v_result;

  return v_result;
end
$$;
