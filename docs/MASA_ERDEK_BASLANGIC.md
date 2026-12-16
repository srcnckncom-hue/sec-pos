# Masa Erdek: Proje Başlangıç Belgesi

> Bu belge yeni projenin ilk bilgisidir. Erdek Şehir Rehberi'nden **ayrı** bir projedir.
> Claude, her yeni sohbette önce bu belgeyi okur. Kararlar değiştikçe belge güncellenir.
> Tarih: 02.12.2026

---

## 1. Ürün tek cümlede
Kafe ve restoranlar için **QR menü + garson çağırma + adisyon (masa, sipariş, mutfak, hesap)** sistemi.
İşletme **aylık ve sezonluk** ücret öder. Biz satışa aracılık etmeyiz, komisyon almayız; yazılım satarız.
İlk müşteriler Erdek'te, sonra diğer ilçeler.

## 2. Kimler kullanacak (roller)
| Rol | Cihaz | Ne yapar |
|---|---|---|
| **Patron / yönetici** | Telefon, tablet | Menü ve fiyat, personel, raporlar, uzaktan anlık ciro |
| **Kasa** | Tablet (yatay) | Masa planı, hesap kapatma, ödeme, hesap bölme, gün sonu |
| **Garson** | Telefon | Masaya sipariş, çağrıları görme, "hazır" bildirimi |
| **Mutfak / bar** | Tablet veya fiş yazıcı | Gelen siparişler, "hazırlanıyor / hazır" |
| **Müşteri** | Kendi telefonu, **uygulama indirmeden** | QR → çok dilli menü, garson çağır, hesap iste, (ileride) sipariş |

## 3. Platformlar
- **İşletme uygulaması:** Flutter, **iOS + Android** (telefon + tablet), rollere göre ekran değişir. Tek uygulama.
- **Müşteri QR menüsü:** web sayfası (Flutter Web ya da hafif bir web sayfası, 1. adımda karar verilecek). Hızlı açılmalı, uygulama indirtmemeli.
- **Mağazalar:** App Store (mevcut Apple geliştirici hesabı) + Google Play (**Play Console hesabı gerekir**).

## 4. İlk sürüm (MVP) kapsamı
**Var:**
1. İşletme kaydı, personel ve roller (PIN ile hızlı giriş).
2. Menü: kategori, ürün, fiyat, fotoğraf, seçenekler (porsiyon, ekstra), stokta yok işareti.
3. Çok dilli QR menü (TR, EN, RU, DE; otomatik çeviri bir kere yapılır, saklanır, elle düzeltilebilir).
4. Masa planı (salon, bahçe gibi bölümler), masa durumları.
5. Garson siparişi → mutfak/bar ekranına ayrı ayrı düşer → "hazır" bildirimi.
6. QR'dan **garson çağır** ve **hesap iste**.
7. Hesap: ürün ekle/çıkar, ikram, indirim, iptal (kim yaptı kaydıyla), masa taşıma/birleştirme, hesap bölme (eşit / ürün ürün).
8. Ödeme kaydı: nakit, kart, karışık, bahşiş.
9. Gün sonu raporu: ciro, ödeme türleri, garson bazında, iptaller.
10. **İnternet kesilse de çalışır**: siparişler cihazda tutulur, internet gelince eşitlenir.

**Yok (sonraki aşamalar):**
- Müşterinin QR'dan kendisinin sipariş vermesi (2. aşama)
- Stok ve reçete, patron uzaktan ekranı, kampanya, müdavim mesajları (2. aşama)
- Ağ fiş yazıcısı (ESC/POS) (2. aşama)
- Özel entegratör ile e-Adisyon / e-Arşiv, yazar kasa (YN ÖKC) entegrasyonu (3. aşama)
- Erdek Şehir Rehberi'nde "Yeme-İçme" bağlantısı (3. aşama)
- Online ödeme: **yok** (aracılık yapmıyoruz)

## 5. Yasal çerçeve (uydurma yok, teyit edilecek)
- Bizim adisyon kaydımız işletmenin **iç takip** kaydıdır. Resmi fiş işletmenin **yazar kasasından** kesilir.
- e-Adisyon: GİB, hasılata göre bildirimle zorunlu kılabiliyor. Dahil olmak için "Özel Entegratör" ya da "Doğrudan Entegrasyon" yöntemi gerekiyor. **Biz entegratör olmayacağız**; 3. aşamada lisanslı bir entegratörün API'sine bağlanacağız.
- 593 sıra no.lu VUK Genel Tebliği (Mayıs 2026): e-Belgeler YN ÖKC üzerinden düzenlenebilecek. 3. aşamada yazar kasa entegrasyonu için incelenecek.
- **Mali müşavir teyidi:** 1. aşama bitmeden "iç adisyon + yazar kasa fişi" modelinin uygun olduğu teyit edilecek.
- **KVKK:** personel adı/PIN, müşteri verisi tutulmaz (QR anonim). Aydınlatma metni + gizlilik politikası gerekir.

## 6. Teknik kararlar (öneri, 1. adımda kesinleşir)
- **Flutter** (Rehber ile aynı sürüm hattı: 3.50 / Dart 3.14), **Riverpod 3**.
- **Supabase**: yeni ve ayrı proje. Çok işletmeli yapı: her tabloda `business_id`, satır düzeyi güvenlik (RLS) ile her işletme yalnız kendi verisini görür. Canlı masa ve sipariş durumu için **Realtime**.
- **Çevrimdışı**: cihazda yerel veritabanı (drift / SQLite önerisi), işlem kuyruğu, çakışma kuralı (sunucu sırası esas).
- **Para hesapları kuruş cinsinden tam sayı** (ondalık hatası olmasın).
- **Bildirim**: Firebase Cloud Messaging (garsona "hazır", kasaya "hesap istendi").
- **CI**: yalnız **GitHub Actions** (Codemagic kullanılmıyor, 02.12.2026 kararı). Her push'ta analiz + test; iOS derleme macOS makinesinde, imzalama `codemagic-cli-tools` (açık kaynak araç) + App Store Connect API anahtarıyla, TestFlight'a otomatik yükleme. Android Play iç test de Actions'ta yapılacak.
- **iOS makinesi:** `runs-on: macos-26-intel`. 02.12.2026'da arm64 Mac makinelerinde (macos-latest, macos-26) GitHub kapasite sorunu yüzünden işler hiç başlamadı; Intel makinede çalıştı. Kapasite düzelince arm64'e dönülebilir (daha hızlı).
- **İlk iOS derlemesi** 02.12.2026'da TestFlight'a gönderildi (1. adımın iOS kısmı tamam).
- Gizli anahtarlar repoya girmez; `--dart-define-from-file`, CI secrets.

## 7. Veri modeli (taslak)
`businesses` · `staff (rol, pin_hash)` · `areas` · `tables` · `menu_categories` · `menu_items (fiyat_kurus, dil çevirileri)` · `item_options` · `orders (masa, garson, durum)` · `order_items (ürün, adet, seçenek, istasyon: mutfak/bar, durum)` · `payments (tür, tutar_kurus)` · `table_calls (garson_cagir / hesap)` · `audit_log (iptal, indirim, ikram; kim, ne zaman)` · `day_closings`

