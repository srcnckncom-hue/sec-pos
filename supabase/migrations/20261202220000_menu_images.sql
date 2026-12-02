-- Alt kategoriler, kategori/ürün fotoğrafları, favori ürünler.

alter table public.menu_categories
  add column parent_id uuid references public.menu_categories (id),
  add column image_path text;
create index on public.menu_categories (parent_id);

alter table public.menu_categories
  add constraint menu_categories_not_own_parent check (parent_id is null or parent_id <> id);

alter table public.menu_items
  add column image_path text,
  add column is_favorite boolean not null default false;

-- Fotoğraflar: herkese açık okunur (QR menü de kullanacak); yalnız patron
-- kendi işletmesinin klasörüne (<business_id>/...) yükler/siler.
do $$
begin
  if not exists (select 1 from pg_namespace where nspname = 'storage') then
    return; -- yerel test ortamı
  end if;

  insert into storage.buckets (id, name, public)
  values ('menu-images', 'menu-images', true)
  on conflict (id) do update set public = true;

  execute $p$
    create policy "menu foto yükle" on storage.objects
      for insert to authenticated
      with check (
        bucket_id = 'menu-images'
        and (storage.foldername(name))[1] = public.app_business_id()::text
        and public.app_has_role('owner'))
  $p$;
  execute $p$
    create policy "menu foto güncelle" on storage.objects
      for update to authenticated
      using (
        bucket_id = 'menu-images'
        and (storage.foldername(name))[1] = public.app_business_id()::text
        and public.app_has_role('owner'))
  $p$;
  execute $p$
    create policy "menu foto sil" on storage.objects
      for delete to authenticated
      using (
        bucket_id = 'menu-images'
        and (storage.foldername(name))[1] = public.app_business_id()::text
        and public.app_has_role('owner'))
  $p$;
end
$$;
