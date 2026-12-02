/// Derleme anında verilen ayarlar:
/// `flutter run --dart-define-from-file=env/dev.json`
///
/// Gizli değerler repoya girmez. `env/example.json` dışındaki
/// `env/*.json` dosyaları .gitignore'dadır.
abstract final class Env {
  static const String appEnv = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'dev',
  );
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );

  static bool get isProduction => appEnv == 'prod';
}
