import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/desktop.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../data/models.dart';
import '../admin/admin_screen.dart';
import '../auth/session.dart';
import '../management/customer_accounts_screen.dart';
import '../reports/reports_screen.dart';
import '../settings/delete_account.dart';
import '../settings/settings_sheet.dart';

/// Geniş ekranda (masaüstü, yatay tablet) menü solda sabit durur.
bool useSideMenu(BuildContext context) => MediaQuery.sizeOf(context).width >= 1000;

/// Telefonda sol üstten açılan menü.
class AppDrawer extends StatelessWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context) => const Drawer(child: AppMenu(permanent: false));
}

/// Menü içeriği. [permanent] ise solda sabit panel (masaüstü), değilse çekmece.
/// Yönetim bölümü yalnız patrona görünür.
class AppMenu extends ConsumerWidget {
  const AppMenu({super.key, required this.permanent});

  final bool permanent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(staffSessionProvider).value;
    final isPlatformAdmin = ref.watch(isPlatformAdminProvider).value ?? false;
    final name = session?.businessName ?? 'SEC POS';

    /// Çekmece ise önce kapatır, sonra [action]'ı ana ekranın bağlamıyla çalıştırır.
    void run(void Function(BuildContext context) action) {
      final navigator = Navigator.of(context);
      if (!permanent) navigator.pop();
      action(navigator.context);
    }

    void open(Widget screen) =>
        run((c) => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => screen)));

    final items = <Widget>[
      _MenuTile(icon: Icons.table_restaurant_rounded, label: 'Masalar', selected: true, onTap: () {
        if (!permanent) Navigator.of(context).pop();
      }),
      if (session != null && session.canTakePayment)
        _MenuTile(icon: Icons.bar_chart_rounded, label: 'Raporlar', onTap: () => open(const ReportsScreen())),
      if (session != null && session.canTakePayment)
        _MenuTile(
          icon: Icons.account_balance_wallet_outlined,
          label: 'Cari hesaplar',
          onTap: () => open(const CustomerAccountsScreen()),
        ),
      if (session != null && session.role == StaffRole.owner)
        _MenuTile(icon: Icons.settings_outlined, label: 'Ayarlar', onTap: () => run(showSettingsSheet)),
      if (session != null && session.role != StaffRole.owner)
        _MenuTile(
          icon: Icons.person_remove_outlined,
          label: 'Hesabımı sil',
          onTap: () => run((c) => startDeleteAccount(c, session)),
        ),
      if (isPlatformAdmin)
        _MenuTile(
          icon: Icons.admin_panel_settings_outlined,
          label: 'Admin paneli',
          onTap: () => open(const AdminScreen()),
        ),
    ];

    final bottom = <Widget>[
      if (isDesktop) ...[
        _MenuTile(icon: Icons.fullscreen_rounded, label: 'Tam ekran (F11)', onTap: toggleFullScreen),
        _MenuTile(icon: Icons.power_settings_new_rounded, label: 'Programı kapat', onTap: closeProgram),
      ],
      _MenuTile(
        icon: Icons.logout_rounded,
        label: 'Çıkış yap',
        danger: true,
        onTap: () async {
          Navigator.of(context).popUntil((route) => route.isFirst);
          await signOut();
        },
      ),
    ];

    return Material(
      color: Colors.white,
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.md),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: AppColors.orangeGradient,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      name.isEmpty ? 'S' : name[0].toUpperCase(),
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                        if (session != null)
                          Text('${session.fullName} · ${session.role.label}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: AppColors.muted, fontSize: 12, fontWeight: FontWeight.w500)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: items,
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(children: bottom),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? AppColors.red : (selected ? AppColors.primaryDeep : AppColors.ink);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? AppColors.primary.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 13),
            child: Row(
              children: [
                Icon(icon, color: color, size: 22),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(label,
                      style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w500)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
