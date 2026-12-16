-- Yerel senaryo testi. Hata olursa ON_ERROR_STOP ile durur.
\set ON_ERROR_STOP on

-- İki işletme, her birinde personel.
insert into auth.users (id) values
  ('00000000-0000-0000-0000-00000000000a'),  -- A patron
  ('00000000-0000-0000-0000-00000000000b'),  -- A garson
  ('00000000-0000-0000-0000-00000000000c');  -- B patron

select public.bootstrap_business('liman-cafe', 'Liman Cafe',
  '00000000-0000-0000-0000-00000000000a', 'ahmet', 'Ahmet Yılmaz') as biz_a \gset
select public.bootstrap_business('koy-rest', 'Koy Restoran',
  '00000000-0000-0000-0000-00000000000c', 'mehmet', 'Mehmet Kaya') as biz_b \gset
insert into public.staff (business_id, user_id, username, full_name, role)
values (:'biz_a', '00000000-0000-0000-0000-00000000000b', 'ali', 'Ali Garson', 'waiter');

-- ---- A patron olarak ----
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';

select count(*) = 1 as sadece_kendi_isletmesi from public.businesses \gset
\if :sadece_kendi_isletmesi
\else
  \echo 'HATA: işletme izolasyonu'
  select 1/0 as test_basarisiz;
\endif

insert into public.areas (business_id, name, sort_order) values (:'biz_a', 'Salon', 1)
  returning id as area_salon \gset
insert into public.areas (business_id, name, sort_order) values (:'biz_a', 'Bahçe', 2)
  returning id as area_bahce \gset
insert into public.tables (business_id, area_id, name, sort_order)
  values (:'biz_a', :'area_salon', 'Masa 1', 1) returning id as t1 \gset
insert into public.tables (business_id, area_id, name, sort_order)
  values (:'biz_a', :'area_bahce', 'Bahçe 1', 1) returning id as t2 \gset
insert into public.menu_categories (business_id, name, station)
  values (:'biz_a', 'İçecekler', 'bar') returning id as cat_icecek \gset
insert into public.menu_items (business_id, category_id, name, price_kurus)
  values (:'biz_a', :'cat_icecek', 'Çay', 2500) returning id as cay \gset
insert into public.menu_items (business_id, category_id, name, price_kurus)
  values (:'biz_a', :'cat_icecek', 'Kola', 6000) returning id as kola \gset

-- B işletmesine yazmayı dene: reddedilmeli.
select set_config('test.biz_b', :'biz_b', false);
do $$
begin
  insert into public.areas (business_id, name)
  values (current_setting('test.biz_b')::uuid, 'Sızma');
  raise exception 'HATA: başka işletmeye yazılabildi';
exception when insufficient_privilege or others then
  if sqlerrm like 'HATA:%' then raise; end if;
end $$;

-- ---- Garson: sipariş ----
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';

-- Garson menü ekleyememeli.
do $$
begin
  insert into public.areas (business_id, name) values (public.app_business_id(), 'X');
  raise exception 'HATA: garson bölüm ekledi';
exception when others then
  if sqlerrm like 'HATA:%' then raise; end if;
end $$;

select public.open_order(:'t1') as o1 \gset
select public.open_order(:'t1') = :'o1' as ayni_adisyon \gset
\if :ayni_adisyon
\else
  \echo 'HATA: open_order ikinci adisyon açtı'
  select 1/0 as test_basarisiz;
\endif

select public.add_order_items(:'o1', jsonb_build_array(
  jsonb_build_object('menu_item_id', :'cay', 'quantity', 4),
  jsonb_build_object('menu_item_id', :'kola', 'quantity', 2, 'note', 'buzsuz')));

select total_kurus, remaining_kurus, item_count from public.order_summaries where id = :'o1';

-- Garson ödeme alamamalı.
do $$
begin
  perform public.add_payment(
    (select id from public.orders where status = 'open' limit 1),
    (select id from public.payment_methods where kind = 'cash'), 100);
  raise exception 'HATA: garson ödeme aldı';
exception when others then
  if sqlerrm like 'HATA:%' then raise; end if;
end $$;

select public.set_order_note(:'o1', 'Pencere kenarı');

-- Adisyon ayır: 2 çay yeni adisyona.
select id as cay_item from public.order_items where order_id = :'o1' and name = 'Çay' \gset
select public.split_order(:'o1', jsonb_build_array(
  jsonb_build_object('order_item_id', :'cay_item', 'quantity', 2))) as o2 \gset
select label, total_kurus from public.order_summaries where table_id = :'t1' and status = 'open' order by label;

