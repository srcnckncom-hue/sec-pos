-- SEC POS: ilk şema
-- Çok işletmeli yapı: her tabloda business_id, RLS ile her işletme yalnız
-- kendi verisini görür. Para her yerde kuruş cinsinden tam sayı (bigint).
-- Adisyon/ödeme yazma işlemleri yalnız RPC (security definer) üzerinden.

-- ---------------------------------------------------------------------------
-- Türler
-- ---------------------------------------------------------------------------
create type public.staff_role as enum ('owner', 'cashier', 'waiter', 'kitchen');
create type public.station as enum ('kitchen', 'bar');
create type public.payment_kind as enum ('cash', 'card', 'account', 'other');
create type public.order_status as enum ('open', 'closed', 'cancelled', 'merged');
create type public.item_status as enum ('new', 'preparing', 'ready', 'served', 'cancelled');

-- ---------------------------------------------------------------------------
-- İşletme ve personel
-- ---------------------------------------------------------------------------
create table public.businesses (
  id uuid primary key default gen_random_uuid(),
  -- Kod, giriş e-postasının alan adında kullanılır: harf/rakam, arada tek tire.
  code text not null unique
    check (code ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and length(code) between 3 and 30),
  name text not null check (length(trim(name)) > 0),
  status text not null default 'trial',
  created_at timestamptz not null default now()
);

