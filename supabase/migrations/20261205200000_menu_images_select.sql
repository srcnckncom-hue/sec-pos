-- Fotoğraf yükleme düzeltmesi: Supabase Storage, yükleme sırasında dosyayı
-- okuyabilmeyi de (SELECT) ister; okuma kuralı olmadığı için yükleme
-- "new row violates row-level security policy" (403) hatası veriyordu.
-- Personel kendi işletmesinin klasöründeki dosyaları okuyabilir. (Herkese
-- açık resim adresleri bu kuraldan bağımsız çalışmaya devam eder.)
do $$
begin
  if not exists (select 1 from pg_namespace where nspname = 'storage') then
    return; -- yerel test ortamı
  end if;

  execute 'drop policy if exists "menu foto oku" on storage.objects';
  execute $p$
    create policy "menu foto oku" on storage.objects
      for select to authenticated
      using (
        bucket_id = 'menu-images'
        and (storage.foldername(name))[1] = public.app_business_id()::text)
  $p$;
end
$$;