-- ---- Patron: ödemeler ----
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select id as nakit from public.payment_methods where kind = 'cash' \gset
select id as kart from public.payment_methods where kind = 'card' \gset
select id as cari from public.payment_methods where kind = 'account' \gset

-- Kalem seçerek: 1 kola kartla.
select id as kola_item from public.order_items where order_id = :'o1' and name = 'Kola' \gset
select public.add_payment(:'o1', :'kart', null, 500, null,
  jsonb_build_array(jsonb_build_object('order_item_id', :'kola_item', 'quantity', 1))) as p1;

-- Fazla ödeme reddedilmeli.
do $$
begin
  perform public.add_payment(
    (select id from public.orders where label = 'A' and status = 'open'),
    (select id from public.payment_methods where kind = 'cash'), 99999999);
  raise exception 'HATA: fazla ödeme kabul edildi';
exception when others then
  if sqlerrm like 'HATA:%' then raise; end if;
end $$;

-- Kalanı nakit: adisyon kapanmalı.
select public.add_payment(:'o1', :'nakit', public.order_remaining_kurus(:'o1')) as p2;
select status = 'closed' as kapandi from public.orders where id = :'o1' \gset
\if :kapandi
\else
  \echo 'HATA: adisyon kapanmadı'
  select 1/0 as test_basarisiz;
\endif

-- B adisyonunu cariye aktar.
insert into public.customer_accounts (business_id, name) values (:'biz_a', 'Belediye')
  returning id as hesap \gset
select public.add_payment(:'o2', :'cari', public.order_remaining_kurus(:'o2'), 0, :'hesap');
select balance_kurus from public.account_balances where id = :'hesap';
select public.record_account_payment(:'hesap', 2000, 'Kısmi tahsilat');
select balance_kurus = 3000 as bakiye_dogru from public.account_balances where id = :'hesap' \gset
\if :bakiye_dogru
\else
  \echo 'HATA: cari bakiye'
  select 1/0 as test_basarisiz;
\endif

-- Taşıma + birleştirme.
select public.open_order(:'t1') as o3 \gset
select public.add_order_items(:'o3', jsonb_build_array(
  jsonb_build_object('menu_item_id', :'cay', 'quantity', 3)));
select public.open_order(:'t2') as o4 \gset
select public.add_order_items(:'o4', jsonb_build_array(
  jsonb_build_object('menu_item_id', :'kola', 'quantity', 1)));
select public.move_order(:'o3', :'t2') = :'o4' as birlesti \gset
\if :birlesti
\else
  \echo 'HATA: birleştirme'
  select 1/0 as test_basarisiz;
\endif
select total_kurus = 13500 as toplam_dogru from public.order_summaries where id = :'o4' \gset
\if :toplam_dogru
\else
  \echo 'HATA: birleşik toplam'
  select 1/0 as test_basarisiz;
\endif

-- İptal (kısmi) + ikram + indirim.
select id as cay3 from public.order_items where order_id = :'o4' and name = 'Çay' \gset
select public.cancel_order_item(:'cay3', 1, 'Yanlış sipariş');
select public.set_item_complimentary(:'cay3', true);
select id as kola4 from public.order_items where order_id = :'o4' and name = 'Kola' \gset
select public.set_item_discount(:'kola4', 1000);
select total_kurus = 5000 as son_toplam from public.order_summaries where id = :'o4' \gset
\if :son_toplam
\else
  \echo 'HATA: iptal/ikram/indirim toplamı'
  select 1/0 as test_basarisiz;
\endif

-- B işletmesinin patronu A'nın verisini görmemeli.
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select count(*) = 0 as izole from public.orders \gset
\if :izole
\else
  \echo 'HATA: B, A siparişlerini görüyor'
  select 1/0 as test_basarisiz;
\endif
select count(*) = 3 as b_odeme_yontemleri from public.payment_methods \gset
\if :b_odeme_yontemleri
\else
  \echo 'HATA: B ödeme yöntemleri'
  select 1/0 as test_basarisiz;
\endif

-- Anonim kullanıcı bootstrap çağıramamalı.
reset role;
set role anon;
do $$
begin
  perform public.bootstrap_business('x-x-x', 'X', null, 'x1', 'X');
  raise exception 'HATA: anon bootstrap çağırdı';
exception when insufficient_privilege then null;
end $$;
reset role;

-- Askıya alma: A işletmesi askıdayken hiçbir veri görünmez, RPC çalışmaz.
reset role;
update public.businesses set status = 'suspended' where code = 'liman-cafe';
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select count(*) = 0 as askida_gizli from public.orders \gset
\if :askida_gizli
\else
  \echo 'HATA: askıdaki işletme veri görüyor'
  select 1/0 as test_basarisiz;
