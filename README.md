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
| `codemagic.yaml` | iOS TestFlight + Android Play iç test |

## Yerelde çalıştırma (Flutter kuruluysa)

```
flutter pub get
flutter run --dart-define-from-file=env/example.json
```

## Codemagic kurulumu

Ayrıntılı adımlar ayrı bir talimatla verilecek. `codemagic.yaml` şu adları bekler:

| Codemagic'teki ad | Ne |
|---|---|
| Integration `SEC POS ASC` | App Store Connect API anahtarı |
| iOS signing | `com.secpos.app` için App Store sertifikası + profil |
| Android keystore `secpos_upload` | Play yükleme anahtarı |
| Group `google_play` → `GCLOUD_SERVICE_ACCOUNT_CREDENTIALS` | Play servis hesabı JSON'u |
| Group `secpos_env` → `ENV_JSON` | `env/example.json` biçiminde gerçek ayarlar (boşsa örnek kullanılır) |
| `APP_STORE_APPLE_ID` (codemagic.yaml içinde TODO) | App Store Connect'teki uygulamanın Apple ID numarası |

Not: Google Play'e **ilk** AAB elle yüklenmelidir; sonrasını Codemagic yapar.
