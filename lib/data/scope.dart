import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/session.dart';

/// Giriş yapan personelin işletmesi.
///
/// Tüm veri sağlayıcıları bunu izler: başka bir işletmeyle (ya da başka
/// bir kullanıcıyla) giriş yapılınca listeler, menü, masalar ve raporlar
/// hafızadan atılıp yeni işletme için sıfırdan yüklenir. Sorgulara ayrıca
/// `business_id` filtresi eklenir (sunucudaki RLS kuralına ek güvence).
Future<String> currentBusinessId(Ref ref) async {
  final session = await ref.watch(staffSessionProvider.future);
  if (session == null) throw StateError('Oturum yok');
  return session.businessId;
}
