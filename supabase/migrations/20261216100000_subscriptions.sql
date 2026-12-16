-- Abonelik: aylık / 3 aylık / 6 aylık / yıllık paketler. Ödeme online alınmaz;
-- SEC ADİSYON yönetim panelinden (admin-web) elle işlenir: ödeme kaydı girilir,
-- işletmenin bitiş tarihi (paid_until) uzar.
-- Bitiş + 3 gün (ek süre) geçince işletme personeli veriye erişemez (askıya
-- alınmış gibi); "my_subscription" yine çalışır, uygulama nedenini gösterir.
-- paid_until boş: süre sınırı yok (eski / ücretsiz işletmeler).

create table public.subscription_plans (
  code text primary key check (code in ('monthly', 'quarterly', 'semiannual', 'yearly')),
  name text not null,
  months int not null check (months between 1 and 36),
  price_kurus bigint not null default 0 check (price_kurus >= 0),
  active boolean not null default true,
  sort_order int not null default 0
);
alter table public.subscription_plans enable row level security;
create policy "paketleri herkes okur" on public.subscription_plans
  for select to authenticated using (true);

-- Fiyatlar yönetim panelinden girilir (TODO: gerçek fiyatlar).
insert into public.subscription_plans (code, name, months, sort_order) values
  ('monthly', 'Aylık', 1, 1),
  ('quarterly', '3 Aylık', 3, 2),
  ('semiannual', '6 Aylık', 6, 3),
  ('yearly', 'Yıllık', 12, 4);

alter table public.businesses
  add column plan_code text references public.subscription_plans (code),
  add column paid_until timestamptz,
  add column subscription_note text;

create table public.subscription_payments (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  plan_code text references public.subscription_plans (code),
  months int not null check (months between 0 and 36),
  amount_kurus bigint not null check (amount_kurus >= 0),
  method text not null default 'havale' check (method in ('havale', 'nakit', 'kart', 'diger')),
  period_start timestamptz not null,
  period_end timestamptz not null,
  note text,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index on public.subscription_payments (business_id, created_at desc);
alter table public.subscription_payments enable row level security;
-- Patron kendi ödemelerini görür (Aboneliğim); yazma yalnız fonksiyonlarla.
create policy "patron kendi abonelik ödemelerini görür" on public.subscription_payments
  for select to authenticated
  using (business_id = public.app_business_id() and public.app_has_role('owner'));

-- İşletme kullanılabilir mi (askıda değil, süresi + 3 gün dolmamış)?
create or replace function public.business_usable(p_status text, p_paid_until timestamptz)
returns boolean
language sql stable
as $$
  select p_status <> 'suspended'
     and (p_paid_until is null or p_paid_until + interval '3 days' > now())
$$;

create or replace function public.app_business_id()
returns uuid
language sql stable security definer set search_path = public
as $$
  select s.business_id
  from public.staff s
  join public.businesses b on b.id = s.business_id
  where s.user_id = auth.uid() and s.active and public.business_usable(b.status, b.paid_until)
$$;

create or replace function public.app_has_role(variadic p_roles public.staff_role[])
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1
    from public.staff s
    join public.businesses b on b.id = s.business_id
    where s.user_id = auth.uid() and s.active and public.business_usable(b.status, b.paid_until)
      and s.role = any (p_roles)
  )
$$;

create or replace function public.require_role(variadic p_roles public.staff_role[])
returns public.staff
language plpgsql stable security definer set search_path = public
as $$
declare
  s public.staff;
  b public.businesses;
begin
  select * into s from public.staff where user_id = auth.uid() and active;
  if not found then
    raise exception 'Oturum bulunamadı' using errcode = '42501';
  end if;
  select * into b from public.businesses where id = s.business_id;
  if b.status = 'suspended' then
    raise exception 'İşletme hesabı askıya alınmış' using errcode = '42501';
  end if;
  if not public.business_usable(b.status, b.paid_until) then
    raise exception 'Abonelik süresi doldu. Yenilemek için SEC ADİSYON ile görüşün.' using errcode = '42501';
  end if;
  if not (s.role = any (p_roles)) then
    raise exception 'Bu işlem için yetkiniz yok' using errcode = '42501';
  end if;
  return s;
