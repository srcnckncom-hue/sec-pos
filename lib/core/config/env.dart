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

  /// Masa QR kodlarının açtığı adresin başı; sonuna masa kodu eklenir.
  /// TODO(alan adı): Kesin alan adı belirlenince ENV_JSON'a QR_BASE_URL yazılır.
  /// Basılan QR'lar bu adrese bağlı olduğundan alan adı sonradan değişmemeli.
  static const String qrBaseUrl = String.fromEnvironment(
    'QR_BASE_URL',
    defaultValue: 'https://secpos.app/m',
  );

  static bool get isProduction => appEnv == 'prod';

  static bool get isConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
