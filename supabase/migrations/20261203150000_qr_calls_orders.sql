-- QR'dan garson çağırma, hesap isteme ve sipariş.
-- Her biri işletme ayarından açılıp kapatılır (varsayılan kapalı).
-- Müşteri siparişi doğrudan adisyona yazılmaz: personel "Onayla" deyince
-- masanın adisyonuna eklenir (QR fotoğrafıyla uzaktan sahte sipariş olmasın).

alter table public.business_settings
  add column qr_ordering_enabled boolean not null default false,
  add column qr_waiter_call_enabled boolean not null default false;

create table public.table_calls (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  table_id uuid not null references public.tables (id) on delete cascade,
  kind text not null check (kind in ('waiter', 'bill', 'order')),
  status text not null default 'open' check (status in ('open', 'done', 'rejected')),
  -- Sipariş için: [{menu_item_id, name, quantity, unit_price_kurus}] (fiyat sunucuda hesaplanır)
  items jsonb not null default '[]'::jsonb,
  total_kurus bigint not null default 0,
  note text check (note is null or length(note) <= 300),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid references public.staff (id) on delete set null
);
create index on public.table_calls (business_id, status);
create index on public.table_calls (table_id, status);

alter table public.table_calls enable row level security;
-- Personel yalnız okur; yazma işlemleri aşağıdaki fonksiyonlarla.
create policy "aynı işletme okur" on public.table_calls for select to authenticated
  using (business_id = public.app_business_id());

-- QR adresinden masayı bulur (askıdaki işletme, pasif masa → hata).
create or replace function public.qr_table(p_code text, p_table_token text)
returns public.tables
language plpgsql stable security definer set search_path = public
as $$
declare
  t public.tables;
begin
  select t2.* into t
    from public.tables t2
    join public.businesses b on b.id = t2.business_id
    join public.areas a on a.id = t2.area_id
   where b.code = lower(trim(p_code)) and b.status in ('trial', 'active')
     and t2.qr_token = trim(coalesce(p_table_token, '')) and t2.active and a.active;
  if not found then
    raise exception 'Masa bulunamadı' using errcode = 'P0002';
  end if;
  return t;
end
$$;

create or replace function public.qr_call(p_code text, p_table_token text, p_kind text)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  t public.tables;
  v_id uuid;
begin
  if p_kind not in ('waiter', 'bill') then
    raise exception 'Geçersiz istek';
  end if;
  t := public.qr_table(p_code, p_table_token);
  if not coalesce((select qr_waiter_call_enabled from public.business_settings
                    where business_id = t.business_id), false) then
    raise exception 'Bu işletmede garson çağırma kapalı' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtext('call' || t.id::text));
  -- Aynı masada açık aynı istek varsa yenisini açma (tekrar tekrar basılmasın).
  select id into v_id from public.table_calls
   where table_id = t.id and kind = p_kind and status = 'open';
  if found then
    return v_id;
  end if;

  insert into public.table_calls (business_id, table_id, kind)
  values (t.business_id, t.id, p_kind)
  returning id into v_id;
  return v_id;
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
    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'menu_item_id', m.id, 'name', m.name, 'quantity', r.quantity,
      'unit_price_kurus', m.price_kurus));
    v_total := v_total + m.price_kurus * r.quantity;
  end loop;

  insert into public.table_calls (business_id, table_id, kind, items, total_kurus, note)
  values (t.business_id, t.id, 'order', v_items, v_total,
          nullif(left(trim(coalesce(p_note, '')), 300), ''))
  returning id into v_id;
  return v_id;
end
$$;

-- Personel: çağrıyı / hesap isteğini "tamam", siparişi "reddet" yapar.
create or replace function public.resolve_table_call(p_call_id uuid, p_reject boolean default false)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  c public.table_calls;
begin
  s := public.require_role('owner', 'cashier', 'waiter');
  select * into c from public.table_calls
   where id = p_call_id and business_id = s.business_id for update;
  if not found then
    raise exception 'İstek bulunamadı';
  end if;
  if c.status <> 'open' then
    return;
  end if;
  update public.table_calls
     set status = case when p_reject then 'rejected' else 'done' end,
         resolved_at = now(), resolved_by = s.id
   where id = c.id;
  if c.kind = 'order' then
    perform public.log_action(s, case when p_reject then 'reject_qr_order' else 'close_qr_order' end,
                              'table_call', c.id, '{}'::jsonb);
  end if;
end
$$;

-- Personel: QR siparişini onaylar → masanın adisyonuna eklenir.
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
  perform public.add_order_items(v_order, v_items);

  update public.table_calls
     set status = 'done', resolved_at = now(), resolved_by = s.id
   where id = c.id;
  perform public.log_action(s, 'accept_qr_order', 'table_call', c.id,
                            jsonb_build_object('order_id', v_order));
  return v_order;
end
$$;

revoke all on function public.qr_table(text, text) from public, anon, authenticated;
revoke all on function public.qr_call(text, text, text) from public;
revoke all on function public.qr_order(text, text, jsonb, text) from public;
grant execute on function public.qr_call(text, text, text) to anon, authenticated;
grant execute on function public.qr_order(text, text, jsonb, text) to anon, authenticated;

-- QR menü: açık/kapalı özellikleri de döndür.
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
    'business', jsonb_build_object('code', b.code, 'name', b.name, 'currency', coalesce(b.currency, 'TRY')),
    'table', v_table,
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

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.table_calls;
  end if;
end
$$;