\endif
do $$
begin
  perform public.open_order((select id from public.tables limit 1));
  raise exception 'HATA: askıdaki işletme RPC çalıştırdı';
exception when others then
  if sqlerrm like 'HATA:%' then raise; end if;
end $$;
select public.is_platform_admin() = false as admin_degil \gset
\if :admin_degil
\else
  \echo 'HATA: platform admin kontrolü'
  select 1/0 as test_basarisiz;
\endif
reset role;
update public.businesses set status = 'active' where code = 'liman-cafe';
insert into public.platform_admins (user_id) values ('00000000-0000-0000-0000-00000000000a');
set role authenticated;
select public.is_platform_admin() as admin_oldu \gset
\if :admin_oldu
\else
  \echo 'HATA: platform admin eklenemedi'
  select 1/0 as test_basarisiz;
\endif
reset role;

-- Rapor: A patronu, geniş aralık.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.business_report(now() - interval '1 day', now() + interval '1 day') as rapor \gset
select (:'rapor'::jsonb ->> 'payments_total')::bigint = 22000
   and (:'rapor'::jsonb ->> 'sales_total')::bigint = 22000
   and (:'rapor'::jsonb ->> 'closed_orders')::int = 2
   and (:'rapor'::jsonb ->> 'tips_total')::bigint = 500
   and jsonb_array_length(:'rapor'::jsonb -> 'payment_methods') = 3
   and (:'rapor'::jsonb ->> 'cancelled_count')::int = 1
   as rapor_dogru \gset
\if :rapor_dogru
\else
  \echo 'HATA: rapor toplamları'
  \echo :rapor
  select 1/0 as test_basarisiz;
\endif
-- Garson rapor göremez.
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
do $$
begin
  perform public.business_report(now() - interval '1 day', now());
  raise exception 'HATA: garson rapor gördü';
exception when others then
  if sqlerrm like 'HATA:%' then raise; end if;
end $$;
reset role;

-- Sıralama: patron ödeme yöntemlerini ters çevirir; garson sıralayamaz.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.set_sort_order('payment_methods',
  array(select id from public.payment_methods order by sort_order desc));
select (select name from public.payment_methods order by sort_order limit 1) = 'Cari' as sira_dogru \gset
\if :sira_dogru
\else
  \echo 'HATA: sıralama'
  select 1/0 as test_basarisiz;
\endif
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
do $$
begin
  perform public.set_sort_order('areas', array[]::uuid[]);
  raise exception 'HATA: garson sıraladı';
exception when others then
  if sqlerrm like 'HATA:%' then raise; end if;
end $$;
do $$
begin
  perform public.set_sort_order('staff', array[]::uuid[]);
  raise exception 'HATA: izinsiz tablo';
exception when others then
  if sqlerrm like 'HATA:%' then raise; end if;
end $$;
reset role;

-- Yazıcı + kategori ataması + ayarlar: patron yazar, garson yazamaz, B göremez.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into public.printers (business_id, name, address) values (:'biz_a', 'Mutfak', '192.168.1.50')
  returning id as yazici \gset
insert into public.category_printers (category_id, printer_id, business_id)
  values (:'cat_icecek', :'yazici', :'biz_a');
insert into public.business_settings (business_id, close_receipt_printer_id, hide_prices)
  values (:'biz_a', :'yazici', true);
update public.businesses set closing_time = '02:00', contact_name = 'Ahmet' where id = :'biz_a';
select public.business_report(now() - interval '1 day', now() + interval '1 day') is not null as rapor_calisti \gset
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
do $$
begin
  insert into public.printers (business_id, name) values (public.app_business_id(), 'X');
  raise exception 'HATA: garson yazıcı ekledi';
exception when others then
  if sqlerrm like 'HATA:%' then raise; end if;
end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select count(*) = 0 as yazici_izole from public.printers \gset
\if :yazici_izole
\else
  \echo 'HATA: B, A yazıcısını görüyor'
  select 1/0 as test_basarisiz;
\endif
reset role;

-- Masa QR kodu: her masada farklı; yalnız patron yeniler.
select count(distinct qr_token) = count(*) and min(length(qr_token)) = 16 as qr_benzersiz from public.tables \gset
\if :qr_benzersiz
\else
  \echo 'HATA: QR kodları'
  select 1/0 as test_basarisiz;
\endif
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into public.areas (business_id, name) values (:'biz_b', 'Teras') returning id as b_area \gset
insert into public.tables (business_id, area_id, name) values (:'biz_b', :'b_area', 'T1') returning id as b_t1, qr_token as eski_qr \gset
select public.regenerate_table_qr(:'b_t1') <> :'eski_qr' as qr_yenilendi \gset
\if :qr_yenilendi
\else
  \echo 'HATA: QR yenilenmedi'
  select 1/0 as test_basarisiz;
