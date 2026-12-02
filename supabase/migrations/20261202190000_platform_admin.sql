-- Platform yöneticisi (SEC POS'u satan taraf) ve işletme askıya alma.
-- İşletmeler artık uygulamadan kayıt olmaz; admin panelinden eklenir.

create table public.platform_admins (
  user_id uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.platform_admins enable row level security;
create policy "kendini görür" on public.platform_admins
  for select to authenticated using (user_id = auth.uid());

alter table public.businesses
  add constraint businesses_status_check
  check (status in ('trial', 'active', 'suspended'));

create or replace function public.is_platform_admin()
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.platform_admins where user_id = auth.uid())
$$;

-- Askıdaki işletmenin personeli hiçbir veriye erişemez.
create or replace function public.app_business_id()
returns uuid
language sql stable security definer set search_path = public
as $$
  select s.business_id
  from public.staff s
  join public.businesses b on b.id = s.business_id
  where s.user_id = auth.uid() and s.active and b.status <> 'suspended'
$$;

create or replace function public.app_has_role(variadic p_roles public.staff_role[])
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1
    from public.staff s
    join public.businesses b on b.id = s.business_id
    where s.user_id = auth.uid() and s.active and b.status <> 'suspended'
      and s.role = any (p_roles)
  )
$$;

create or replace function public.require_role(variadic p_roles public.staff_role[])
returns public.staff
language plpgsql stable security definer set search_path = public
as $$
declare
  s public.staff;
  v_status text;
begin
  select * into s from public.staff where user_id = auth.uid() and active;
  if not found then
    raise exception 'Oturum bulunamadı' using errcode = '42501';
  end if;
  select status into v_status from public.businesses where id = s.business_id;
  if v_status = 'suspended' then
    raise exception 'İşletme hesabı askıya alınmış' using errcode = '42501';
  end if;
  if not (s.role = any (p_roles)) then
    raise exception 'Bu işlem için yetkiniz yok' using errcode = '42501';
  end if;
  return s;
end
$$;