## 8. Adım planı (Rehber'deki gibi adım adım)
1. Repo, Flutter iskeleti, CI (GitHub Actions: analiz/test, iOS TestFlight, sonra Android), tasarım sistemi.
2. Supabase şeması + RLS + işletme/personel/PIN girişi.
3. Menü yönetimi (patron) + çok dilli QR menü (web).
4. Masa planı + garson siparişi.
5. Mutfak/bar ekranı + Realtime + "hazır" bildirimi.
6. Hesap, ödeme, hesap bölme, iptal/indirim kaydı.
7. Garson çağır / hesap iste (QR) + FCM.
8. Çevrimdışı çalışma + eşitleme.
9. Gün sonu raporu.
10. Pilot işletmede deneme → düzeltmeler → App Store + Google Play.

## 9. Çalışma düzeni
- Kullanıcı Windows + GitHub Desktop kullanıyor; Mac yok, iOS derlemeleri CI'da.
- Claude değişiklikleri **zip** olarak verir; kullanıcı repo klasörüne açar, commit + push eder.
- Talimatlar **adım adım ve kısa**; tam tıklama yolu verilir. Apple ve Google panelleri **İngilizce**, anlatım **Türkçe**.
- Emin olunmayan veri/tasarım uydurulmaz; sorulur ya da TODO olarak işaretlenir.
- Gizli bilgiler sohbete yazılmaz.

## 10. Kararlar (02.12.2026)
- **Uygulama adı: SEC POS** (proje çalışma adı "Masa Erdek" belgede kalabilir; mağaza adı SEC POS).
- **Paket kimliği:** `com.secpos.app` (iOS + Android).
- **GitHub repo:** `sec-pos` (private). Dart paket adı: `sec_pos`.
- **Google Play Console:** hesap **var**.
- **Tasarım:** Rehber'den ayrı, **yeni kimlik** (renk + font 1. adımda önerilecek).

## 10b. Kararlar (02.12.2026, adım 2)
- **Giriş:** işletme kodu + kullanıcı adı + şifre (PIN yerine). Kod cihazda hatırlanır.
- **Roller:** hazır roller: Patron, Kasa, Garson, Mutfak/Bar.
- **Masa bölme:** ikisi de: hesabı paylaştırma (eşit / kalem seçerek) + adisyonu ayırma (aynı masada A/B adisyonu).
- **Ödeme yöntemleri:** işletme kendisi ekler; türler Nakit, Kart, Cari, Diğer. Varsayılan: Nakit, Kredi Kartı, Cari.
- **Cari hesap:** adisyon cariye aktarılabilir, tahsilat alınabilir. Cari hesapta ad/telefon tutulur, bu yüzden KVKK aydınlatma metninde cari müşteri verisi de anılmalı (eski "müşteri verisi tutulmaz" ifadesi yalnız QR için geçerli).
- **Masa taşıma:** hedef masada açık adisyon varsa ikisi birleşir.
- **Supabase:** Rehber'le aynı hesapta ayrı proje. Şema ve fonksiyonlar GitHub Actions ile dağıtılır.
- **Teslimat planı:** T1 = şema + giriş + menü + yönetim ekranları; T2 = sipariş ekranı ve işlemleri (taşıma, ödeme, kalem seçerek ödeme, cariye aktarma, not, bölme).
- **Android TODO:** yayın derlemesinden önce `android/app/src/main/AndroidManifest.xml` içine INTERNET izni eklenmeli.

## 10c. Kararlar (02.12.2026, akşam)
- **İşletme kaydı uygulamada yok.** İşletmeleri SEC POS (biz) admin panelinden ekler, patron şifresini verir, gerekirse askıya alır. Admin paneli uygulamanın içinde, yalnız `platform_admins` tablosundaki kullanıcıya görünür. İleride ayrı web paneli yapılabilir.
- **Askıya alınan işletme:** personeli giriş yapamaz, hiçbir veriye erişemez; veri silinmez.
- **Kategori "fiş nereye" sorusu kaldırıldı.** Mutfak/bar yönlendirmesi ileride **yazıcı ayarlarından** belirlenecek (TODO). Veritabanındaki `menu_categories.station` sütunu şimdilik varsayılan "mutfak".
- **Sipariş ekranı (T2) teslim edildi:** ürün ekle, ödeme (eşit bölme, bahşiş, para üstü), kalem seçerek ödeme, cariye aktar, masa taşı/birleştir, adisyonu ayır (A/B), not, iptal/ikram/indirim, servis edildi; canlı güncelleme (Realtime).
- **iOS yükleme:** Apple geçici hata verirse 3 kez dener; olmazsa "iOS yalnız yükle" işiyle derlemeden yeniden gönderilir.

## 10d. Sipariş ekranı tasarımı (02.12.2026, gece)
- Kullanıcının gösterdiği örneğe göre **tek ekran**: üstte geri + masa rozeti + ürün arama; solda fotoğraflı ana kategoriler (en üstte Favoriler); sağ üstte alt kategori + ürün kartları; sağ altta adisyon; altta Hesabı Kapat (yeşil), Sil (kırmızı), Diğer, Taşı, Cari, Yazdır.
- Ürüne dokununca adisyona **"Gönderilmedi"** olarak eklenir; **Siparişi gönder** ile kaydedilir. Gönderilmemiş ürün varken çıkışta uyarır.
- **Alt kategoriler** (tek seviye), **kategori/ürün fotoğrafı** (Supabase Storage, `menu-images` kovası, `<business_id>/...` yolu, yalnız patron yükler), **favori ürün**.
- Fotoğrafı olmayan kategori/ürün: addan renkli harf kutusu.
- Yazdır düğmesi yer tutucu; yazıcı ayarları sonraki adım.
- iOS fotoğraf izni metinleri derleme sırasında Info.plist'e yazılır (ios-testflight.yml).