\endif
reset role;

-- QR menü (anon): doğru işletme + masa açılır; başka işletmenin masa kodu,
-- eski (yenilenmiş) kod ve askıdaki işletme açılmaz.
select code as b_code from public.businesses where id = :'biz_b' \gset
select qr_token as yeni_qr from public.tables where id = :'b_t1' \gset
select code as a_code from public.businesses where id <> :'biz_b' and code <> 'secpos-yonetim' order by created_at limit 1 \gset
set role anon;
select (public.public_menu(:'b_code', :'yeni_qr') -> 'table' ->> 'name') = 'T1' as qr_menu_ok \gset
select public.public_menu(:'b_code') -> 'table' = 'null'::jsonb as qr_genel_ok \gset
\if :qr_menu_ok
\else
  \echo 'HATA: QR menü açılmadı'
  select 1/0 as test_basarisiz;
\endif
\if :qr_genel_ok
\else
  \echo 'HATA: genel menü'
  select 1/0 as test_basarisiz;
\endif
set x.a_code = :'a_code';
set x.b_code = :'b_code';
set x.yeni_qr = :'yeni_qr';
set x.eski_qr = :'eski_qr';
do $t$
declare ok boolean;
begin
  begin perform public.public_menu(current_setting('x.a_code'), current_setting('x.yeni_qr')); ok := false;
  exception when no_data_found then ok := true; end;
  if not ok then raise exception 'HATA: başka işletmenin masası açıldı'; end if;
  begin perform public.public_menu(current_setting('x.b_code'), current_setting('x.eski_qr')); ok := false;
  exception when no_data_found then ok := true; end;
  if not ok then raise exception 'HATA: eski QR açıldı'; end if;
end
$t$;
select count(*) = 0 as anon_tablo_yok from public.menu_items \gset
reset role;

-- QR garson çağırma ve sipariş: ayar kapalıyken çalışmaz; açılınca çağrı tekrar
-- açılmaz; sipariş onaylanınca masanın adisyonuna eklenir; başka işletme göremez.
set role anon;
do $t$
declare ok boolean;
begin
  begin perform public.qr_call(current_setting('x.b_code'), current_setting('x.yeni_qr'), 'waiter'); ok := false;
  exception when insufficient_privilege then ok := true; end;
  if not ok then raise exception 'HATA: kapalı ayarla garson çağrıldı'; end if;
end
$t$;
reset role;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into public.business_settings (business_id, qr_ordering_enabled, qr_waiter_call_enabled)
values (:'biz_b', true, true)
on conflict (business_id) do update set qr_ordering_enabled = true, qr_waiter_call_enabled = true;
insert into public.menu_categories (business_id, name) values (:'biz_b', 'İçecek') returning id as b_cat \gset
insert into public.menu_items (business_id, category_id, name, price_kurus) values (:'biz_b', :'b_cat', 'Çay', 2500) returning id as b_cay \gset
reset role;
set role anon;
select public.qr_call(:'b_code', :'yeni_qr', 'waiter') as cagri1 \gset
select public.qr_call(:'b_code', :'yeni_qr', 'waiter') = :'cagri1' as cagri_tek \gset
select (public.public_menu(:'b_code', :'yeni_qr') -> 'features' ->> 'ordering')::boolean as siparis_acik \gset
select public.qr_order(:'b_code', :'yeni_qr', jsonb_build_array(jsonb_build_object('menu_item_id', :'b_cay', 'quantity', 3)), 'Şekersiz') as qr_sip \gset
reset role;
\if :cagri_tek
\else
  \echo 'HATA: aynı çağrı iki kez açıldı'
  select 1/0 as test_basarisiz;
\endif
\if :siparis_acik
\else
  \echo 'HATA: menü sipariş özelliğini göstermiyor'
  select 1/0 as test_basarisiz;
\endif
select total_kurus = 7500 as qr_toplam from public.table_calls where id = :'qr_sip' \gset
\if :qr_toplam
\else
  \echo 'HATA: QR sipariş tutarı'
  select 1/0 as test_basarisiz;
\endif
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select count(*) = 0 as qr_izole from public.table_calls \gset
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.accept_qr_order(:'qr_sip') as qr_order_id \gset
select public.resolve_table_call(:'cagri1');
select count(*) = 1 and sum(quantity) = 3 as qr_eklendi from public.order_items where order_id = :'qr_order_id' \gset
select count(*) = 0 as qr_acik_yok from public.table_calls where status = 'open' \gset
reset role;
\if :qr_izole
\else
  \echo 'HATA: başka işletmenin çağrıları görünüyor'
  select 1/0 as test_basarisiz;
