import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../admin/admin_screen.dart';
import '../auth/session.dart';
import '../management/areas_tables_screen.dart';
import '../management/customer_accounts_screen.dart';
import '../management/menu_screen.dart';
import '../management/payment_methods_screen.dart';
import '../management/staff_screen.dart';
import '../reports/reports_screen.dart';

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
            if (session != null && session.role == StaffRole.owner) ...[
              const Divider(),
              const _SectionTitle('Yönetim'),
              ListTile(
                leading: const Icon(Icons.grid_view_outlined),
                title: const Text('Bölümler ve masalar'),
                onTap: () => open(const AreasTablesScreen()),
              ),
              ListTile(
                leading: const Icon(Icons.restaurant_menu_outlined),
                title: const Text('Kategoriler ve ürünler'),
                onTap: () => open(const MenuScreen()),
              ),
              ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: const Text('Personel'),
                onTap: () => open(const StaffScreen()),
              ),
              ListTile(
                leading: const Icon(Icons.payments_outlined),
                title: const Text('Ödeme yöntemleri'),
                onTap: () => open(const PaymentMethodsScreen()),
              ),
            ],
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

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text(
        text.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.outline,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}