create table public.staff (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  user_id uuid unique references auth.users (id) on delete set null,
  username text not null
    check (username ~ '^[a-z0-9]+([._-][a-z0-9]+)*$' and length(username) between 2 and 30),
  full_name text not null check (length(trim(full_name)) > 0),
  role public.staff_role not null,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index on public.staff (business_id);
-- Silinen (pasif) personelin kullanıcı adı yeniden kullanılabilir.
create unique index staff_username_active on public.staff (business_id, username) where active;

-- ---------------------------------------------------------------------------
-- Bölümler (masa kategorileri) ve masalar. Silme = active=false.
-- ---------------------------------------------------------------------------
create table public.areas (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  name text not null check (length(trim(name)) > 0),
  sort_order int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index on public.areas (business_id);

create table public.tables (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  area_id uuid not null references public.areas (id),
  name text not null check (length(trim(name)) > 0),
  seats int check (seats is null or seats > 0),
  sort_order int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index on public.tables (business_id);
create index on public.tables (area_id);

-- ---------------------------------------------------------------------------
-- Menü
-- ---------------------------------------------------------------------------
create table public.menu_categories (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  name text not null check (length(trim(name)) > 0),
  station public.station not null default 'kitchen',
  sort_order int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index on public.menu_categories (business_id);

create table public.menu_items (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  category_id uuid not null references public.menu_categories (id),
  name text not null check (length(trim(name)) > 0),
  description text,
  price_kurus bigint not null check (price_kurus >= 0),
  available boolean not null default true,
  translations jsonb not null default '{}'::jsonb,
  sort_order int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index on public.menu_items (business_id);
create index on public.menu_items (category_id);

-- ---------------------------------------------------------------------------
-- Ödeme yöntemleri ve cari hesaplar
-- ---------------------------------------------------------------------------
create table public.payment_methods (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  name text not null check (length(trim(name)) > 0),
  kind public.payment_kind not null,
  sort_order int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index on public.payment_methods (business_id);

create table public.customer_accounts (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  name text not null check (length(trim(name)) > 0),
  phone text,
  note text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index on public.customer_accounts (business_id);

-- ---------------------------------------------------------------------------
-- Adisyon
-- ---------------------------------------------------------------------------
create table public.orders (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  table_id uuid references public.tables (id),
  label text,
  note text,
  status public.order_status not null default 'open',
  merged_into uuid references public.orders (id),
  opened_by uuid references public.staff (id),
  opened_at timestamptz not null default now(),
  closed_by uuid references public.staff (id),
  closed_at timestamptz
);
create index on public.orders (business_id, status);
create index on public.orders (table_id) where status = 'open';

create table public.order_items (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  order_id uuid not null references public.orders (id) on delete cascade,
  menu_item_id uuid references public.menu_items (id),
  name text not null,
  unit_price_kurus bigint not null check (unit_price_kurus >= 0),
  quantity int not null check (quantity > 0),
  discount_kurus bigint not null default 0 check (discount_kurus >= 0),
  is_complimentary boolean not null default false,
  note text,
  station public.station not null default 'kitchen',
  status public.item_status not null default 'new',
  added_by uuid references public.staff (id),
  created_at timestamptz not null default now(),
  cancelled_by uuid references public.staff (id),
  cancelled_at timestamptz,
  cancel_reason text,
  check (discount_kurus <= unit_price_kurus * quantity)
);
create index on public.order_items (order_id);
create index on public.order_items (business_id, status);

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  order_id uuid not null references public.orders (id) on delete cascade,
  method_id uuid not null references public.payment_methods (id),
  account_id uuid references public.customer_accounts (id),
  amount_kurus bigint not null check (amount_kurus > 0),
  tip_kurus bigint not null default 0 check (tip_kurus >= 0),
  created_by uuid references public.staff (id),
  created_at timestamptz not null default now()
);
create index on public.payments (order_id);
create index on public.payments (business_id, created_at);

-- Kalem seçerek ödemede hangi kalemin kaç adedinin ödendiği.
create table public.payment_items (
  payment_id uuid not null references public.payments (id) on delete cascade,
  order_item_id uuid not null references public.order_items (id) on delete cascade,
  quantity int not null check (quantity > 0),
  amount_kurus bigint not null check (amount_kurus >= 0),
  primary key (payment_id, order_item_id)
);
create index on public.payment_items (order_item_id);

-- Cari hareketleri: + borç (adisyon cariye aktarıldı), - tahsilat.
create table public.account_entries (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  account_id uuid not null references public.customer_accounts (id),
  order_id uuid references public.orders (id),
  payment_id uuid references public.payments (id),
  amount_kurus bigint not null check (amount_kurus <> 0),
  note text,
  created_by uuid references public.staff (id),
  created_at timestamptz not null default now()
);
create index on public.account_entries (account_id);

create table public.audit_log (
  id bigint generated always as identity primary key,
  business_id uuid not null references public.businesses (id) on delete cascade,
  staff_id uuid references public.staff (id),
  action text not null,
  entity text not null,
  entity_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index on public.audit_log (business_id, created_at desc);

-- ---------------------------------------------------------------------------
-- Yardımcı fonksiyonlar
-- ---------------------------------------------------------------------------
create or replace function public.app_business_id()
returns uuid
language sql stable security definer set search_path = public
as $$
  select business_id from public.staff where user_id = auth.uid() and active
$$;

create or replace function public.app_has_role(variadic p_roles public.staff_role[])
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.staff
    where user_id = auth.uid() and active and role = any (p_roles)
  )
$$;

create or replace function public.require_role(variadic p_roles public.staff_role[])
returns public.staff
language plpgsql stable security definer set search_path = public
as $$
declare
  s public.staff;
begin
  select * into s from public.staff where user_id = auth.uid() and active;
  if not found then
    raise exception 'Oturum bulunamadı' using errcode = '42501';
  end if;
  if not (s.role = any (p_roles)) then
    raise exception 'Bu işlem için yetkiniz yok' using errcode = '42501';
  end if;
  return s;
end
$$;

create or replace function public.log_action(
  p_staff public.staff, p_action text, p_entity text, p_entity_id uuid,
  p_details jsonb default '{}'::jsonb)
returns void
language sql security definer set search_path = public
as $$
  insert into public.audit_log (business_id, staff_id, action, entity, entity_id, details)
  values (p_staff.business_id, p_staff.id, p_action, p_entity, p_entity_id,
          coalesce(p_details, '{}'::jsonb))
$$;

-- ---------------------------------------------------------------------------
-- Hesap görünümleri (RLS çağıranın yetkisiyle çalışır)
-- ---------------------------------------------------------------------------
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
  coalesce(l.item_count, 0)::int as item_count
from public.orders o
left join public.tables t on t.id = o.table_id
left join lateral (
  select sum(line_total_kurus) as total_kurus,
         sum(quantity) filter (where status <> 'cancelled') as item_count
  from public.order_item_lines where order_id = o.id
) l on true
left join lateral (
  select sum(amount_kurus) as paid_kurus from public.payments where order_id = o.id
) p on true;

create view public.account_balances with (security_invoker = true) as
select a.*, coalesce(sum(e.amount_kurus), 0)::bigint as balance_kurus
from public.customer_accounts a
left join public.account_entries e on e.account_id = a.id
group by a.id;

-- RPC'lerin içinde kullanılan kalan tutar (RLS'siz, iç kullanım).
create or replace function public.order_remaining_kurus(p_order_id uuid)
returns bigint
language sql stable security definer set search_path = public
as $$
  select
    coalesce((select sum(case when status = 'cancelled' or is_complimentary then 0
                              else unit_price_kurus * quantity - discount_kurus end)
              from public.order_items where order_id = p_order_id), 0)
    - coalesce((select sum(amount_kurus) from public.payments where order_id = p_order_id), 0)
$$;

create or replace function public.item_paid_quantity(p_item_id uuid)
returns int
language sql stable security definer set search_path = public
as $$
  select coalesce(sum(quantity), 0)::int from public.payment_items where order_item_id = p_item_id
$$;

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------
alter table public.businesses enable row level security;
alter table public.staff enable row level security;
alter table public.areas enable row level security;
alter table public.tables enable row level security;
alter table public.menu_categories enable row level security;
alter table public.menu_items enable row level security;
alter table public.payment_methods enable row level security;
alter table public.customer_accounts enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.payments enable row level security;
alter table public.payment_items enable row level security;
alter table public.account_entries enable row level security;
alter table public.audit_log enable row level security;

create policy "kendi işletmesi" on public.businesses
  for select to authenticated using (id = public.app_business_id());
create policy "patron günceller" on public.businesses
  for update to authenticated
  using (id = public.app_business_id() and public.app_has_role('owner'))
  with check (id = public.app_business_id());

create policy "aynı işletme" on public.staff
  for select to authenticated using (business_id = public.app_business_id());

-- Yönetim tabloları: herkes okur, patron yazar.
do $$
declare
  t text;
begin
  foreach t in array array['areas', 'tables', 'menu_categories', 'menu_items', 'payment_methods']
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
  end loop;
end
$$;

create policy "aynı işletme okur" on public.customer_accounts
  for select to authenticated using (business_id = public.app_business_id());
create policy "patron ve kasa ekler" on public.customer_accounts
  for insert to authenticated
  with check (business_id = public.app_business_id() and public.app_has_role('owner', 'cashier'));
create policy "patron ve kasa günceller" on public.customer_accounts
  for update to authenticated
  using (business_id = public.app_business_id() and public.app_has_role('owner', 'cashier'))
  with check (business_id = public.app_business_id());

-- Adisyon tabloları: okuma serbest (aynı işletme), yazma yalnız RPC.
create policy "aynı işletme okur" on public.orders
  for select to authenticated using (business_id = public.app_business_id());
create policy "aynı işletme okur" on public.order_items
  for select to authenticated using (business_id = public.app_business_id());
create policy "aynı işletme okur" on public.payments
  for select to authenticated using (business_id = public.app_business_id());
create policy "aynı işletme okur" on public.payment_items
  for select to authenticated using (
    exists (select 1 from public.payments p
            where p.id = payment_id and p.business_id = public.app_business_id()));
create policy "aynı işletme okur" on public.account_entries
  for select to authenticated using (business_id = public.app_business_id());
create policy "patron okur" on public.audit_log
  for select to authenticated
  using (business_id = public.app_business_id() and public.app_has_role('owner'));

-- ---------------------------------------------------------------------------
-- İşletme kurulumu (yalnız edge function / service_role çağırır)
-- ---------------------------------------------------------------------------
create or replace function public.bootstrap_business(
  p_code text, p_name text, p_user_id uuid, p_username text, p_full_name text)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_business uuid;
begin
  insert into public.businesses (code, name) values (p_code, p_name)
  returning id into v_business;

  insert into public.staff (business_id, user_id, username, full_name, role)
  values (v_business, p_user_id, p_username, p_full_name, 'owner');

  insert into public.payment_methods (business_id, name, kind, sort_order) values
    (v_business, 'Nakit', 'cash', 1),
    (v_business, 'Kredi Kartı', 'card', 2),
    (v_business, 'Cari', 'account', 3);

  return v_business;
end
$$;

revoke execute on function public.bootstrap_business(text, text, uuid, text, text)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Adisyon RPC'leri
-- ---------------------------------------------------------------------------

-- Masanın açık adisyonunu döner, yoksa açar.
create or replace function public.open_order(p_table_id uuid)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  v_order uuid;
begin
  s := public.require_role('owner', 'cashier', 'waiter');
  perform 1 from public.tables
   where id = p_table_id and business_id = s.business_id and active;
  if not found then
    raise exception 'Masa bulunamadı';
  end if;

  perform pg_advisory_xact_lock(hashtext(p_table_id::text));

  select id into v_order from public.orders
   where table_id = p_table_id and status = 'open'
   order by opened_at limit 1;
  if found then
    return v_order;
  end if;

  insert into public.orders (business_id, table_id, opened_by)
  values (s.business_id, p_table_id, s.id)
  returning id into v_order;
  return v_order;
end
$$;

-- Açık bir adisyonu kilitleyip döner (iç kullanım).
create or replace function public.lock_open_order(p_staff public.staff, p_order_id uuid)
returns public.orders
language plpgsql security definer set search_path = public
as $$
declare
  o public.orders;
begin
  select * into o from public.orders
   where id = p_order_id and business_id = p_staff.business_id
   for update;
  if not found then
    raise exception 'Adisyon bulunamadı';
  end if;
  if o.status <> 'open' then
    raise exception 'Adisyon kapalı';
  end if;
  return o;
end
$$;

-- p_items: [{"menu_item_id": uuid, "quantity": int, "note": text}]
create or replace function public.add_order_items(p_order_id uuid, p_items jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  r record;
  m record;
begin
  s := public.require_role('owner', 'cashier', 'waiter');
  perform public.lock_open_order(s, p_order_id);

  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'Ürün seçilmedi';
  end if;

  for r in select * from jsonb_to_recordset(p_items)
             as x(menu_item_id uuid, quantity int, note text)
  loop
    if r.quantity is null or r.quantity <= 0 then
      raise exception 'Adet hatalı';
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
      raise exception '% stokta yok', m.name;
    end if;

    insert into public.order_items
      (business_id, order_id, menu_item_id, name, unit_price_kurus, quantity, note, station, added_by)
    values
      (s.business_id, p_order_id, m.id, m.name, m.price_kurus, r.quantity,
       nullif(trim(r.note), ''), m.station, s.id);
  end loop;
end
$$;

-- Kalem iptali (kısmi adet olabilir). Ödenmiş adet iptal edilemez.
create or replace function public.cancel_order_item(
  p_item_id uuid, p_quantity int, p_reason text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  it public.order_items;
  v_paid int;
begin
  s := public.require_role('owner', 'cashier');
  select * into it from public.order_items
   where id = p_item_id and business_id = s.business_id for update;
  if not found or it.status = 'cancelled' then
    raise exception 'Kalem bulunamadı';
  end if;
  perform public.lock_open_order(s, it.order_id);

  v_paid := public.item_paid_quantity(it.id);
  if p_quantity is null or p_quantity <= 0 or p_quantity > it.quantity - v_paid then
    raise exception 'İptal adedi hatalı (ödenmemiş adet: %)', it.quantity - v_paid;
  end if;

  if p_quantity = it.quantity then
    update public.order_items
       set status = 'cancelled', cancelled_by = s.id, cancelled_at = now(),
           cancel_reason = nullif(trim(p_reason), '')
     where id = it.id;
  else
    update public.order_items set quantity = quantity - p_quantity,
           discount_kurus = least(discount_kurus, unit_price_kurus * (quantity - p_quantity))
     where id = it.id;
    insert into public.order_items
      (business_id, order_id, menu_item_id, name, unit_price_kurus, quantity, note,
       station, status, added_by, created_at, cancelled_by, cancelled_at, cancel_reason)
    values
      (it.business_id, it.order_id, it.menu_item_id, it.name, it.unit_price_kurus, p_quantity,
       it.note, it.station, 'cancelled', it.added_by, it.created_at, s.id, now(),
       nullif(trim(p_reason), ''));
  end if;

  perform public.log_action(s, 'cancel_item', 'order_item', it.id,
    jsonb_build_object('order_id', it.order_id, 'name', it.name,
                       'quantity', p_quantity, 'reason', p_reason));
end
$$;

-- İkram aç/kapat.
create or replace function public.set_item_complimentary(p_item_id uuid, p_value boolean)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  it public.order_items;
begin
  s := public.require_role('owner', 'cashier');
  select * into it from public.order_items
   where id = p_item_id and business_id = s.business_id and status <> 'cancelled' for update;
  if not found then
    raise exception 'Kalem bulunamadı';
  end if;
  perform public.lock_open_order(s, it.order_id);
  if public.item_paid_quantity(it.id) > 0 then
    raise exception 'Ödemesi alınmış kalem değiştirilemez';
  end if;
  update public.order_items set is_complimentary = p_value where id = it.id;
  perform public.log_action(s, case when p_value then 'complimentary' else 'complimentary_off' end,
    'order_item', it.id, jsonb_build_object('order_id', it.order_id, 'name', it.name));
end
$$;

-- Kalem indirimi (satır toplamından düşülen kuruş).
create or replace function public.set_item_discount(p_item_id uuid, p_discount_kurus bigint)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  it public.order_items;
begin
  s := public.require_role('owner', 'cashier');
  select * into it from public.order_items
   where id = p_item_id and business_id = s.business_id and status <> 'cancelled' for update;
  if not found then
    raise exception 'Kalem bulunamadı';
  end if;
  perform public.lock_open_order(s, it.order_id);
  if public.item_paid_quantity(it.id) > 0 then
    raise exception 'Ödemesi alınmış kalem değiştirilemez';
  end if;
  if p_discount_kurus < 0 or p_discount_kurus > it.unit_price_kurus * it.quantity then
    raise exception 'İndirim tutarı hatalı';
  end if;
  update public.order_items set discount_kurus = p_discount_kurus where id = it.id;
  perform public.log_action(s, 'discount', 'order_item', it.id,
    jsonb_build_object('order_id', it.order_id, 'name', it.name,
                       'discount_kurus', p_discount_kurus));
end
$$;

-- Mutfak/bar ve garson için kalem durumu.
create or replace function public.set_item_status(p_item_id uuid, p_status public.item_status)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
begin
  s := public.require_role('owner', 'cashier', 'waiter', 'kitchen');
  if p_status = 'cancelled' then
    raise exception 'İptal için cancel_order_item kullanılır';
  end if;
  update public.order_items set status = p_status
   where id = p_item_id and business_id = s.business_id and status <> 'cancelled';
  if not found then
    raise exception 'Kalem bulunamadı';
  end if;
end
$$;

create or replace function public.set_order_note(p_order_id uuid, p_note text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
begin
  s := public.require_role('owner', 'cashier', 'waiter');
  perform public.lock_open_order(s, p_order_id);
  update public.orders set note = nullif(trim(p_note), '') where id = p_order_id;
end
$$;

-- Masa taşıma. Hedef masada açık adisyon varsa ikisi birleştirilir.
create or replace function public.move_order(p_order_id uuid, p_target_table_id uuid)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  o public.orders;
  v_target uuid;
begin
  s := public.require_role('owner', 'cashier', 'waiter');
  o := public.lock_open_order(s, p_order_id);

  perform 1 from public.tables
   where id = p_target_table_id and business_id = s.business_id and active;
  if not found then
    raise exception 'Hedef masa bulunamadı';
  end if;
  if o.table_id = p_target_table_id then
    raise exception 'Adisyon zaten bu masada';
  end if;

  perform pg_advisory_xact_lock(hashtext(p_target_table_id::text));
  select id into v_target from public.orders
   where table_id = p_target_table_id and status = 'open'
   order by opened_at limit 1
   for update;

  if v_target is null then
    update public.orders set table_id = p_target_table_id, label = null where id = o.id;
    perform public.log_action(s, 'move', 'order', o.id,
      jsonb_build_object('from_table', o.table_id, 'to_table', p_target_table_id));
    return o.id;
  end if;

  update public.order_items set order_id = v_target where order_id = o.id;
  update public.payments set order_id = v_target where order_id = o.id;
  update public.account_entries set order_id = v_target where order_id = o.id;
  update public.orders
     set status = 'merged', merged_into = v_target, closed_by = s.id, closed_at = now()
   where id = o.id;
  if o.note is not null then
    update public.orders
       set note = concat_ws(' / ', note, o.note) where id = v_target;
  end if;
  perform public.log_action(s, 'merge', 'order', o.id,
    jsonb_build_object('from_table', o.table_id, 'to_table', p_target_table_id,
                       'into_order', v_target));
  return v_target;
end
$$;

-- Adisyonu ayırma: seçilen kalemler aynı masada yeni bir adisyona taşınır.
-- p_items: [{"order_item_id": uuid, "quantity": int}]
create or replace function public.split_order(p_order_id uuid, p_items jsonb)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  o public.orders;
  r record;
  it public.order_items;
  v_new uuid;
  v_paid int;
  v_count int;
begin
  s := public.require_role('owner', 'cashier', 'waiter');
  o := public.lock_open_order(s, p_order_id);

  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'Kalem seçilmedi';
  end if;

  select count(*) into v_count from public.orders
   where table_id = o.table_id and status = 'open';
  if o.label is null then
    update public.orders set label = 'A' where id = o.id;
  end if;

  insert into public.orders (business_id, table_id, label, opened_by)
  values (s.business_id, o.table_id, chr(65 + v_count), s.id)
  returning id into v_new;

  for r in select * from jsonb_to_recordset(p_items) as x(order_item_id uuid, quantity int)
  loop
    select * into it from public.order_items
     where id = r.order_item_id and order_id = o.id and status <> 'cancelled' for update;
    if not found then
      raise exception 'Kalem bulunamadı';
    end if;
    v_paid := public.item_paid_quantity(it.id);
    if r.quantity is null or r.quantity <= 0 or r.quantity > it.quantity - v_paid then
      raise exception '% için adet hatalı (ödenmemiş adet: %)', it.name, it.quantity - v_paid;
    end if;

    if r.quantity = it.quantity then
      update public.order_items set order_id = v_new where id = it.id;
    else
      update public.order_items
         set quantity = quantity - r.quantity,
             discount_kurus = least(discount_kurus, unit_price_kurus * (quantity - r.quantity))
       where id = it.id;
      insert into public.order_items
        (business_id, order_id, menu_item_id, name, unit_price_kurus, quantity,
         is_complimentary, note, station, status, added_by, created_at)
      values
        (it.business_id, v_new, it.menu_item_id, it.name, it.unit_price_kurus, r.quantity,
         it.is_complimentary, it.note, it.station, it.status, it.added_by, it.created_at);
    end if;
  end loop;

  perform public.log_action(s, 'split', 'order', o.id,
    jsonb_build_object('new_order', v_new, 'items', p_items));
  return v_new;
end
$$;

-- Ödeme. p_items verilirse kalem seçerek ödeme: tutar sunucuda hesaplanır.
-- Yöntem "cari" ise p_account_id zorunlu ve cari hesaba borç yazılır.
-- Kalan sıfırlanınca adisyon kapanır.
create or replace function public.add_payment(
  p_order_id uuid,
  p_method_id uuid,
  p_amount_kurus bigint,
  p_tip_kurus bigint default 0,
  p_account_id uuid default null,
  p_items jsonb default null)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  o public.orders;
  pm public.payment_methods;
  r record;
  it public.order_items;
  v_paid_qty int;
  v_paid_amount bigint;
  v_line bigint;
  v_alloc bigint;
  v_amount bigint := 0;
  v_allocs jsonb := '[]'::jsonb;
  v_remaining bigint;
  v_payment uuid;
  a record;
begin
  s := public.require_role('owner', 'cashier');
  o := public.lock_open_order(s, p_order_id);

  select * into pm from public.payment_methods
   where id = p_method_id and business_id = s.business_id and active;
  if not found then
    raise exception 'Ödeme yöntemi bulunamadı';
  end if;

  if pm.kind = 'account' then
    perform 1 from public.customer_accounts
     where id = p_account_id and business_id = s.business_id and active;
    if not found then
      raise exception 'Cari hesap seçilmedi';
    end if;
  elsif p_account_id is not null then
    raise exception 'Cari hesap yalnız cari ödeme yönteminde seçilir';
  end if;

  if p_items is not null and jsonb_array_length(p_items) > 0 then
    for r in select * from jsonb_to_recordset(p_items) as x(order_item_id uuid, quantity int)
    loop
      select * into it from public.order_items
       where id = r.order_item_id and order_id = o.id and status <> 'cancelled';
      if not found then
        raise exception 'Kalem bulunamadı';
      end if;
      select coalesce(sum(quantity), 0), coalesce(sum(amount_kurus), 0)
        into v_paid_qty, v_paid_amount
        from public.payment_items where order_item_id = it.id;
      if r.quantity is null or r.quantity <= 0 or r.quantity > it.quantity - v_paid_qty then
        raise exception '% için adet hatalı (ödenmemiş adet: %)', it.name, it.quantity - v_paid_qty;
      end if;
      v_line := case when it.is_complimentary then 0
                     else it.unit_price_kurus * it.quantity - it.discount_kurus end;
      if r.quantity = it.quantity - v_paid_qty then
        v_alloc := v_line - v_paid_amount;
      else
        v_alloc := round(v_line::numeric * r.quantity / it.quantity)::bigint;
      end if;
      v_amount := v_amount + v_alloc;
      v_allocs := v_allocs || jsonb_build_object(
        'order_item_id', it.id, 'quantity', r.quantity, 'amount_kurus', v_alloc);
    end loop;
  else
    v_amount := p_amount_kurus;
  end if;

  v_remaining := public.order_remaining_kurus(o.id);
  if v_amount is null or v_amount <= 0 then
    raise exception 'Tutar hatalı';
  end if;
  if v_amount > v_remaining then
    raise exception 'Tutar kalan tutardan büyük (kalan: % kuruş)', v_remaining;
  end if;
  if coalesce(p_tip_kurus, 0) < 0 then
    raise exception 'Bahşiş hatalı';
  end if;

  insert into public.payments
    (business_id, order_id, method_id, account_id, amount_kurus, tip_kurus, created_by)
  values
    (s.business_id, o.id, pm.id, p_account_id, v_amount, coalesce(p_tip_kurus, 0), s.id)
  returning id into v_payment;

  for a in select * from jsonb_to_recordset(v_allocs)
             as x(order_item_id uuid, quantity int, amount_kurus bigint)
  loop
    insert into public.payment_items (payment_id, order_item_id, quantity, amount_kurus)
    values (v_payment, a.order_item_id, a.quantity, a.amount_kurus);
  end loop;

  if pm.kind = 'account' then
    insert into public.account_entries
      (business_id, account_id, order_id, payment_id, amount_kurus, note, created_by)
    values
      (s.business_id, p_account_id, o.id, v_payment, v_amount, 'Adisyon cariye aktarıldı', s.id);
  end if;

  v_remaining := v_remaining - v_amount;
  if v_remaining <= 0 then
    update public.orders set status = 'closed', closed_by = s.id, closed_at = now()
     where id = o.id;
  end if;

  return jsonb_build_object(
    'payment_id', v_payment,
    'amount_kurus', v_amount,
    'remaining_kurus', v_remaining,
    'closed', v_remaining <= 0);
end
$$;

-- Tutarı sıfır olan (ör. tamamı ikram) ya da boş adisyonu kapatır.
create or replace function public.close_order(p_order_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  o public.orders;
  v_has_items boolean;
begin
  s := public.require_role('owner', 'cashier');
  o := public.lock_open_order(s, p_order_id);
  if public.order_remaining_kurus(o.id) > 0 then
    raise exception 'Adisyonda ödenmemiş tutar var';
  end if;
  select exists (select 1 from public.order_items
                 where order_id = o.id and status <> 'cancelled') into v_has_items;
  update public.orders
     set status = case when v_has_items then 'closed' else 'cancelled' end::public.order_status,
         closed_by = s.id, closed_at = now()
   where id = o.id;
  perform public.log_action(s, 'close', 'order', o.id, '{}'::jsonb);
end
$$;

-- Cari tahsilatı (müşteri borcunu öder): eksi kayıt.
create or replace function public.record_account_payment(
  p_account_id uuid, p_amount_kurus bigint, p_note text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
begin
  s := public.require_role('owner', 'cashier');
  perform 1 from public.customer_accounts
   where id = p_account_id and business_id = s.business_id;
  if not found then
    raise exception 'Cari hesap bulunamadı';
  end if;
  if p_amount_kurus is null or p_amount_kurus <= 0 then
    raise exception 'Tutar hatalı';
  end if;
  insert into public.account_entries (business_id, account_id, amount_kurus, note, created_by)
  values (s.business_id, p_account_id, -p_amount_kurus,
          coalesce(nullif(trim(p_note), ''), 'Tahsilat'), s.id);
  perform public.log_action(s, 'account_payment', 'customer_account', p_account_id,
    jsonb_build_object('amount_kurus', p_amount_kurus));
end
$$;

-- İç yardımcıları dışarıya kapat.
revoke execute on function public.lock_open_order(public.staff, uuid) from public, anon, authenticated;
revoke execute on function public.log_action(public.staff, text, text, uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.order_remaining_kurus(uuid) from public, anon;
revoke execute on function public.item_paid_quantity(uuid) from public, anon;

-- ---------------------------------------------------------------------------
-- Realtime: masa ve sipariş ekranları canlı güncellensin.
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table
      public.orders, public.order_items, public.payments, public.tables, public.areas;
  end if;
end
$$;