\endif
\if :qr_eklendi
\else
  \echo 'HATA: QR sipariş adisyona eklenmedi'
  select 1/0 as test_basarisiz;
\endif
\if :qr_acik_yok
\else
  \echo 'HATA: istekler kapanmadı'
  select 1/0 as test_basarisiz;
\endif

-- QR kaynağı, stok (eksiye düşer, iptalde geri gelir), QR bilgileri.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select bool_and(source = 'qr') as qr_kaynak from public.order_items where order_id = :'qr_order_id' \gset
select qr_item_count = 3 as qr_ozet from public.order_summaries where id = :'qr_order_id' \gset
update public.menu_items set track_stock = true, stock_qty = 2 where id = :'b_cay';
select public.add_order_items(:'qr_order_id', jsonb_build_array(jsonb_build_object('menu_item_id', :'b_cay', 'quantity', 5)));
select stock_qty = -3 as stok_eksi from public.menu_items where id = :'b_cay' \gset
select id as stok_kalem from public.order_items where order_id = :'qr_order_id' and quantity = 5 and source = 'staff' \gset
select public.cancel_order_item(:'stok_kalem', 2, 'test');
select stock_qty = -1 as stok_iptal from public.menu_items where id = :'b_cay' \gset
update public.business_settings set qr_wifi_name = 'Liman', qr_wifi_password = '12345678' where business_id = :'biz_b';
reset role;
set role anon;
select public.public_menu(:'b_code', :'yeni_qr') -> 'info' ->> 'wifi_password' = '12345678' as qr_bilgi \gset
reset role;
\if :qr_kaynak
\else
  \echo 'HATA: QR kalemi işaretlenmedi'
  select 1/0 as test_basarisiz;
\endif
\if :qr_ozet
\else
  \echo 'HATA: masa özetinde QR adedi'
  select 1/0 as test_basarisiz;
\endif
\if :stok_eksi
\else
  \echo 'HATA: stok eksiye düşmedi'
  select 1/0 as test_basarisiz;
\endif
\if :stok_iptal
\else
  \echo 'HATA: iptalde stok geri gelmedi'
  select 1/0 as test_basarisiz;
\endif
\if :qr_bilgi
\else
  \echo 'HATA: QR bilgileri'
  select 1/0 as test_basarisiz;
\endif

-- Ekstra ücret birim fiyata eklenir.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.add_order_items(:'qr_order_id', jsonb_build_array(jsonb_build_object('menu_item_id', :'b_cay', 'quantity', 2, 'extra_kurus', 500)));
select unit_price_kurus = 3000 and extra_kurus = 500 as ekstra_ok from public.order_items
 where order_id = :'qr_order_id' and extra_kurus = 500 \gset
reset role;
\if :ekstra_ok
\else
  \echo 'HATA: ekstra ücret'
  select 1/0 as test_basarisiz;
\endif

set role anon;
select jsonb_array_length(public.public_menu(:'b_code', :'yeni_qr') -> 'popular') >= 1 as populer_ok \gset
reset role;
\if :populer_ok
\else
  \echo 'HATA: popüler ürünler'
  select 1/0 as test_basarisiz;
\endif

-- Kalem düzeltme: adet artır / azalt (azalış iptal olur), fiyat değiştir;
-- sepette özel fiyat; şirket adını patron değiştiremez, admin değiştirir.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select id as duz_kalem from public.order_items where order_id = :'qr_order_id' and extra_kurus = 500 \gset
select public.update_order_item(:'duz_kalem', 4, 4000);
select quantity = 4 and unit_price_kurus = 4000 as duz1 from public.order_items where id = :'duz_kalem' \gset
select public.update_order_item(:'duz_kalem', 3);
select quantity = 3 as duz2 from public.order_items where id = :'duz_kalem' \gset
select count(*) = 1 as duz_iptal from public.order_items where order_id = :'qr_order_id' and status = 'cancelled' and cancel_reason = 'Adet düzeltildi' \gset
select public.add_order_items(:'qr_order_id', jsonb_build_array(jsonb_build_object('menu_item_id', :'b_cay', 'quantity', 1, 'unit_price_kurus', 1000, 'note', 'ozel')));
select unit_price_kurus = 1000 as ozel_fiyat from public.order_items where order_id = :'qr_order_id' and note = 'ozel' \gset
set x.biz_b = :'biz_b';
do $t$
declare ok boolean;
begin
  begin update public.businesses set name = 'Yeni Ad' where id = current_setting('x.biz_b')::uuid; ok := false;
  exception when insufficient_privilege then ok := true; end;
  if not ok then raise exception 'HATA: patron şirket adını değiştirdi'; end if;
