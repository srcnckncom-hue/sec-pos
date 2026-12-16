import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../desktop/desktop_root.dart';
import '../home/home_screen.dart';
import '../settings/subscription_screen.dart';
import 'login_screen.dart';
import 'session.dart';

/// Oturum yoksa giriş, varsa ana ekran.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(authUserIdProvider);
    return AsyncView<String?>(
      value: userId,
      builder: (id) {
        if (id == null) return const LoginScreen();
        // Kayıtlı oturum: önce giriş ekranı (tek dokunuşla devam).
        if (!ref.watch(sessionUnlockedProvider)) return const LoginScreen(resume: true);
        final session = ref.watch(staffSessionProvider);
        return Scaffold(
          body: AsyncView(
            value: session,
            onRetry: () => ref.invalidate(staffSessionProvider),
            builder: (staff) {
              if (staff == null) return const _NoStaffAccess();
              // Geniş ekran (Windows programı, yatay tablet): masaüstü düzeni.
              return MediaQuery.sizeOf(context).width >= 1000 ? const DesktopRoot() : const HomeScreen();
            },
          ),
        );
      },
    );
  }
}

class _NoStaffAccess extends ConsumerWidget {
  const _NoStaffAccess();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Abonelik süresi dolduysa nedeni ve bitiş tarihi gösterilir.
    final sub = ref.watch(mySubscriptionProvider).value;
    if (sub != null && sub.expired) return SubscriptionExpiredView(info: sub);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Giriş yapılamıyor: personel kaydı silinmiş ya da işletme hesabı askıya alınmış.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(onPressed: signOut, child: const Text('Çıkış yap')),
          ],
        ),
      ),
    );
  }
}
