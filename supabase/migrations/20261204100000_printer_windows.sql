-- Bilgisayara kurulu (Windows) yazıcı: address = Windows'taki yazıcı adı.
-- Yalnız o bilgisayardaki SEC POS programı bu yazıcıya yazdırabilir.
alter table public.printers drop constraint if exists printers_connection_check;
alter table public.printers
  add constraint printers_connection_check
  check (connection in ('network', 'bluetooth', 'usb', 'windows'));
alter table public.printers
  add column if not exists device_name text check (device_name is null or length(device_name) <= 120);
comment on column public.printers.device_name is 'Windows yazıcısının eklendiği bilgisayarın adı (bilgi amaçlı).';