end
$t$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.admin_rename_business(:'biz_b', 'Admin Verdi');
reset role;
select name = 'Admin Verdi' as admin_ad from public.businesses where id = :'biz_b' \gset
\if :duz1
\else
  \echo 'HATA: adet/fiyat düzeltme'
  select 1/0 as test_basarisiz;
\endif
\if :duz2
\else
  \echo 'HATA: adet azaltma'
  select 1/0 as test_basarisiz;
\endif
\if :duz_iptal
\else
  \echo 'HATA: azaltma iptal olarak yazılmadı'
  select 1/0 as test_basarisiz;
\endif
\if :ozel_fiyat
\else
  \echo 'HATA: sepette özel fiyat'
  select 1/0 as test_basarisiz;
\endif
\if :admin_ad
\else
  \echo 'HATA: admin şirket adı'
  select 1/0 as test_basarisiz;
\endif

-- Yazdırma kuyruğu: işletme kendi yazıcısına iş bırakır; başka işletme göremez.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into public.printers (business_id, name, connection, address) values (:'biz_b', 'Mutfak', 'windows', 'EPSON') returning id as b_printer \gset
insert into public.print_jobs (business_id, printer_id, title, data_base64) values (:'biz_b', :'b_printer', 'Mutfak', 'G0A=');
update public.print_jobs set status = 'printing' where status = 'pending';
select count(*) = 1 as kuyruk_ok from public.print_jobs where status = 'printing' \gset
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select count(*) = 0 as kuyruk_izole from public.print_jobs \gset
reset role;
\if :kuyruk_ok
\else
  \echo 'HATA: yazdırma kuyruğu'
  select 1/0 as test_basarisiz;
\endif
\if :kuyruk_izole
\else
  \echo 'HATA: kuyruk işletme ayrımı'
  select 1/0 as test_basarisiz;
\endif

-- Kampanya: kategoriye %20 (her gün, tüm gün) → personel ve QR fiyatı indirimli;
-- saat dışı kampanya uygulanmaz.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into public.campaigns (business_id, name, active, percent, category_ids)
values (:'biz_b', 'Happy hour', true, 20, array[:'b_cat'::uuid]);
insert into public.campaigns (business_id, name, active, percent, all_items, start_time, end_time)
values (:'biz_b', 'Gece', true, 50, true,
        ((now() at time zone 'Europe/Istanbul') + interval '2 hours')::time,
        ((now() at time zone 'Europe/Istanbul') + interval '3 hours')::time);
select public.add_order_items(:'qr_order_id', jsonb_build_array(jsonb_build_object('menu_item_id', :'b_cay', 'quantity', 1, 'note', 'kampanya')));
select unit_price_kurus = 2000 and campaign_id is not null as kampanya_ok from public.order_items where order_id = :'qr_order_id' and note = 'kampanya' \gset
reset role;
set role anon;
select ((public.public_menu(:'b_code', :'yeni_qr') -> 'items') -> 0 ->> 'campaign_price')::int = 2000 as kampanya_menu \gset
reset role;
\if :kampanya_ok
\else
  \echo 'HATA: kampanya fiyatı'
  select 1/0 as test_basarisiz;
\endif
\if :kampanya_menu
\else
  \echo 'HATA: QR menüde kampanya fiyatı'
  select 1/0 as test_basarisiz;
\endif

-- Otel fiyatı: B patron; Çay 25 TL (happy hour 20 TL), otel fiyatı 15 TL. Otel adisyonu 15 TL
-- yazar; sonradan otel yapılan adisyon yeniden fiyatlanır; kapatınca geri döner.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
update public.menu_items set hotel_price_kurus = 1500 where id = :'b_cay';
insert into public.tables (business_id, area_id, name) values (:'biz_b', :'b_area', 'T9') returning id as b_t9 \gset
select public.open_order(:'b_t9') as ho \gset
select public.add_order_items(:'ho', jsonb_build_array(jsonb_build_object('menu_item_id', :'b_cay', 'quantity', 2)));
select public.set_order_hotel(:'ho', true, '214');
select total_kurus = 3000 and is_hotel and hotel_room = '214' as otel_ok from public.order_summaries where id = :'ho' \gset
\if :otel_ok
\else
  \echo 'HATA: otel fiyatı'
  select 1/0 as test_basarisiz;
\endif
select public.add_order_items(:'ho', jsonb_build_array(jsonb_build_object('menu_item_id', :'b_cay', 'quantity', 1)));
select total_kurus = 4500 as otel_ekleme_ok from public.order_summaries where id = :'ho' \gset
\if :otel_ekleme_ok
\else
  \echo 'HATA: otel adisyonuna ekleme'
  select 1/0 as test_basarisiz;
