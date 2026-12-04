import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/supabase/supabase.dart';
import '../../data/models.dart';

/// Personel e-postası hiç kullanılmaz (posta gönderilmez); yalnız giriş kimliğidir.
/// Sunucudaki karşılığı: supabase/functions/_shared/util.ts > staffEmail
String staffEmail(String username, String businessCode) =>
    '$username@$businessCode.secpos.app';

/// Oturumdaki kullanıcının kimliği; çıkışta null.
final authUserIdProvider = StreamProvider<String?>((ref) async* {
  final auth = supabase.auth;
  yield auth.currentUser?.id;
  await for (final state in auth.onAuthStateChange) {
    yield state.session?.user.id;
  }
});

/// Giriş yapan personel + işletme. Personel silinmiş/pasifse null.
final staffSessionProvider = FutureProvider<StaffSession?>((ref) async {
  final userId = await ref.watch(authUserIdProvider.future);
  if (userId == null) return null;
  final row = await supabase
      .from('staff')
      .select('id, business_id, username, full_name, role, businesses(code, name)')
      .eq('user_id', userId)
      .eq('active', true)
      .maybeSingle();
  return row == null ? null : StaffSession.fromRow(row);
});

const _lastBusinessCodeKey = 'last_business_code';
const _lastUsernameKey = 'last_username';

Future<String?> loadLastBusinessCode() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString(_lastBusinessCodeKey);
}

Future<String?> loadLastUsername() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString(_lastUsernameKey);
}

Future<void> signIn({
  required String businessCode,
  required String username,
  required String password,
}) async {
  await supabase.auth.signInWithPassword(
    email: staffEmail(username, businessCode),
    password: password,
  );
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_lastBusinessCodeKey, businessCode);
  await prefs.setString(_lastUsernameKey, username);
}

Future<void> signOut() => supabase.auth.signOut();

/// SEC POS yöneticisi mi (admin paneli görünür)?
final isPlatformAdminProvider = FutureProvider<bool>((ref) async {
  final userId = await ref.watch(authUserIdProvider.future);
  if (userId == null) return false;
  final result = await supabase.rpc('is_platform_admin');
  return result as bool? ?? false;
});


/// Program açıldığında kayıtlı oturum olsa bile önce giriş ekranı gelir;
/// "Giriş yap" ile bu çalışma boyunca açılır (şifre tekrar sorulmaz).
class SessionUnlocked extends Notifier<bool> {
  @override
  bool build() => false;

  void unlock() => state = true;
  void lock() => state = false;
}

final sessionUnlockedProvider = NotifierProvider<SessionUnlocked, bool>(SessionUnlocked.new);
