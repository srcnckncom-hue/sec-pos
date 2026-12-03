/// Derleme anında verilen ayarlar:
/// `flutter run --dart-define-from-file=env/dev.json`
///
/// Gizli değerler repoya girmez. `env/example.json` dışındaki
/// `env/*.json` dosyaları .gitignore'dadır. CI'da ENV_JSON secret'ından gelir.
abstract final class Env {
  static const String appEnv = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'dev',
  );
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// Supabase "publishable" (eski adıyla anon) anahtarı. Uygulamada
  /// bulunması güvenlidir; veriyi RLS kuralları korur.
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );

  /// QR adresinin başı: sonuna işletme kodu ve masa kodu eklenir.
  /// QR menü adresi (03.12.2026 kararı). Basılan QR'lar bu adrese bağlı;
  /// değişirse eski adres yeni adrese yönlendirilmeli.
  static const String qrBaseUrl = String.fromEnvironment(
    'QR_BASE_URL',
    defaultValue: 'https://qr.scsoftware.com.tr',
  );

  static bool get isProduction => appEnv == 'prod';

  static bool get isConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