\endif
select public.set_order_hotel(:'ho', false);
select total_kurus = 6000 and not is_hotel as otel_geri_ok from public.order_summaries where id = :'ho' \gset
\if :otel_geri_ok
\else
  \echo 'HATA: otel geri alma'
  select 1/0 as test_basarisiz;
\endif
select public.set_order_hotel(:'ho', true, null);

-- Hızlı sipariş masası: tek masa, tekrar çağrıda aynı masa.
select public.quick_order_table() ->> 'id' as q1 \gset
select (public.quick_order_table() ->> 'id') = :'q1' as hizli_tek \gset
\if :hizli_tek
\else
  \echo 'HATA: hızlı sipariş masası'
  select 1/0 as test_basarisiz;
\endif
select public.open_order(:'q1') as qo \gset
select public.add_order_items(:'qo', jsonb_build_array(jsonb_build_object('menu_item_id', :'b_cay', 'quantity', 1)));

-- Rapor: masa bölümleri ve otel toplamı; sıfırlama sonrası boş, geri alınca dolu.
select id as nakit_b from public.payment_methods where business_id = :'biz_b' and kind = 'cash' limit 1 \gset
select public.add_payment(:'ho', :'nakit_b', 4500);
select public.add_payment(:'qo', :'nakit_b', 2000);
select public.business_report(now() - interval '1 day', now() + interval '1 day') as rb \gset
select (:'rb'::jsonb ->> 'hotel_total')::bigint = 4500
   and jsonb_array_length(:'rb'::jsonb -> 'areas') = 2
   as rapor_alan_ok \gset
\if :rapor_alan_ok
\else
  \echo 'HATA: alan / otel raporu'
  \echo :rb
  select 1/0 as test_basarisiz;
\endif
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.reset_reports() is not null as sifirlandi \gset
select (public.business_report(now() - interval '1 day', now() + interval '1 day') ->> 'sales_total')::bigint = 0 as rapor_bos \gset
\if :rapor_bos
\else
  \echo 'HATA: rapor sıfırlanmadı'
  select 1/0 as test_basarisiz;
\endif
select public.reset_reports(true) is null as geri_alindi \gset
select (public.business_report(now() - interval '1 day', now() + interval '1 day') ->> 'sales_total')::bigint = 6500 as rapor_geri \gset
\if :rapor_geri
\else
  \echo 'HATA: sıfırlama geri alınamadı'
  select 1/0 as test_basarisiz;
\endif
reset role;

-- Toplu ürün yükleme: B patronu kendi işletmesine; yeni kategori + alt kategori,
-- aynı ad tekrar gelince güncellenir; başka işletmeye yükleyemez.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.import_menu_items(:'biz_b', jsonb_build_array(
  jsonb_build_object('category', 'Tatlılar', 'name', 'Sütlaç', 'price_kurus', 9000),
  jsonb_build_object('category', 'Tatlılar > Şerbetli', 'name', 'Baklava', 'price_kurus', 15000,
                     'image', 'https://ornek.com/baklava.jpg'),
  jsonb_build_object('category', 'tatlılar', 'name', 'sütlaç', 'price_kurus', 9500)
)) as imp \gset
select (:'imp'::jsonb ->> 'categories_created')::int = 2
   and (:'imp'::jsonb ->> 'items_created')::int = 2
   and (:'imp'::jsonb ->> 'items_updated')::int = 1
   and (select price_kurus from public.menu_items where business_id = :'biz_b' and name = 'Sütlaç') = 9500
   and (select mc.parent_id is not null from public.menu_items mi join public.menu_categories mc on mc.id = mi.category_id
         where mi.business_id = :'biz_b' and mi.name = 'Baklava')
   as toplu_ok \gset
\if :toplu_ok
\else
  \echo 'HATA: toplu ürün yükleme'
  \echo :imp
  select 1/0 as test_basarisiz;
\endif
\set ON_ERROR_STOP off
select public.import_menu_items(:'biz_a', '[{"category":"X","name":"Y","price_kurus":100}]'::jsonb);
\set ON_ERROR_STOP on
select count(*) = 0 as toplu_yetki_ok from public.menu_items where business_id = :'biz_a' and name = 'Y' \gset
reset role;
\if :toplu_yetki_ok
\else
  \echo 'HATA: başka işletmeye toplu yükleme'
  select 1/0 as test_basarisiz;
\endif

-- Abonelik: admin (Ahmet) paket fiyatı girer, B'ye 3 aylık ödeme işler.
-- Süresi + 3 gün geçen işletme veriye erişemez; my_subscription yine çalışır.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.admin_update_plan('quarterly', 150000);
select public.admin_add_subscription(:'biz_b', 'quarterly', 150000, 'havale', 'test') as pu \gset
select (:'pu'::timestamptz > now() + interval '88 days') and (:'pu'::timestamptz < now() + interval '93 days') as abone_ok \gset
\if :abone_ok
\else
  \echo 'HATA: abonelik süresi'
  select 1/0 as test_basarisiz;