end
$$;

-- Uygulama: giriş yapan personelin abonelik durumu (süresi dolmuş olsa da çalışır).
create or replace function public.my_subscription()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare
  s public.staff;
  b public.businesses;
  v_payments jsonb := '[]'::jsonb;
begin
  select * into s from public.staff where user_id = auth.uid() and active;
  if not found then
    return null;
  end if;
  select * into b from public.businesses where id = s.business_id;
  if s.role = 'owner' then
    select coalesce(jsonb_agg(jsonb_build_object(
             'plan', p.name, 'months', sp.months, 'amount_kurus', sp.amount_kurus,
             'method', sp.method, 'period_start', sp.period_start, 'period_end', sp.period_end,
             'created_at', sp.created_at) order by sp.created_at desc), '[]'::jsonb)
      into v_payments
      from public.subscription_payments sp
      left join public.subscription_plans p on p.code = sp.plan_code
     where sp.business_id = b.id;
  end if;
  return jsonb_build_object(
    'business_name', b.name,
    'status', b.status,
    'plan_code', b.plan_code,
    'plan_name', (select name from public.subscription_plans where code = b.plan_code),
    'paid_until', b.paid_until,
    'grace_until', b.paid_until + interval '3 days',
    'usable', public.business_usable(b.status, b.paid_until),
    'days_left', case when b.paid_until is null then null
                      else floor(extract(epoch from (b.paid_until - now())) / 86400)::int end,
    'payments', v_payments
  );
end
$$;
grant execute on function public.my_subscription() to authenticated;

-- ---------------------------------------------------------------- yönetim

create or replace function public.require_platform_admin()
returns void
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public.is_platform_admin() then
    raise exception 'Yetkiniz yok' using errcode = '42501';
  end if;
end
$$;

-- Yönetim paneli: işletmeler + abonelik + patronlar + son ödeme.
create or replace function public.admin_business_list()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
begin
  perform public.require_platform_admin();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', b.id, 'code', b.code, 'name', b.name, 'status', b.status,
      'created_at', b.created_at, 'plan_code', b.plan_code, 'paid_until', b.paid_until,
      'note', b.subscription_note,
      'usable', public.business_usable(b.status, b.paid_until),
      'days_left', case when b.paid_until is null then null
                        else floor(extract(epoch from (b.paid_until - now())) / 86400)::int end,
      'owners', coalesce((
        select jsonb_agg(jsonb_build_object('username', st.username, 'full_name', st.full_name))
          from public.staff st where st.business_id = b.id and st.role = 'owner' and st.active), '[]'::jsonb),
      'staff_count', (select count(*) from public.staff st where st.business_id = b.id and st.active),
      'total_paid_kurus', coalesce((select sum(amount_kurus) from public.subscription_payments sp
                                     where sp.business_id = b.id), 0)
    ) order by b.created_at desc)
    from public.businesses b), '[]'::jsonb);
end
$$;
grant execute on function public.admin_business_list() to authenticated;

create or replace function public.admin_payments(p_business_id uuid default null, p_limit int default 200)
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
begin
  perform public.require_platform_admin();
  return coalesce((
    select jsonb_agg(x order by x->>'created_at' desc) from (
      select jsonb_build_object(
        'id', sp.id, 'business_id', sp.business_id, 'business_name', b.name,
        'plan_code', sp.plan_code, 'months', sp.months, 'amount_kurus', sp.amount_kurus,
        'method', sp.method, 'period_start', sp.period_start, 'period_end', sp.period_end,
        'note', sp.note, 'created_at', sp.created_at) as x
      from public.subscription_payments sp
      join public.businesses b on b.id = sp.business_id
      where p_business_id is null or sp.business_id = p_business_id
      order by sp.created_at desc
      limit greatest(1, least(coalesce(p_limit, 200), 1000))
    ) t), '[]'::jsonb);
