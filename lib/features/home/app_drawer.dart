import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../admin/admin_screen.dart';
import '../auth/session.dart';
import '../management/customer_accounts_screen.dart';
import '../reports/reports_screen.dart';
import '../settings/delete_account.dart';
import '../settings/settings_sheet.dart';

/// Sol üstteki menü. Yönetim bölümü yalnız patrona görünür.
class AppDrawer extends ConsumerWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(staffSessionProvider).value;
    final isPlatformAdmin = ref.watch(isPlatformAdminProvider).value ?? false;
    final theme = Theme.of(context);

    void open(Widget screen) {
      Navigator.of(context)
        ..pop()
        ..push(MaterialPageRoute<void>(builder: (_) => screen));
    }

    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            ListTile(
              title: Text(
                session?.businessName ?? 'SEC POS',
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                session == null ? '' : '${session.fullName} · ${session.role.label}',
              ),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.table_restaurant_outlined),
              title: const Text('Masalar'),
              onTap: () => Navigator.of(context).pop(),
            ),
            if (session != null && session.canTakePayment)
              ListTile(
                leading: const Icon(Icons.bar_chart_rounded),
                title: const Text('Raporlar'),
                onTap: () => open(const ReportsScreen()),
              ),
            if (session != null && session.canTakePayment)
              ListTile(
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: const Text('Cari hesaplar'),
                onTap: () => open(const CustomerAccountsScreen()),
              ),
            if (session != null && session.role == StaffRole.owner)
              ListTile(
                leading: const Icon(Icons.settings_outlined),
                title: const Text('Ayarlar'),
                onTap: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  showSettingsSheet(navigator.context);
                },
              ),
            if (session != null && session.role != StaffRole.owner)
              ListTile(
                leading: const Icon(Icons.person_remove_outlined),
                title: const Text('Hesabımı sil'),
                onTap: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  startDeleteAccount(navigator.context, session);
                },
              ),
            if (isPlatformAdmin) ...[
              const Divider(),
              ListTile(
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: const Text('Admin paneli'),
                subtitle: const Text('İşletmeler'),
                onTap: () => open(const AdminScreen()),
              ),
            ],
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Çıkış yap'),
              onTap: () async {
                Navigator.of(context).popUntil((route) => route.isFirst);
                await signOut();
              },
            ),
          ],
        ),
      ),
    );
  }
}
