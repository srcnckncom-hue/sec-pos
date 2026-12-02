# SEC POS

Kafe ve restoranlar için QR menü, garson çağırma ve adisyon sistemi.
Proje belgesi: [`docs/MASA_ERDEK_BASLANGIC.md`](docs/MASA_ERDEK_BASLANGIC.md)

- Paket kimliği: `com.secpos.app` (iOS + Android)
- Flutter + Riverpod 3, Supabase (adım 2'de eklenecek)
- Para her yerde **kuruş cinsinden tam sayı** (`lib/core/money/money.dart`)

## Klasörler

| Yol | İçerik |
|---|---|
| `lib/core/theme/` | Tasarım sistemi: renkler, boşluklar, tema, durum renkleri |
| `lib/core/money/` | Kuruş ↔ ekran gösterimi |
| `lib/core/config/` | `--dart-define-from-file` ile gelen ayarlar |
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
