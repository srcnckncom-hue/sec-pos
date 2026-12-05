-- Yazdırma kuyruğu: yazıcıya doğrudan ulaşamayan cihaz (ör. garson telefonu,
-- yazıcı kasa bilgisayarına kurulu) fişi buraya bırakır; "otomatik
-- yazdırmaları yöneten" cihaz (Ayarlar > Yazıcılar) alıp yazdırır.
create table public.print_jobs (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  printer_id uuid not null references public.printers (id) on delete cascade,
  title text not null default 'Fiş' check (length(title) <= 120),
  -- Hazır ESC/POS baytları (base64).
  data_base64 text not null check (length(data_base64) <= 400000),
  status text not null default 'pending' check (status in ('pending', 'printing', 'done', 'failed')),
  error text,
  created_by uuid references public.staff (id) on delete set null,
  created_at timestamptz not null default now(),
  printed_at timestamptz
);
create index on public.print_jobs (business_id, status, created_at);

alter table public.print_jobs enable row level security;
create policy "aynı işletme okur" on public.print_jobs for select to authenticated
  using (business_id = public.app_business_id());
create policy "aynı işletme ekler" on public.print_jobs for insert to authenticated
  with check (
    business_id = public.app_business_id()
    and exists (select 1 from public.printers p where p.id = printer_id and p.business_id = business_id)
  );
create policy "aynı işletme günceller" on public.print_jobs for update to authenticated
  using (business_id = public.app_business_id())
  with check (business_id = public.app_business_id());

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.print_jobs;
  end if;
end
$$;