end
$$;
grant execute on function public.admin_payments(uuid, int) to authenticated;

-- Ödeme kaydı + süre uzatma. Süre, bitiş tarihi geçmediyse bitişten, geçtiyse
-- bugünden başlar. İşletme askıda değilse "active" yapılır.
create or replace function public.admin_add_subscription(
  p_business_id uuid, p_plan_code text, p_amount_kurus bigint,
  p_method text default 'havale', p_note text default null, p_start timestamptz default null)
returns timestamptz
language plpgsql security definer set search_path = public
as $$
declare
  b public.businesses;
  p public.subscription_plans;
  v_start timestamptz;
  v_end timestamptz;
begin
  perform public.require_platform_admin();
  select * into b from public.businesses where id = p_business_id for update;
  if not found then
    raise exception 'İşletme bulunamadı';
  end if;
  select * into p from public.subscription_plans where code = p_plan_code;
  if not found then
    raise exception 'Paket bulunamadı';
  end if;
  if p_amount_kurus is null or p_amount_kurus < 0 or p_amount_kurus > 100000000 then
    raise exception 'Tutar hatalı';
  end if;
  v_start := coalesce(p_start, greatest(coalesce(b.paid_until, now()), now()));
  v_end := v_start + make_interval(months => p.months);

  insert into public.subscription_payments
    (business_id, plan_code, months, amount_kurus, method, period_start, period_end, note)
  values (b.id, p.code, p.months, p_amount_kurus, coalesce(nullif(p_method, ''), 'havale'), v_start, v_end,
          nullif(trim(coalesce(p_note, '')), ''));

  update public.businesses
     set paid_until = greatest(v_end, coalesce(paid_until, v_end)),
         plan_code = p.code,
         status = case when status = 'suspended' then status else 'active' end
   where id = b.id;
  return (select paid_until from public.businesses where id = b.id);
end
$$;
grant execute on function public.admin_add_subscription(uuid, text, bigint, text, text, timestamptz) to authenticated;

-- Bitiş tarihini elle ayarla (deneme süresi, hediye gün, düzeltme). Null: sınırsız.
create or replace function public.admin_set_paid_until(p_business_id uuid, p_paid_until timestamptz,
                                                       p_note text default null)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform public.require_platform_admin();
  update public.businesses
     set paid_until = p_paid_until,
         subscription_note = coalesce(nullif(trim(coalesce(p_note, '')), ''), subscription_note)
   where id = p_business_id;
  if not found then
    raise exception 'İşletme bulunamadı';
  end if;
end
$$;
grant execute on function public.admin_set_paid_until(uuid, timestamptz, text) to authenticated;

-- Yanlış girilen ödeme kaydını siler (bitiş tarihi kendiliğinden değişmez).
create or replace function public.admin_delete_payment(p_payment_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform public.require_platform_admin();
  delete from public.subscription_payments where id = p_payment_id;
  if not found then
    raise exception 'Ödeme kaydı bulunamadı';
  end if;
end
$$;
grant execute on function public.admin_delete_payment(uuid) to authenticated;

create or replace function public.admin_update_plan(p_code text, p_price_kurus bigint, p_active boolean default true)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform public.require_platform_admin();
  if p_price_kurus is null or p_price_kurus < 0 or p_price_kurus > 100000000 then
    raise exception 'Fiyat hatalı';
  end if;
  update public.subscription_plans
     set price_kurus = p_price_kurus, active = coalesce(p_active, true)
   where code = p_code;
  if not found then
    raise exception 'Paket bulunamadı';
  end if;
end
$$;
grant execute on function public.admin_update_plan(text, bigint, boolean) to authenticated;

create or replace function public.admin_set_status(p_business_id uuid, p_status text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform public.require_platform_admin();
  if p_status not in ('trial', 'active', 'suspended') then
    raise exception 'Durum hatalı';
  end if;
  update public.businesses set status = p_status where id = p_business_id;
  if not found then
    raise exception 'İşletme bulunamadı';
  end if;
end
$$;
grant execute on function public.admin_set_status(uuid, text) to authenticated;