## 10e. Görünüm + raporlar (02.12.2026, gece)
- **Tasarım kimliği değişti:** turuncu ana renk (#FF9500, degrade + yumuşak gölge), açık gri zemin (#F1F3F6), beyaz 20-24 px yuvarlak kartlar, hap şeklinde bölüm sekmeleri. Boş masa kartı koyu (#1B1F26), dolu masa turuncu. (Önceki deniz yeşili öneri iptal.)
- Ana ekran üst çubuk: kare menü düğmesi, işletme baş harfi rozeti, masa arama, ⋮ menü.
- **Masa notu** masa kartında görünür.
- **Siparişi gönder** sonrası masa kartlarına dönülür.
- **Raporlar** (patron + kasa): tarih ön ayarları (Bugün, Dün, Son 7/30 gün, Bu ay, Geçen ay, Bu yıl, Özel tarih) + 30 günlük gün şeridi; finansal özet (ödeme yöntemleri, açık masa ödemeleri, bahşiş), genel özet (satış, kapanan adisyon, ikram, indirim, iptal), en iyi gün / ortalama günlük, en çok satan ürünler, kategori performansı (alt kategoriler üst kategoride toplanır), saatlik dağılım, personel performansı (adisyonu açan personel), masalara göre satış (tutar/adet), ödeme yöntemleri yüzdeleri.
- Rapor tanımı: **satış** = aralıkta kapanan adisyonların kalemleri; **ödeme** = aralıkta alınan ödemeler; saat/gün Türkiye saatine göre. Sunucu fonksiyonu: `business_report`.

## 10f. Turkuaz + uygulama hissi (02.12.2026, gece)
- **Turuncu yerine turkuaz mavisi** (#06B6D4, koyu #0891B2): tüm vurgular, kenarlar, rozetler, dolu masa kartı. Altın/gümüş/bronz sıra rozetleri ve sarı "Taşı" düğmesi aynı kaldı.
- **Tüm açılır pencereler alttan** (bottom sheet, başlık + X, altta tam genişlik düğmeler). Kod: `showAppSheet` + `AppSheet`.
- **Bildirimler en üstte**, beyaz zemin siyah yazı (`showMessage`).
- **Sıralama**: kategoriler, alt kategoriler, ürünler, ödeme yöntemleri sürükleyerek; sunucuda `set_sort_order`.
- Masa kartları **doğal sırada** (Masa 1, 2 … 10).
- **Sol menü > Ayarlar** (patron): alttan ızgara. Çalışan: İşletme Ayarları (ad), Ürünler, Ödeme Yöntemleri, Çalışanlar, Oturma Düzeni, Cari Hesaplar. "Yakında": Aboneliğim, Abonelik Faturaları, Genel Ayarlar, Adisyonda Döviz, Yazıcılar, Kampanyalar, Tedarikçiler-Reçete, Ek Ekran, Entegrasyon, Eklentiler.

## 10g. İşletme ayrımı + ayarlar (03.12.2026)
- **İşletme ayrımı düzeltildi:** uygulama listeleri çıkışta temizlemiyordu; artık tüm veri sağlayıcıları giriş yapan işletmeye bağlı (`lib/data/scope.dart`) ve her sorgu `business_id` filtreli. Veritabanı ayrımı (RLS) zaten doğruydu.
- **Hesabı Kapat** yenilendi: büyük kalan tutar kartı, yöntem kartları, ½ ⅓ ¼ + kişi sayısı, nakitte hızlı para ve para üstü, bahşiş, "sonra kalacak" bilgisi.
- **Hesabı Sil** (App Store şartı): patron → işletme kodu yazarak tüm işletme verisi + girişler + fotoğraflar kalıcı silinir; diğer personel → kendi girişi. Sunucu: `delete-account`.
- **İşletme Ayarları:** şirket adı, yetkili, para birimi (şimdilik TRY), **kapanış saati** (raporlarda iş günü bu saatte biter; gece yarısından sonraki satış önceki güne), ülke/şehir/ilçe/adres/telefon, saat dilimi İstanbul.
- **Yazıcılar:** yazıcı listesi (ağ IP:port / Bluetooth / USB, 58-80 mm), **kategoriye göre yazıcı** (alt kategori atanmazsa üstününki), masa kapanınca adisyon yazıcısı, entegrasyon yazıcısı, bekleme süresi, "bu cihaz otomatik yazdırmaları yönetsin" (cihaza özel), fiş ayarları (not/ek seçenek/fiyat gizle, QR, sipariş sayısı, logo URL, alt yazı). **Gerçek çıktı henüz yok** (sonraki adım: ESC/POS ağ yazıcısı).
- **Ürünler** ekranı örneğe göre: işlem düğmeleri (Yeni ürün, Yeni kategori, **Hızlı ürün ekle** — satır satır "ad fiyat", Kategoriler, Liste/Kart, Sıralamayı düzenle), toplam ürün, filtre hapları (Tümü, Favoriler, kategoriler), ürün kartları (fotoğraf, fiyat düğmesi, satışta/stokta yok, favori yıldızı). Kategoriler ayrı ekranda.
- **Sıradaki işler:** yazıcıdan çıktı, Kampanyalar (tarih/gün/saat, fiyat veya yüzde indirim, ürün seçimi, hesap koşulu), stok + atık girişi, ürün ek seçenekleri.

## 11. Hâlâ beklenen bilgiler
1. **Pilot işletme**: ilk 1–2 kafe/restoran; masa sayısı, mutfak/bar ayrı mı, fiş yazıcısı var mı?
2. "SEC POS" adının App Store / Google Play'de ve marka olarak boşta olduğu kontrol edilecek.
3. Tasarım: renk paleti ve font önerisi onayı (1. adımda sunuldu).

## 10h. Masaüstü programı ve masa QR kodları (2026-12-03)

- **Masaüstü programı ayrı bir kod değil:** aynı Flutter uygulaması Windows için de derlenir. Telefon, tablet ve bilgisayar aynı Supabase veritabanına bağlanır, Realtime ile anlık senkron çalışır (tam entegrasyon).
- **Derleme:** GitHub Actions → "Windows derle" (windows-latest). Çıktı `SEC-POS-Windows-<sürüm>.zip`, 30 gün saklanır. İlk çalışmada `windows/` klasörü otomatik oluşturulup repoya yazılır; ayar `tool/patch_windows.py` (başlık "SEC POS", 1280x800).
- **Masa QR:** her masada benzersiz `qr_token` (16 karakter). Adres için bkz. 10i.
- **Yenileme:** `regenerate_table_qr` (yalnız owner). Eski QR geçersiz olur.
- **İndirme:** Ayarlar → Masa QR Kodları (ya da Oturma Düzeni → QR simgesi). Masaüstünde tek masa PNG (1024 px), tüm masalar ya da bir bölüm PDF (A4). Telefonda görüntülenir, indirilmez.
- **Sonraki:** QR menü web sayfası (müşteri menüyü görür, garson çağırır), Windows kurulum paketi (şimdilik zip), kod imzalama (SmartScreen uyarısı için).

## 10i. QR adresi ve QR menü sayfası (2026-12-03)
- **Alan adı:** `qr.scsoftware.com.tr` (kullanıcının mevcut alanı; secpos.app yok).
- **Adres yapısı (işletmeye göre ayrı):** `https://qr.scsoftware.com.tr/<işletme kodu>/<masa kodu>`. Masasız `.../<işletme kodu>` = işletmenin genel menüsü (vitrin, paket). Masa kodu başka işletmeninse, yenilenmişse ya da işletme askıdaysa sayfa açılmaz.
- **Sunucu:** `public_menu(p_code, p_table_token)` (anon okuyabilir; yalnız aktif kategori/ürün, ad, açıklama, fiyat, fotoğraf, tükendi, favori).
- **Sayfa:** `qr-web/index.html` (tek dosya, telefon öncelikli, turkuaz). Arama, kategori hapları, alt kategoriler, öne çıkanlar, tükendi etiketi. `config.js` CI'da (QR menü paketle) ENV_JSON'dan üretilir.
- **Barındırma:** Güzel Hosting (guzel.net.tr), DirectAdmin. Alt alan adı `qr`, klasör `public_html/qr` (DirectAdmin varsayılanı), Let's Encrypt SSL. Dosyalar "QR menü paketle" çıktısından yüklenir; menü verisi canlı geldiği için menü değişince yeniden yükleme gerekmez, yalnız sayfa tasarımı değişince.
- **Sonraki:** garson çağır / hesap iste düğmeleri + uygulamada bildirim, menü dilleri (TR/EN/RU/DE).

## 10j. QR menü tasarımı, garson çağırma ve QR sipariş (2026-12-03)
- **Menü sayfası yeni tasarım:** siyah-beyaz, keskin köşeler (yuvarlak yok), siyah üst bant, büyük harf başlıklar. Tipografi kullanıcı isteği: **başlıklar 13px/600, paragraflar 12px/500**.
- **Sabit alt menü:** Menü · Ara · Sepet (adet rozeti) · Garson. Sepet ve Garson yalnız ayar açıksa ve masa QR'ı ise görünür.
- **Ayar:** Ayarlar → **QR Menü**: "Garson çağırma ve hesap isteme", "QR'dan sipariş verme" (ikisi de varsayılan kapalı; `business_settings.qr_waiter_call_enabled`, `qr_ordering_enabled`).
- **İstekler:** `table_calls` (waiter / bill / order; open / done / rejected). Aynı masada açık aynı istek varsa yenisi açılmaz; masa başına en çok 3 bekleyen sipariş; sepette en çok 30 satır, satır başına en çok 20 adet; fiyat sunucuda hesaplanır.
- **QR sipariş doğrudan adisyona yazılmaz:** personel **Onayla** deyince `accept_qr_order` masanın adisyonuna ekler (QR fotoğrafıyla uzaktan sahte sipariş riski). Reddet de var.
- **Uygulamada:** ana ekranda zil simgesi + sayı, yeni istekte üstte bildirim, masa kartında istek simgesi (garson kırmızı, hesap mor, sipariş yeşil); açık masalar sekmesinde isteği olan masalar da görünür. Realtime.
- **Sonraki:** telefona bildirim (uygulama kapalıyken; FCM), menü dilleri.

## 10k. QR menü renkleri (2026-12-03, kullanıcının örnek görseli)
- Siyah-beyaz tasarım iptal. **Krem zemin #F4EDE3, kartlar #FBF7F1, toprak turuncusu vurgu #B3611F** (koyu #96501A), koyu kahve yazı #2F2A24, gri-kahve ikincil #7A6F63.
- Ortada yuvarlak logo (Ayarlar > Yazıcılar > fiş logosu adresi; yoksa işletme baş harfleri), altında işletme ve masa adı; hap şeklinde arama; hap kategori sekmeleri (seçili turuncu dolu, kaydırınca kendiliğinden değişir); yuvarlak köşeli ürün fotoğrafları; turuncu yuvarlak + düğmesi.
- Alt sabit çubuk: turuncu "Siparişi gör (adet) · toplam" + koyu "Garson" düğmesi. Tipografi aynı: başlık 13px/600, paragraf 12px/500.

## 10l. QR sekmesi, stok, QR bilgileri (2026-12-03)
- **Ana ekranda "QR" sekmesi** (Açık masalar'dan sonra, bekleyen sayı ile): QR'dan gelen siparişler, garson çağırma ve hesap istekleri kart kart. Sipariş **Onayla** ile doğrudan masanın adisyonuna yazılır; Reddet de var. Zil simgesi bu sekmeyi açar.
- **QR işareti:** QR'dan gelen kalemler `order_items.source = 'qr'`; adisyonda ürün adının yanında yeşil "QR", masa kartında "QR <adet>" etiketi (`order_summaries.qr_item_count`).
- **Stok:** ürün düzenlemede "Stok takibi" + "Stok adedi". Satışta düşer, iptalde geri gelir (tetikleyici, kısmi iptal ve bölme doğru hesaplanır). **Eksiye düşebilir, satış durmaz.** Ürün kartlarında "Stok N" (0 ve altı kırmızı). "Satışta" anahtarı ayrı kaldı (kapalıysa satılamaz).
- **QR menü bilgileri:** Ayarlar → QR Menü → Wi-Fi adı, Wi-Fi şifresi, adres, telefon, e-posta ("İşletmeden doldur" düğmesi). Menüde logo altındaki "Wi-Fi ve iletişim" düğmesi: şifre kopyalama, Google Maps yol tarifi, arama, e-posta.

## 10m. QR menü yeni tasarım (2026-12-03, kullanıcının örnek görseli — 10k'nın yerine)
- Örnek düzen uyarlandı (görseldeki marka, yazı ve fotoğraflar kullanılmadı). **Kahverengi #7A4436**, altın #E7B970, krem kart #FFF8ED, açık zemin #FFFDF9, başlık #5A3C35, fiyat #957B71.
- Üstte kahverengi karşılama bandı (dalgalı alt kenar): logo + işletme adı, büyük işletme adı (son kelime altın), masa, "Menüyü gör" ve "Wi-Fi" düğmeleri, sağda yuvarlak çerçevede öne çıkan (yoksa ilk fotoğraflı) ürünün fotoğrafı.
- Çerçeveli büyük harf kategori düğmeleri (seçili kahverengi dolu), arama, 3 sütunlu ürün kartları (fotoğraf, ad, fiyat; öne çıkanlarda kırmızı kalp; fotoğrafın sağ altında + / adet).
- Altta kahverengi dalgalı alt bilgi: işletme, iletişim, kategoriler, ©.
- Sipariş (Siparişi gör çubuğu) ve Garson (altın düğme) aynen çalışıyor. Yazı kuralı aynı; yalnız karşılama başlığı 26px.

## 10n. Masaüstü: kurulum, tam ekran, sol menü; "Bölüm > Masa" (2026-12-03)
- **Masa adı:** Açık masalar sekmesinde (ve aramada) kart "BAHÇE > MASA 4" biçiminde; bölüm sekmelerinde yalnız masa adı. QR sekmesi kartları, yeni istek bildirimi ve QR menü sayfası da "Bahçe > Masa 4".
- **Kurulum sihirbazı:** Inno Setup (`installer/sec_pos.iss`), Türkçe, yönetici izni istemez (kullanıcının Program dosyalarına), masaüstü kısayolu varsayılan işaretli, Başlat menüsü kısayolu, kaldırma. "Windows derle" iki çıktı verir: **SEC-POS-Kurulum** (Setup .exe) ve **SEC-POS-Windows** (kurulumsuz zip). AppId sabit: yeni sürüm eskisinin üzerine kurulur. İmza yok → SmartScreen uyarısı (TODO: kod imzalama sertifikası).
- **Tam ekran:** Program tam ekran açılır (yerel Windows kodu, `tool/patch_windows.py` → `secpos/window` kanalı); F11 aç/kapa; menüde "Tam ekran (F11)" ve "Programı kapat".
- **Sol menü:** ekran ≥1000 px (masaüstü, yatay tablet) ise menü solda sabit panel (280 px); dar ekranda eskisi gibi sol üstten açılan çekmece.

## 10o. Sipariş ekranı: sepet düzenleme, adet tuş takımı, kalem seçme (2026-12-03, kullanıcının örnek görselleri)
- **Sepet kutusu:** gönderilmemiş ürünler "Sepet (adet)" kutusunda; satırda ad, "fiyat / Adet", − adet +, satır toplamı, düzenle (kalem) simgesi.
- **Adet tuş takımı:** adede dokununca alttan "ÜRÜN - Adet" tuş takımı (1-9, 00, 0, Sil, İptal/Tamam; en çok 999).
- **Ürün düzenleme (kalem simgesi):** yuvarlak fotoğraf, ad, fiyat; − adet +; hızlı 1-5; Sipariş Notu; **Ekstra Ücret** (birim fiyata eklenir, yalnız bu sipariş; `order_items.extra_kurus`, `add_order_items` p_items.extra_kurus, 0–100.000 ₺); "Kaydet (toplam)".
- **Kalem seçme:** gönderilmiş her kalemin başında onay kutusu (iptal/tamamen ödenmiş seçilemez). Seçim varsa çubuk: "N kalem seçili · tutar", **Hesap al** (seçili kalemlerin ödenmemiş adetleri, kalem bazlı ödeme), **Sil** (iptal, sebep sorulur), temizle. Patron ve kasa yapabilir. Telefon ve Windows aynı ekran.
- **Windows sol menü kapatılabilir:** geniş ekranda sol üstteki menü düğmesi sabit menüyü gizler/gösterir.

## 10p. QR menü yeni tasarım (lacivert) + Poppins yazı tipi (2026-12-03, kullanıcının örnek görselleri — 10k/10m'nin yerine)
- **Yazı tipi:** Poppins hem uygulamada (Windows/iOS/Android; `assets/fonts`, ThemeData.fontFamily) hem QR menüde (`qr-web/fonts`, kendi sunucumuzda; Google'a istek yok). Lisans SIL OFL 1.1 (`OFL.txt` yanında). Ağırlıklar: 400, 500, 700.
- **QR menü düzeni:** lacivert degrade üst çubuk ("İşletme - Menü", solda menü, sağda arama), altında "Bölüm > Masa". Ana sayfa: "Bunları Beğenebilirsiniz!.." (favori ürünler, yatay), 2 sütun fotoğraflı kategori kartları (kategori fotoğrafı yoksa içindeki ilk ürün fotoğrafı), "En Çok Tercih Edilenler.." (son 30 günün en çok satan 8 ürünü; `public_menu.popular`). Kategori sayfası: "‹ Kategorilere Dön" + kategori adı (≡ ile kategori listesi), satır satır ürün (fotoğraf, ad, açıklama, fiyat; satışta değilse "(Şu anda mevcut değil)"), alt kategoriler başlıkla. Telefonun geri tuşu kategoriden ana sayfaya döner (#k=).
- Yan menü: kategoriler, Garson çağır / Hesap iste, Wi-Fi ve iletişim. Sipariş (Siparişi gör çubuğu) ve Garson düğmesi aynen.
- Örnekteki dil seçici (TR) yok: menü çevirileri henüz yapılmadı (TODO).

## 10q. Bilgisayar (Windows) yazıcıları (2026-12-04)
- Windows programında Ayarlar → Yazıcılar → **Bu Bilgisayarın Yazıcıları**: Windows'a kurulu yazıcılar (varsayılan önce, çevrimdışı, sürücü, port). **Ekle** ile SEC POS yazıcı listesine `connection = 'windows'`, `address = Windows yazıcı adı`, `device_name = bilgisayar adı` olarak eklenir; kategorilere atanabilir. **Deneme** ile ESC/POS deneme fişi (CP857 Türkçe, kes komutu) yazdırılır.
- Yerel kod: `tool/patch_windows.py` → `secpos/window` kanalına `listPrinters` (EnumPrintersW + GetDefaultPrinterW) ve `printRaw` (OpenPrinter/StartDocPrinter RAW/WritePrinter, winspool.lib). Dart: `core/platform/desktop.dart`, ESC/POS: `core/printing/escpos.dart`.
- Bilgisayar yazıcısına yalnız o bilgisayardaki program yazdırabilir. Siparişlerin otomatik yazdırılması sonraki adım.

## 10r. Bilgisayarda ortada pencere, daha sade başlıklar (2026-12-04)
- `showAppSheet`: ekran ≥900 px (Windows programı, yatay tablet) ise pencere **ortada modal** (en çok 560 px, yuvarlak köşe); telefonda alttan.
- Başlıklar küçültüldü ve inceltildi: pencere/üst çubuk başlığı 17 px, ayar bölüm başlıkları 15 px, sayfa başlığı 17 px; kalınlık 600. Poppins'te 600 ağırlığı Medium dosyasıyla eşlendi (Bold yalnız tutarlar gibi 700+ yerlerde). Tema yazı ölçüleri de küçültüldü.

## 10s. Kalem düzeltme, özel fiyat, şirket adı, sade yazılar (2026-12-04)
- **Sol menü yazıları** 13 px / 500. **Ayarlar penceresi** bilgisayarda geniş (en çok 1120 px), yan yana 7 kutu; kutu yazıları 13 px.
- **Şirket adı** yalnız SEC POS yönetimi: İşletme Ayarları'nda salt okunur; veritabanında `businesses_name_guard` tetikleyicisi (oturum açmış kullanıcı platform admin değilse ad değişmez); admin panelinde "Şirket adını değiştir" (`admin_rename_business`).
- **Hesabı Kapat** penceresi sadeleşti: kalan tutar 28 px / 600, diğer yazılar 13–15 px.
- **Gönderilmiş kalemler** (masaya tekrar girişte): kart görünümü; başta seçim kutusu, ad, "fiyat / Adet", adet kutusu (dokununca adet tuş takımı), satır toplamı (dokununca fiyat tuş takımı; patron/kasa, ödenmemiş kalem), işlemler. Sunucu: `update_order_item(p_item_id, p_quantity, p_unit_price_kurus)`; adet artışı tüm satış personeli, azalış "Adet düzeltildi" sebebiyle iptal kaydı (patron/kasa), fiyat değişimi denetim kaydına yazılır.
- **Sepette özel fiyat:** satır toplamına ya da düzenleme penceresindeki fiyata dokununca fiyat tuş takımı (virgüllü); `add_order_items` p_items.unit_price_kurus (patron/kasa; `custom_price` denetim kaydı).
- Tuş takımı ortak: `showQuantityPad`, `showPricePad`. Tüm açılır pencereler (masa taşı, kalem seç, işlemler, admin) bilgisayarda ortada.

## 10t. Kalem penceresi, giriş ekranı, sıralama düzeltmesi (2026-12-04)
- **Gönderilmiş kaleme / kalem simgesine dokununca** sepetteki gibi fotoğraflı pencere: ad, fiyat (dokun → fiyat tuş takımı; patron/kasa, ödenmemiş), − adet + (ortası adet tuş takımı), hızlı 1-5, işlemler (Servis edildi, İkram, İndirim, İptal), "Kaydet (tutar)". Satırdaki seçim kutusu, adet ve tutar dokunuşları aynen.
- **Sol menü** bilgisayarda ilk açılışta kapalı; sol üstteki düğmeyle açılır.
- **Giriş ekranı:** program her açıldığında giriş formu gelir; işletme kodu ve kullanıcı adı dolu, şifre alanında kayıtlı oturum yer tutucusu ("Giriş yap"a basmak yeter). Şifre cihazda saklanmaz: Supabase oturumu kullanılır; oturum süresi dolmuşsa şifre istenir. Kod/kullanıcı/şifre değiştirilirse normal giriş. "Başka hesapla giriş yap".
- **Sıralama hatası düzeltildi:** sıralama penceresi Flutter'ın yeni `onReorderItem` olayına geçti (eski `onReorder` + `newIndex--` yeni sürümde öğeleri yanlış yere koyuyordu). Her satıra yukarı/aşağı okları eklendi. Kategoriler, ürünler, ödeme yöntemleri, yazıcılar aynı pencereyi kullanır.

## 10u. Hesap fişi yazdırma, düz köşeler, giriş ekranı düzeltmesi (2026-12-04)
- **Hesap fişi:** masa kapanınca (son ödeme) Ayarlar > Yazıcılar > "Masa kapanınca adisyon yazıcısı"na otomatik hesap fişi (yazıcı seçilmemişse yazdırmaz). Sipariş ekranındaki **Yazdır** düğmesi o anki adisyonu yazdırır (seçili yazıcı yoksa ilk yazıcı). Fiş: işletme adı/adres/telefon, HESAP/ADİSYON, masa (Bölüm > Masa), tarih, personel, kalemler (ikram, indirim, not), TOPLAM, ödeme, kalan, alt yazı, "Mali değeri yoktur". `core/printing/print_service.dart`: Windows yazıcısı (yalnız o bilgisayar) ve ağ yazıcısı (IP:9100, her cihaz). Bluetooth/USB yok. Mutfak/bar fişi (siparişi gönderince, kategori yazıcısına) sonraki adım.
- **Düz köşeler:** tüm `BorderRadius`/`Radius` 0; AppRadius 0; tema bileşenleri (düğme, çip, kutu, pencere, alt pencere, menü) köşesiz. Yuvarlak avatar/simgeler daire kaldı. QR menü sayfası değişmedi.
- **Giriş ekranı:** `auth_gate.dart` (açılışta kayıtlı oturum olsa da giriş formu) önceki pakette eksikti; eklendi.

## 10v. Mutfak/bar fişi, yazdırma kuyruğu, kategoriye yazıcı (2026-12-04)
- **Mutfak / bar fişi:** "Siparişi gönder" ve QR siparişi "Onayla" sonrası her ürün kategorisinin yazıcısına (alt kategoride yazıcı yoksa üst kategorininki) fiyatsız fiş: yazıcı adı, büyük masa adı (Bölüm > Masa), saat, personel / "QR sipariş", büyük "adet x ürün", ekstra, not ("Siparişteki notları gizle" ayarına uyar). Yazıcısı olmayan kategori basılmaz.
- **Kategoriye yazıcı atama:** kategori ekle/düzenle penceresinde "Fiş yazıcısı" (birden çok seçilebilir); Ayarlar > Yazıcılar > Kategoriye Göre Yazıcı da aynı veriyi kullanır (`category_printers`).
- **Yazdırma kuyruğu (`print_jobs`):** cihaz yazıcıya doğrudan ulaşabiliyorsa (ağ yazıcısı ya da bu bilgisayardaki Windows yazıcısı; `printers.device_name` = bilgisayar adı) doğrudan basar; ulaşamıyorsa (ör. garson telefonu, yazıcı kasa bilgisayarında) fişi kuyruğa bırakır. "Bu cihaz otomatik yazdırmaları yönetsin" açık cihaz Realtime ile kuyruğu dinler, son 2 saatin bekleyen işlerini üstlenip (pending→printing) basar (done/failed). Hesap fişi de aynı yolu kullanır.
- **Ürünler ekranı (bilgisayar):** işlem düğmeleri sabit 44 px yükseklik, en çok 220 px genişlik (bilgisayarda 5-6 sütun, telefonda 2), yazı 13/500; kategori filtre çubuğu 56 px, haplar 13 px.

## 10w. Masaüstü programı yeni görünüm (2026-12-05, kullanıcının örnek görselleri)
- Ekran ≥1000 px (Windows programı, yatay tablet) → `DesktopRoot`; dar ekran eskisi gibi `HomeScreen`. Ortak arka plan işleri `LiveSync` (Realtime adisyon + QR isteği, bildirim, yazdırma kuyruğu).
- **Çerçeve (`desktop_frame.dart`):** pembe → mor degrade (`DeskColors`), üst çubuk: geri, "SEC POS", bölüm adı, bildirim zili (QR istek sayısı), işletme adı, bağlantı + saat, kullanıcı adı / "DEĞİŞTİR" (çıkış). Solda koyu işlem şeridi (`RailButton`), sağda koyu sekme şeridi (`SideTabs`, seçili sekme açık renk). Köşeler düz.
- **Pano:** tarih, büyük saat, açık masa sayısı ve açık hesap toplamı, bildirimler (QR istekleri), kutular: Masalar, QR İstekleri, Ürünler, Raporlar, Cariler, Ayarlar, (Admin), Tam Ekran, Kapat.
- **Masalar:** adisyon ön izleme listesi YOK (kullanıcı isteği); masa kartları ekrana yayılır (en çok 190 px kare). Sağda "Dolu masalar" + bölümler; solda Ana Sayfa, Ara, QR, Yenile. Kart: boş beyaz ("Boş"), dolu pembe (kalan tutar, açılış saati, not, QR adedi), QR isteği mavi, hesap isteği turuncu. Üstte "Masalar > Bölüm" ve "N açık masa · toplam".
- **Sipariş:** solda işlem şeridi (Taşı, Cari, Yazdır, İptal, Diğer, Yenile), adisyon paneli (400 px; alt işlem düğmeleri şeride taşındı), ortada "Menüler > Kategori" + arama + ürünler, sağda menü sekmeleri.
- **Giriş ekranı:** degrade arka plan, ışık halkaları; bilgisayarda solda marka ve özellikler, sağda beyaz form kartı; "GİRİŞ YAP" degrade düğme; kayıtlı oturum rozeti.
- Raporlar, ürünler, ayarlar gibi alt ekranlar şimdilik eski görünümde (sonraki adımda çerçeveye alınabilir).

## 10x. Kurumsal renkler: lacivert + zümrüt turkuaz (2026-12-05)
- Pembe-mor (başka bir yazılımın renkleri) bırakıldı. İki kurumsal renk: **zümrüt turkuaz #0E9F9A** (koyu #0B7F7B, açık #23C2B5; ana renk: düğmeler, seçili öğeler, rozetler, açılır pencerelerdeki ana düğme, ayarlar simgeleri, dolu masa) ve **lacivert #10284A** (koyu #0A1B33; masaüstü çerçevesi, şeritler, tema ikincil rengi).
- Masaüstü çerçevesi: lacivertten turkuaza degrade. Dolu masa turkuaz, QR isteği mavi, hesap isteği turuncu kaldı. Giriş düğmesi turkuaz→lacivert.
- Tek kaynak: `AppColors` (uygulama) ve ondan türeyen `DeskColors` (masaüstü). QR menü sayfası (müşteri) değişmedi.

## 10y. SEC ADİSYON adı, kampanyalar (happy hour), uyarı kutuları, ayar sayfaları (2026-12-05)
- **Ürün adı: SEC ADİSYON** (ekranlar, giriş, pencere başlığı, Windows dosya bilgisi, kurulum sihirbazı ve kısayollar; eski "SEC POS" kısayolları kurulumda silinir; kurulum klasörü aynı kaldı). Kod/paket adları (sec_pos, com.secpos.app) değişmedi.
- **Uyarılar:** sağ altta masa kartı gibi kare kutu (210×170, turkuaz; hata/uyarı turuncu); telefonda altta tam genişlik.
- **Masaüstü üst çubuk:** bağlantı, saat, kullanıcı ve en sağda **kapat** simgesi sağa yaslı (önceki hata: esnek işletme adı boşluğu paylaşıyordu).
- **Kampanyalar (`campaigns`):** ad, yüzde indirim (1-100), günler (Pzt-Paz), saat aralığı (ya da tüm gün; gece yarısını geçebilir), hedef: tüm ürünler / kategoriler (alt kategori dahil) / tek tek ürünler, açık-kapalı. Sunucu `campaign_price()` geçerli kampanyalardan en yüksek indirimi uygular (işletme saat dilimi). `add_order_items` (özel fiyat yoksa), `qr_order` ve `public_menu` (`campaign_price`, `campaign_name`) aynı kuralı kullanır; kalemde `order_items.campaign_id`. Ayarlar > Kampanyalar ve masaüstü panosunda Kampanyalar kutusu. Sipariş ekranında ürün kartında "fiyat · %20"; sepet kampanya fiyatıyla. QR menüde eski fiyat üstü çizili + kampanya etiketi.
- **Ayar sayfaları:** yazılar %90 (`SettingsPage` ve ayarlardan açılan diğer ekranlar `CompactText`), geniş ekranda içerik ortada en çok 1100 px. **Cari hesaplar** ve **Çalışanlar** ortak tasarımda: özet kutuları (toplam alacak, borçlu cari / rol sayıları), arama, satır kartları (`ListCard`), alt sabit düğme; cari ayrıntıda bakiye, hareket kartları, Tahsilat al / Düzenle.
- **Sipariş ekranı:** ürün adları 11,5 px / 500, fiyat 12 px.

## 10z. Ürün fotoğrafı ve sipariş ekranı ürün kartları (2026-12-05)
- **Fotoğraf yükleme:** bilgisayarda Windows dosya seçme penceresi (`file_selector`; jpg/png/webp, en çok 5 MB), telefonda galeri (800 px'e küçültülür). Ürünler ekranında her ürün kartının sağ altında fotoğraf ekle/değiştir düğmesi; ürün ve kategori düzenleme penceresinde de var.
- **Sipariş ekranı ürün kartı** (kullanıcının örnek görseli): beyaz kart, üstte fotoğraf; fotoğraf yoksa açık gri zeminde ince (Poppins Light 300) büyük baş harf; altta ürün adı (12 px / 500, sola yaslı), solda turkuaz fiyat (kampanyada eski fiyat üstü çizili, fotoğrafta "%20"), sağda stok simgesi; satışta değilse fotoğrafın üstünde koyu "Satışa Kapalı"; sepetteki adet sağ üstte. Kartlar en çok 172 px, 12 px aralık. Alt kategoriler de aynı kartla ("Kategori").
- Poppins Light (300) uygulamaya eklendi.

## 11. Otel fiyatı, hızlı sipariş, sesli uyarı, kategori raporu, rapor sıfırlama (2026-12-08, v0.17.0+19)
- **Otel fiyatı:** ürüne isteğe bağlı `menu_items.hotel_price_kurus` (Ürün düzenle > "Otel fiyatı" anahtarı). Adisyon `orders.is_hotel` + `hotel_room` (oda no, isteğe bağlı). Sipariş ekranında sol şeritte **Otel** düğmesi (açıkken vurgulu) ve "Diğer" menüsünde "Otel müşterisi"; yalnız patron/kasa. Otel adisyonunda otel fiyatı olan ürünler o fiyatla yazılır (kampanya uygulanmaz; elle fiyat yine öncelikli), otel fiyatı olmayanlar normal/kampanya fiyatı. Sonradan açılıp kapatılırsa ödenmemiş kalemler `set_order_hotel` ile yeniden fiyatlanır (elle fiyatı değişmiş kalemlere dokunulmaz; `order_items.hotel_price` işareti). Adisyon üstünde lacivert "Otel müşterisi · Oda …" şeridi, masa kartında otel simgesi, hesap fişinde "Otel müşterisi" satırı, raporda "Otel Müşterisi" toplamı.
- **Hızlı sipariş:** masasız satış. Panoda "Hızlı Sipariş" kutusu ve Masalar ekranında sol şeritte "Hızlı". Sunucu `quick_order_table()` gizli bölüm + masa oluşturur (`areas.is_quick`, `tables.is_quick`; masa listelerinde, taşıma ve QR kodlarında görünmez). Açık hızlı sipariş varsa ona devam edilir; ödenince ekran kapanır. "Taşı" ile gerçek masaya aktarılabilir.
- **Uyarılar:** sağ alttaki kutu beyaz, üstte renkli şerit (bilgi turkuaz, uyarı turuncu), koyu yazı. Windows'ta her uyarıda ses (`assets/sounds/alert.wav`, kullanıcının verdiği "positive beeps" sesinden WAV'a çevrildi). Ses `secpos/window` kanalındaki `playSound` ile (winmm PlaySound; `tool/patch_windows.py`, işaret `// SECPOS_SOUND v1`); paket eklenmedi.
- **Raporlar:** "Kategori Bazlı Satış" kartında **Ürün kategorisi** (ana kategori + altında alt kategoriler) / **Masa kategorisi** (bölüm: adisyon, ürün adedi, ciro) seçimi. Masalara göre satışta ad "Bölüm > Masa".
- **Rapor sıfırlama:** Raporlar üst çubuğunda "Sıfırla" (yalnız patron) → "Emin misiniz?" penceresi. Veri silinmez: `business_settings.report_reset_at` yazılır, `business_report` bu andan öncesini göstermez; üstte sarı şerit ve "Geri al" (`reset_reports(p_undo)`).
- Migration: `20261208100000_hotel_quick_reports.sql` (`order_summaries` görünümü yeni sütunlar için yeniden kuruldu). Yerel senaryo testleri eklendi, hepsi geçti.

## 11a. Ana sayfada yanıp sönen istekler, toplu ürün yükleme (2026-12-09, v0.17.1+20)
- **Bekleyen QR istekleri** (masaüstü pano): beyaz kart, beyaz ↔ turkuaz yanıp söner (0,7 sn), solda lacivert çizgi.
- **Toplu ürün yükleme** (admin paneli > işletme > "Toplu ürün yükle"): CSV (Excel "Farklı Kaydet > CSV"; ; , sekme ayraç; UTF-8 ya da Windows-1254). Sütunlar: kategori; ürün adı; ürün fiyatı; resim (başlık satırı adla tanınır, yoksa bu sıra). "Ana > Alt" alt kategori açar. Resim: http(s) adresi (olduğu gibi kaydedilir; uygulama ve QR menü adresi doğrudan kullanır) ya da dosya adı (seçilen resim klasöründen `<business_id>/items/` altına yüklenir). Önizlemede hatalı satırlar kırmızı, atlanır. "Örnek şablon" düğmesi. Sunucu `import_menu_items(p_business_id, p_rows)` (platform admini ya da o işletmenin patronu; en çok 2000 satır); kategori adı büyük/küçük harf duyarsız eşleşir; aynı kategoride aynı ad → fiyat (ve verildiyse resim) güncellenir. Depoda admin için yükleme/okuma kuralı eklendi. Migration `20261209100000_bulk_menu_import.sql`; testler geçti.

## 12. Abonelik + ayrı yönetim paneli (2026-12-16, v0.18.0+21)
- **Paketler:** Aylık (1), 3 Aylık (3), 6 Aylık (6), Yıllık (12 ay); `subscription_plans` (fiyatlar yönetim panelinden girilir; TODO gerçek fiyatlar). Online ödeme yok: ödeme (havale/EFT, nakit, kart, diğer) yönetim panelinden elle işlenir.
- **Kurallar:** `businesses.plan_code`, `paid_until` (boş = süresiz; eski işletmeler süresiz kalır), `subscription_note`. Ödeme kaydı (`subscription_payments`) süreyi bitişten (geçmişse bugünden) paket ayı kadar uzatır, işletmeyi "active" yapar. Bitiş + **3 gün ek süre** geçince personel veriye erişemez (`business_usable()`; `app_business_id`, `app_has_role`, `require_role` güncellendi; hata: "Abonelik süresi doldu…"). Veri silinmez; ödeme girilince hemen açılır.
- **Yönetim paneli (ayrı web sayfası):** `admin-web/` → GitHub Actions "Yönetim paneli paketle" → `Yonetim-Panel-Web` → DirectAdmin'de `yonetim.scsoftware.com.tr` (alt alan adı önerisi; TODO kullanıcı onayı). Giriş: platform admin hesabı (işletme kodu + kullanıcı adı + şifre). Sekmeler: **Pano** (toplam işletme, devam eden, 7 günde bitecek, süresi dolan, bu ay / toplam tahsilat, yaklaşanlar, son ödemeler), **İşletmeler** (filtre, arama, Ödeme al, ayrıntı: bitişi elle ayarla / süresiz yap, patron şifresi, askıya al, ödeme geçmişi; Yeni işletme + deneme günü), **Ödemeler** (liste, sil, CSV indir), **Paketler** (fiyat, satışta). Sunucu: `admin_business_list`, `admin_payments`, `admin_add_subscription`, `admin_set_paid_until`, `admin_delete_payment`, `admin_update_plan`, `admin_set_status` (hepsi `is_platform_admin`); yeni işletme ve şifre için `platform-admin` fonksiyonu.
- **Uygulama:** Ayarlar > **Aboneliğim** ve **Abonelik Faturaları** (paket, bitiş, durum, ödemeler; `my_subscription()`). Masaüstü üst çubukta bitişe ≤7 gün kala turuncu "Abonelik: N gün kaldı". Süresi dolunca giriş sonrası "Abonelik süresi doldu" ekranı. İletişim yazısı `kSubscriptionContact` (TODO telefon).
- Migration `20261216100000_subscriptions.sql`; senaryo testleri geçti.

## 12a. Toplu yüklemede Excel ve stok (2026-12-16, v0.18.1+22)
- Toplu ürün yükleme artık **.xlsx** dosyasını doğrudan okur (ilk sayfa; paket yok, `dart:io` zip açma). CSV de çalışır.
- İsteğe bağlı **stok** sütunu: yazılırsa stok takibi açılır ve stok o sayı olur (ör. 0); boşsa stoka dokunulmaz. "CategoryId" gibi kimlik sütunları başlık eşleşmesinde atlanır (başka programdan alınan dosyalar için). Migration `20261216110000_import_stock.sql`.
- Kullanıcının başka işletmeden aldığı 319 ürünlük dosya `urunler-yukleme.xlsx` olarak düzenlendi (kategori, ürün adı, ürün fiyatı, stok = 0; 36 kategori; fazla boşluklar temizlendi; 16 ürünün fiyatı 0). Yerel veritabanında denendi: 319 ürün oluştu, ikinci yüklemede 319 güncellendi.

## 12b. QR menü içeriği: kategori/ürün bazında göster-gizle (2026-12-16, v0.19.0+23)
- `menu_categories.show_in_qr`, `menu_items.show_in_qr` (varsayılan açık; mevcut menüler değişmez). Kategori kapalıysa içindeki ürünler ve alt kategoriler QR menüde görünmez (`qr_item_visible`). `public_menu` (kategoriler, ürünler, "en çok tercih edilenler") ve `qr_order` (gizli ürün sipariş edilemez) bu kurala uyar. Adisyonda (garson/kasa) her şey görünür.
- **QR Menü İçeriği** ekranı (Ürünler > "QR Menü İçeriği"; Ayarlar > QR Menü > "QR menü içeriği"): kategori anahtarları, açılınca alt kategori ve ürün anahtarları, kategori içi "Ürünleri göster/kaldır", en üstte "Tümünü göster / Tümünü kaldır" (onaylı), ürün arama, "QR menüde X / Y ürün". Sunucu `set_qr_visibility(p_category_ids, p_item_ids, p_show)` (patron). Ürün kartında "QR menüde yok".
- Toplu yüklemede "Yeni ürünler QR menüde görünsün" kutusu (varsayılan kapalı): yeni ürün ve yeni kategoriler buna göre açılır. Migration `20261216120000_qr_visibility.sql`; testler geçti.
