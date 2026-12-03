-- QR menü: giriş yapmamış müşteri (anon) yalnız bu fonksiyonla okur.
-- Adres: https://qr.scsoftware.com.tr/<işletme kodu>/<masa qr kodu>
--   - Masa kodu yoksa işletmenin genel menüsü (vitrin, paket servis).
--   - Masa kodu başka işletmeninse ya da yenilenmişse "masa bulunamadı".
-- Askıya alınan işletmenin menüsü açılmaz. Fiyat dışında iç veri (stok,
-- istasyon, personel) dönmez.

create or replace function public.public_menu(p_code text, p_table_token text default null)
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare
  b public.businesses;
  v_table jsonb := null;
begin
  select * into b from public.businesses
   where code = lower(trim(p_code)) and status in ('trial', 'active');
  if not found then
    raise exception 'İşletme bulunamadı' using errcode = 'P0002';
  end if;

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

revoke all on function public.public_menu(text, text) from public;
grant execute on function public.public_menu(text, text) to anon, authenticated;
