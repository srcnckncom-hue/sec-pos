# SEC POS

Kafe ve restoranlar için QR menü, garson çağırma ve adisyon sistemi.
Proje belgesi: [`docs/MASA_ERDEK_BASLANGIC.md`](docs/MASA_ERDEK_BASLANGIC.md)

- Paket kimliği: `com.secpos.app` (iOS + Android)
- Flutter + Riverpod 3, Supabase (Auth + Postgres + Edge Functions)
- Para her yerde **kuruş cinsinden tam sayı** (`lib/core/money/money.dart`)

## Klasörler

| Yol | İçerik |
|---|---|
| `lib/core/theme/` | Tasarım sistemi: renkler, boşluklar, tema, durum renkleri |
| `lib/core/money/` | Kuruş ↔ ekran gösterimi |
| `lib/core/config/` | `--dart-define-from-file` ile gelen ayarlar |
| `lib/data/` | Veri modelleri ve okuma sağlayıcıları |
| `lib/features/auth/` | Giriş (işletme kodu + kullanıcı adı + şifre), işletme kaydı |
| `lib/features/home/` | Ana ekran (açık masalar + bölüm sekmeleri), sol menü |
| `lib/features/management/` | Bölüm/masa, ürün/kategori, personel, ödeme yöntemi, cari |
| `lib/features/order/` | Masa içi: sipariş, ödeme, kalem seçerek ödeme, taşıma, ayırma, not |
| `lib/features/reports/` | Raporlar (business_report RPC) |
| `lib/features/admin/` | Admin paneli (yalnız platform yöneticisi): işletme ekle, şifre, askıya al |
| `supabase/migrations/` | Veritabanı şeması, RLS, RPC'ler |
| `supabase/functions/` | `platform-admin`, `staff-admin`, `register-business` (kapalı) |
| `supabase/tests/` | Şema senaryo testleri (CI'da PostgreSQL üzerinde çalışır) |
| `.github/workflows/supabase-deploy.yml` | Şema + fonksiyonları Supabase'e gönderir |
| `.github/workflows/ios-upload-only.yml` | Derlenmiş IPA'yı yeniden derlemeden TestFlight'a gönderir |
| `lib/features/` | Ekranlar (özellik başına bir klasör) |
| `env/example.json` | Ayar şablonu. Gerçek `env/*.json` dosyaları repoya girmez |
| `.github/workflows/ci.yml` | Her push'ta analiz + test |
| `.github/workflows/bootstrap-platforms.yml` | Tek seferlik: android/ ve ios/ klasörlerini üretir |
| `.github/workflows/ios-testflight.yml` | iOS derle + TestFlight'a yükle (elle başlatılır) |

## Yerelde çalıştırma (Flutter kuruluysa)

```
flutter pub get
flutter run --dart-define-from-file=env/example.json
```

## Supabase

- Giriş: personel e-postası `kullanici@isletme-kodu.secpos.app` biçiminde
  sunucuda üretilir; kullanıcı yalnız işletme kodu + kullanıcı adı + şifre görür.
- Roller: `owner` (Patron), `cashier` (Kasa), `waiter` (Garson), `kitchen` (Mutfak/Bar).
- Adisyon ve ödeme yazma işlemleri yalnız RPC'lerle yapılır (`open_order`,
  `add_order_items`, `add_payment`, `split_order`, `move_order` ...).
- Silme işlemleri geçmiş bozulmasın diye `active=false` yapar.

GitHub secrets: `SUPABASE_ACCESS_TOKEN`, `SUPABASE_PROJECT_REF`, `SUPABASE_DB_PASSWORD`.
`ENV_JSON` içine `SUPABASE_URL` ve `SUPABASE_ANON_KEY` (publishable key) yazılır.

### Platform yöneticisi (admin paneli)

İşletmeler uygulamadan kayıt olmaz. Admin paneli yalnız `platform_admins`
tablosundaki kullanıcılara görünür. Yönetici eklemek için Supabase > SQL Editor:

```sql
insert into public.platform_admins (user_id)
select s.user_id from public.staff s
join public.businesses b on b.id = s.business_id
where b.code = 'ISLETME-KODU' and s.username = 'KULLANICI-ADI';
```

## iOS TestFlight (GitHub Actions)

GitHub > Actions > **iOS TestFlight** > Run workflow.
Repo **Settings > Secrets and variables > Actions** altında şu secret'lar olmalı:

| Secret | Ne |
|---|---|
| `APP_STORE_CONNECT_ISSUER_ID` | App Store Connect API Issuer ID |
| `APP_STORE_CONNECT_KEY_IDENTIFIER` | App Store Connect API Key ID |
| `APP_STORE_CONNECT_PRIVATE_KEY` | `.p8` dosyasının tüm içeriği |
| `CERTIFICATE_PRIVATE_KEY` | Dağıtım sertifikası RSA anahtarı (`ssh-keygen` ile üretilir) |
| `ENV_JSON` | `env/example.json` biçiminde gerçek ayarlar (boş olabilir) |

Build numarası GitHub çalıştırma numarasıdır, her derlemede artar.
