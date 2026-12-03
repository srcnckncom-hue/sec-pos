-- 1) QR'dan gelen kalemler ayrı işaretlenir (adisyonda ve masa kartında "QR").
-- 2) Ürün stoğu: isteğe bağlı takip; satışta düşer, iptalde geri gelir,
--    eksiye düşebilir ve satış durmaz.
-- 3) QR menüde işletme bilgileri: Wi-Fi, adres, telefon, e-posta.

-- 1) Kaynak ---------------------------------------------------------------
alter table public.order_items
  add column source text not null default 'staff' check (source in ('staff', 'qr'));

create or replace function public.order_items_source()
returns trigger language plpgsql as $$
begin
  if current_setting('secpos.item_source', true) = 'qr' then
    new.source := 'qr';
  end if;
  return new;
end
$$;
create trigger order_items_source before insert on public.order_items
  for each row execute function public.order_items_source();

drop view public.order_summaries;
drop view public.order_item_lines;

create view public.order_item_lines with (security_invoker = true) as
select
  oi.*,
  case
    when oi.status = 'cancelled' or oi.is_complimentary then 0
    else oi.unit_price_kurus * oi.quantity - oi.discount_kurus
  end as line_total_kurus,
  coalesce(pi.paid_quantity, 0)::int as paid_quantity,
  coalesce(pi.paid_amount_kurus, 0)::bigint as paid_amount_kurus
from public.order_items oi
left join lateral (
  select sum(x.quantity) as paid_quantity, sum(x.amount_kurus) as paid_amount_kurus
  from public.payment_items x
  where x.order_item_id = oi.id
) pi on true;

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

grant select on public.order_item_lines, public.order_summaries to authenticated;

create or replace function public.accept_qr_order(p_call_id uuid)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  c public.table_calls;
  v_order uuid;
  v_items jsonb;
begin
  s := public.require_role('owner', 'cashier', 'waiter');
  select * into c from public.table_calls
   where id = p_call_id and business_id = s.business_id and kind = 'order' for update;
  if not found then
    raise exception 'Sipariş bulunamadı';
  end if;
  if c.status <> 'open' then
    raise exception 'Bu sipariş zaten işlendi';
  end if;

  v_order := public.open_order(c.table_id);
  select jsonb_agg(jsonb_build_object(
           'menu_item_id', x ->> 'menu_item_id',
           'quantity', (x ->> 'quantity')::int,
           'note', case when ord = 1 then c.note end))
    into v_items
    from jsonb_array_elements(c.items) with ordinality as e(x, ord);
  -- Eklenen kalemler "QR'dan" olarak işaretlenir (order_items_source tetikleyicisi).
  perform set_config('secpos.item_source', 'qr', true);
  perform public.add_order_items(v_order, v_items);
  perform set_config('secpos.item_source', '', true);

  update public.table_calls
     set status = 'done', resolved_at = now(), resolved_by = s.id
   where id = c.id;
  perform public.log_action(s, 'accept_qr_order', 'table_call', c.id,
                            jsonb_build_object('order_id', v_order));
  return v_order;
end
$$;


-- 2) Stok -----------------------------------------------------------------
alter table public.menu_items
  add column track_stock boolean not null default false,
  add column stock_qty int not null default 0;

-- Kalemin geçerli (iptal edilmemiş) adedi değiştikçe stok o kadar oynar.
-- Kısmi iptal ve adisyon bölme satır ekleyip azalttığı için net etki doğru çıkar.
-- Silme yok sayılır (kalemler yalnız işletme silinirken silinir).
create or replace function public.order_items_stock()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_old int := 0;
  v_new int := 0;
begin
  if tg_op = 'UPDATE' and old.status <> 'cancelled' then
    v_old := old.quantity;
  end if;
  if new.status <> 'cancelled' then
    v_new := new.quantity;
  end if;
  if tg_op = 'UPDATE' and old.menu_item_id is distinct from new.menu_item_id then
    update public.menu_items set stock_qty = stock_qty + v_old
     where id = old.menu_item_id and track_stock;
    v_old := 0;
  end if;
  if v_new <> v_old and new.menu_item_id is not null then
    update public.menu_items set stock_qty = stock_qty - (v_new - v_old)
     where id = new.menu_item_id and track_stock;
  end if;
  return new;
end
$$;
create trigger order_items_stock after insert or update of quantity, status, menu_item_id
  on public.order_items for each row execute function public.order_items_stock();

-- 3) QR bilgileri ---------------------------------------------------------
alter table public.business_settings
  add column qr_wifi_name text check (qr_wifi_name is null or length(qr_wifi_name) <= 64),
  add column qr_wifi_password text check (qr_wifi_password is null or length(qr_wifi_password) <= 64),
  add column qr_address text check (qr_address is null or length(qr_address) <= 300),
  add column qr_phone text check (qr_phone is null or length(qr_phone) <= 40),
  add column qr_email text check (qr_email is null or length(qr_email) <= 120);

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