\endif
select jsonb_array_length(public.admin_business_list()) >= 2
   and jsonb_array_length(public.admin_payments(:'biz_b')) = 1 as admin_liste_ok \gset
\if :admin_liste_ok
\else
  \echo 'HATA: admin abonelik listesi'
  select 1/0 as test_basarisiz;
\endif
select public.admin_set_paid_until(:'biz_b', now() - interval '4 days', 'süre doldu testi');
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select count(*) = 0 as suresi_dolan_goremez from public.menu_items \gset
select (public.my_subscription() ->> 'usable')::boolean = false
   and jsonb_array_length(public.my_subscription() -> 'payments') = 1 as my_sub_ok \gset
\if :suresi_dolan_goremez
\else
  \echo 'HATA: süresi dolan işletme veri görüyor'
  select 1/0 as test_basarisiz;
\endif
\if :my_sub_ok
\else
  \echo 'HATA: my_subscription'
  select 1/0 as test_basarisiz;
\endif
-- Ek süre içinde (bitişten 1 gün sonra) çalışır.
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.admin_set_paid_until(:'biz_b', now() - interval '1 day');
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select count(*) > 0 as ek_sure_ok from public.menu_items \gset
\if :ek_sure_ok
\else
  \echo 'HATA: ek süre'
  select 1/0 as test_basarisiz;
\endif
-- Admin olmayan yönetim fonksiyonu çağıramaz.
\set ON_ERROR_STOP off
select public.admin_add_subscription(:'biz_b', 'yearly', 0);
\set ON_ERROR_STOP on
select count(*) = 1 as admin_yetki_ok from public.subscription_payments \gset
reset role;
\if :admin_yetki_ok
\else
  \echo 'HATA: admin olmayan abonelik ekledi'
  select 1/0 as test_basarisiz;
\endif

-- Toplu yükleme stok sütunu: stok 0 → takip açık, stok 0.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.import_menu_items(:'biz_b', '[{"category":"Biralar","name":"Efes 50","price_kurus":15000,"stock":0}]'::jsonb);
reset role;
select track_stock and stock_qty = 0 as stok_ok from public.menu_items where business_id = :'biz_b' and name = 'Efes 50' \gset
\if :stok_ok
\else
  \echo 'HATA: toplu yükleme stok'
  select 1/0 as test_basarisiz;
\endif

-- QR görünürlük: Çay'ın kategorisi gizlenince QR menüde ve QR siparişte yok;
-- adisyon (personel) tarafında görünür. Geri açılınca döner.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.set_qr_visibility(array[:'b_cat']::uuid[], null, false);
select count(*) > 0 as personel_gorur from public.menu_items where id = :'b_cay' \gset
reset role;
select not exists (select 1 from jsonb_array_elements(public.public_menu(:'b_code') -> 'items') e
                    where e ->> 'id' = :'b_cay')
   and not exists (select 1 from jsonb_array_elements(public.public_menu(:'b_code') -> 'categories') e
                    where e ->> 'id' = :'b_cat') as qr_gizli_ok \gset
\if :qr_gizli_ok
\else
  \echo 'HATA: gizli kategori QR menüde görünüyor'
  select 1/0 as test_basarisiz;
\endif
\if :personel_gorur
\else
  \echo 'HATA: gizli ürünü personel görmüyor'
  select 1/0 as test_basarisiz;
\endif
\set ON_ERROR_STOP off
select public.qr_order(:'b_code', :'yeni_qr', jsonb_build_array(jsonb_build_object('menu_item_id', :'b_cay', 'quantity', 1)), 'gizli');
\set ON_ERROR_STOP on
select count(*) = 0 as qr_gizli_siparis_ok from public.table_calls where note = 'gizli' \gset
\if :qr_gizli_siparis_ok
\else
  \echo 'HATA: gizli ürün QR ile sipariş edildi'
  select 1/0 as test_basarisiz;
\endif
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.set_qr_visibility(array[:'b_cat']::uuid[], array[:'b_cay']::uuid[], true);
reset role;
select exists (select 1 from jsonb_array_elements(public.public_menu(:'b_code') -> 'items') e
                where e ->> 'id' = :'b_cay') as qr_geri_ok \gset
\if :qr_geri_ok
\else
  \echo 'HATA: QR görünürlüğü geri açılmadı'
  select 1/0 as test_basarisiz;
\endif

select action, entity from public.audit_log order by id;
\echo 'TÜM TESTLER GEÇTİ'
