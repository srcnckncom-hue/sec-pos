-- İşletme ayarları (yetkili, para birimi, kapanış saati, adres), yazıcılar,
-- kategori → yazıcı ataması, fiş ayarları.

alter table public.businesses
  add column contact_name text,
  add column currency text not null default 'TRY',
  -- İş günü bu saatte biter (ör. 02:00 → gece 02:00'ye kadarki satışlar
  -- önceki güne sayılır). Raporlar bunu kullanır.
  add column closing_time time not null default '00:00',
  add column country text not null default 'Türkiye',
  add column city text,
  add column district text,
  add column address text,
  add column phone text,
  add column timezone text not null default 'Europe/Istanbul';

-- ---------------------------------------------------------------------------
-- Yazıcılar
-- ---------------------------------------------------------------------------
create table public.printers (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  name text not null check (length(trim(name)) > 0),
  connection text not null default 'network' check (connection in ('network', 'bluetooth', 'usb')),
  address text,
  port int not null default 9100 check (port between 1 and 65535),
  paper_width int not null default 80 check (paper_width in (58, 80)),
  sort_order int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index on public.printers (business_id);

-- Bir kategorinin siparişleri hangi yazıcı(lar)dan çıksın.
create table public.category_printers (
  category_id uuid not null references public.menu_categories (id) on delete cascade,
  printer_id uuid not null references public.printers (id) on delete cascade,
  business_id uuid not null references public.businesses (id) on delete cascade,
  primary key (category_id, printer_id)
);
create index on public.category_printers (business_id);

-- İşletme başına tek satır: yazdırma ve fiş ayarları.
create table public.business_settings (
  business_id uuid primary key references public.businesses (id) on delete cascade,
  close_receipt_printer_id uuid references public.printers (id) on delete set null,
  integration_printer_id uuid references public.printers (id) on delete set null,
  printer_wait_seconds int not null default 5 check (printer_wait_seconds between 1 and 60),
  hide_order_notes boolean not null default false,
  hide_item_options boolean not null default false,
  show_qr_on_delivery boolean not null default false,
  show_customer_order_count boolean not null default false,
  hide_prices boolean not null default false,
  receipt_logo_url text,
  receipt_footer text,
  updated_at timestamptz not null default now()
);

alter table public.printers enable row level security;
alter table public.category_printers enable row level security;
alter table public.business_settings enable row level security;

do $$
declare
  t text;
begin
  foreach t in array array['printers', 'category_printers', 'business_settings']
  loop
    execute format(
      'create policy "aynı işletme okur" on public.%I for select to authenticated
         using (business_id = public.app_business_id())', t);
    execute format(
      'create policy "patron ekler" on public.%I for insert to authenticated
         with check (business_id = public.app_business_id() and public.app_has_role(''owner''))', t);
    execute format(
      'create policy "patron günceller" on public.%I for update to authenticated
         using (business_id = public.app_business_id() and public.app_has_role(''owner''))
         with check (business_id = public.app_business_id())', t);
    execute format(
      'create policy "patron siler" on public.%I for delete to authenticated
         using (business_id = public.app_business_id() and public.app_has_role(''owner''))', t);
  end loop;
end
$$;

-- set_sort_order yazıcıları da sıralayabilsin.
create or replace function public.set_sort_order(p_table text, p_ids uuid[])
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  i int;
begin
  s := public.require_role('owner');
  if p_table not in ('menu_categories', 'menu_items', 'payment_methods', 'areas', 'tables', 'printers') then
    raise exception 'Sıralanamayan tablo: %', p_table;
  end if;
  for i in 1 .. coalesce(array_length(p_ids, 1), 0) loop
    execute format(
      'update public.%I set sort_order = $1 where id = $2 and business_id = $3', p_table)
      using i, p_ids[i], s.business_id;
  end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- Rapor: günlük gruplama işletmenin kapanış saatine ve saat dilimine göre.
-- (Tarih aralığını uygulama kapanış saatine göre kaydırarak gönderir.)
-- ---------------------------------------------------------------------------
create or replace function public.business_report(p_from timestamptz, p_to timestamptz)
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare
  s public.staff;
  v_biz uuid;
  v_tz text;
  v_offset interval;
  v_result jsonb;
begin
  s := public.require_role('owner', 'cashier');
  v_biz := s.business_id;
  if p_from is null or p_to is null or p_to <= p_from then
    raise exception 'Tarih aralığı hatalı';
  end if;
  select coalesce(timezone, 'Europe/Istanbul'), closing_time - time '00:00'
    into v_tz, v_offset
    from public.businesses where id = v_biz;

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
      from (select ((created_at at time zone v_tz) - v_offset)::date as day,
                   sum(amount_kurus) as amount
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

-- Kategori ve yazıcı aynı işletmenin olmalı.
drop policy "patron ekler" on public.category_printers;
create policy "patron ekler" on public.category_printers
  for insert to authenticated
  with check (
    business_id = public.app_business_id()
    and public.app_has_role('owner')
    and exists (select 1 from public.menu_categories c
                where c.id = category_id and c.business_id = category_printers.business_id)
    and exists (select 1 from public.printers p
                where p.id = printer_id and p.business_id = category_printers.business_id));
