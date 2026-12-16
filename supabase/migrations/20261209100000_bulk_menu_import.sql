-- Toplu ürün yükleme (admin paneli): kategori, ürün adı, fiyat, resim.
-- Kategori yoksa oluşturulur ("Ana > Alt" alt kategori açar). Aynı kategoride
-- aynı adlı ürün varsa fiyatı (ve resim verildiyse resmi) güncellenir.
-- Resim: depo yolu (<business_id>/...) ya da http(s) adresi.

create or replace function public.import_menu_items(p_business_id uuid, p_rows jsonb)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  r record;
  v_parts text[];
  v_main text;
  v_sub text;
  v_cat uuid;
  v_parent uuid;
  v_item uuid;
  v_name text;
  v_image text;
  v_sort int;
  v_cats int := 0;
  v_new int := 0;
  v_upd int := 0;
begin
  if not public.is_platform_admin() then
    if p_business_id is distinct from public.app_business_id() or not public.app_has_role('owner') then
      raise exception 'Yetkiniz yok' using errcode = '42501';
    end if;
  end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then
    raise exception 'İşletme bulunamadı';
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'Yüklenecek satır yok';
  end if;
  if jsonb_array_length(p_rows) > 2000 then
    raise exception 'Bir seferde en çok 2000 ürün yüklenebilir';
  end if;

  for r in select * from jsonb_to_recordset(p_rows)
             as x(category text, name text, price_kurus bigint, image text)
  loop
    v_name := trim(coalesce(r.name, ''));
    if v_name = '' or length(v_name) > 120 then
      raise exception 'Ürün adı hatalı: %', coalesce(r.name, '(boş)');
    end if;
    if r.price_kurus is null or r.price_kurus < 0 or r.price_kurus > 100000000 then
      raise exception '% için fiyat hatalı', v_name;
    end if;
    v_parts := string_to_array(coalesce(r.category, ''), '>');
    v_main := trim(coalesce(v_parts[1], ''));
    v_sub := nullif(trim(coalesce(v_parts[2], '')), '');
    if v_main = '' then
      raise exception '% için kategori boş', v_name;
    end if;
    v_image := nullif(trim(coalesce(r.image, '')), '');
    if v_image is not null and v_image !~* '^https?://'
       and split_part(v_image, '/', 1) <> p_business_id::text then
      raise exception '% için resim yolu hatalı', v_name;
    end if;

    -- Ana kategori
    select id into v_parent from public.menu_categories
     where business_id = p_business_id and active and parent_id is null
       and lower(name) = lower(v_main)
     order by created_at limit 1;
    if v_parent is null then
      select coalesce(max(sort_order), -1) + 1 into v_sort
        from public.menu_categories where business_id = p_business_id;
      insert into public.menu_categories (business_id, name, sort_order)
      values (p_business_id, v_main, v_sort) returning id into v_parent;
      v_cats := v_cats + 1;
    end if;
    v_cat := v_parent;

    -- Alt kategori (istasyon ana kategoriden)
    if v_sub is not null then
      select id into v_cat from public.menu_categories
       where business_id = p_business_id and active and parent_id = v_parent
         and lower(name) = lower(v_sub)
       order by created_at limit 1;
      if v_cat is null then
        select coalesce(max(sort_order), -1) + 1 into v_sort
          from public.menu_categories where business_id = p_business_id and parent_id = v_parent;
        insert into public.menu_categories (business_id, name, sort_order, parent_id, station)
        select p_business_id, v_sub, v_sort, v_parent, station
          from public.menu_categories where id = v_parent
        returning id into v_cat;
        v_cats := v_cats + 1;
      end if;
    end if;

    -- Ürün
    select id into v_item from public.menu_items
     where business_id = p_business_id and active and category_id = v_cat
       and lower(name) = lower(v_name)
     order by created_at limit 1;
    if v_item is null then
      select coalesce(max(sort_order), -1) + 1 into v_sort
        from public.menu_items where category_id = v_cat;
      insert into public.menu_items (business_id, category_id, name, price_kurus, image_path, sort_order)
      values (p_business_id, v_cat, v_name, r.price_kurus, v_image, v_sort);
      v_new := v_new + 1;
    else
      update public.menu_items
         set price_kurus = r.price_kurus,
             image_path = coalesce(v_image, image_path)
       where id = v_item;
      v_upd := v_upd + 1;
    end if;
    v_item := null;
    v_parent := null;
  end loop;

  return jsonb_build_object('categories_created', v_cats, 'items_created', v_new, 'items_updated', v_upd);
end
$$;
grant execute on function public.import_menu_items(uuid, jsonb) to authenticated;

-- Admin, işletmelerin klasörüne toplu yüklemede resim koyabilsin.
do $$
begin
  if not exists (select 1 from pg_namespace where nspname = 'storage') then
    return; -- yerel test ortamı
  end if;

  execute 'drop policy if exists "admin menu foto yükle" on storage.objects';
  execute $p$
    create policy "admin menu foto yükle" on storage.objects
      for insert to authenticated
      with check (bucket_id = 'menu-images' and public.is_platform_admin())
  $p$;
  execute 'drop policy if exists "admin menu foto oku" on storage.objects';
  execute $p$
    create policy "admin menu foto oku" on storage.objects
      for select to authenticated
      using (bucket_id = 'menu-images' and public.is_platform_admin())
  $p$;
end
$$;
