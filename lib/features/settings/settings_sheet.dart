import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/dialogs.dart';
import '../auth/session.dart';
import '../management/areas_tables_screen.dart';
import '../management/qr_codes_screen.dart';
import 'business_settings_screen.dart';
import 'campaigns_screen.dart';
import 'settings_widgets.dart';
import 'delete_account.dart';
import 'printers_screen.dart';
import 'subscription_screen.dart';
import 'qr_menu_settings_screen.dart';
import '../management/customer_accounts_screen.dart';
import '../management/menu_screen.dart';
import '../management/payment_methods_screen.dart';
import '../management/staff_screen.dart';

/// Sol menü > Ayarlar: alttan açılan ızgara. Henüz yapılmamış bölümler
/// "Yakında" olarak görünür.
Future<void> showSettingsSheet(BuildContext context) {
  // Bilgisayarda geniş pencere: yan yana 7 kutu.
  return showAppSheet<void>(context: context, maxWidth: 1120, builder: (_) => const _SettingsSheet());
}

class _Item {
  const _Item(this.label, this.icon, [this.open]) : danger = false;

  const _Item.named(this.label, this.icon, this.open, {this.danger = false});

  final String label;
  final IconData icon;
  final bool danger;

  /// null ise "Yakında".
  final void Function(BuildContext context, WidgetRef ref)? open;
}

void _push(BuildContext context, Widget screen) {
  final navigator = Navigator.of(context);
  navigator
    ..pop()
    ..push(MaterialPageRoute<void>(builder: (_) => CompactText(child: screen)));
}

final List<_Item> _items = [
  _Item('Aboneliğim', Icons.schedule_rounded, (c, _) => _push(c, const SubscriptionScreen())),
  _Item('İşletme Ayarları', Icons.apartment_rounded, (c, _) => _push(c, const BusinessSettingsScreen())),
  _Item('Abonelik Faturaları', Icons.receipt_long_rounded, (c, _) => _push(c, const SubscriptionScreen())),
  const _Item('Genel Ayarlar', Icons.notifications_rounded),
  const _Item('Adisyonda Döviz', Icons.currency_exchange_rounded),
  _Item('Yazıcılar', Icons.print_rounded, (c, _) => _push(c, const PrintersScreen())),
  _Item('Ürünler', Icons.inventory_2_rounded, (c, _) => _push(c, const MenuScreen())),
  _Item('Ödeme Yöntemleri', Icons.credit_card_rounded, (c, _) => _push(c, const PaymentMethodsScreen())),
  _Item('Çalışanlar - Kullanıcılar', Icons.groups_rounded, (c, _) => _push(c, const StaffScreen())),
  _Item('Oturma Düzeni', Icons.grid_view_rounded, (c, _) => _push(c, const AreasTablesScreen())),
  _Item('Masa QR Kodları', Icons.qr_code_2_rounded, (c, _) => _push(c, const QrCodesScreen())),
  _Item('QR Menü', Icons.phone_iphone_rounded, (c, _) => _push(c, const QrMenuSettingsScreen())),
  _Item('Cari Hesaplar', Icons.account_balance_wallet_rounded,
      (c, _) => _push(c, const CustomerAccountsScreen())),
  _Item('Kampanyalar', Icons.sell_rounded, (c, _) => _push(c, const CampaignsScreen())),
  const _Item('Tedarikçiler - Reçete Malzemeler', Icons.local_shipping_rounded),
  const _Item('Ek Ekran Ayarları', Icons.desktop_windows_rounded),
  const _Item('Entegrasyon', Icons.extension_rounded),
  const _Item('Eklentiler', Icons.power_rounded),
  _Item.named('Hesabı Sil', Icons.delete_forever_rounded, (c, r) {
    final session = r.read(staffSessionProvider).value;
    if (session != null) startDeleteAccount(c, session);
  }, danger: true),
];

class _SettingsSheet extends ConsumerWidget {
  const _SettingsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.lg, AppSpacing.md),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Ayarlar',
                    style: theme.textTheme.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                ),
                SheetCloseButton(onPressed: () => Navigator.of(context).pop()),
              ],
            ),
          ),
          Flexible(
            child: GridView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
              gridDelegate: useCenteredDialogs(context)
                  ? const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      mainAxisSpacing: AppSpacing.md,
                      crossAxisSpacing: AppSpacing.md,
                      childAspectRatio: 1,
                    )
                  : const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 160,
                      mainAxisSpacing: AppSpacing.md,
                      crossAxisSpacing: AppSpacing.md,
                      childAspectRatio: 0.95,
                    ),
              itemCount: _items.length,
              itemBuilder: (context, index) => _Tile(item: _items[index]),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tile extends ConsumerStatefulWidget {
  const _Tile({required this.item});

  final _Item item;

  @override
  ConsumerState<_Tile> createState() => _TileState();
}

class _TileState extends ConsumerState<_Tile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final enabled = item.open != null;
    final active = _pressed && enabled;

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: () {
        setState(() => _pressed = false);
        if (enabled) {
          item.open!(context, ref);
        } else {
          showMessage(context, '${item.label}: yakında');
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: active ? AppColors.primary.withValues(alpha: 0.10) : AppColors.background.withValues(alpha: 0.6),
          borderRadius: BorderRadius.zero,
          border: Border.all(color: active ? AppColors.primary : AppColors.border, width: active ? 2 : 1.5),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: active ? null : AppColors.chip,
                gradient: active ? AppColors.orangeGradient : null,
                borderRadius: BorderRadius.zero,
                boxShadow: active ? AppColors.orangeGlow : null,
              ),
              child: Icon(
                item.icon,
                size: 26,
                color: active
                    ? Colors.white
                    : item.danger
                        ? AppColors.red
                        : (enabled ? AppColors.ink : AppColors.muted),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              item.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.15,
                color: active
                    ? AppColors.primaryDeep
                    : item.danger
                        ? AppColors.red
                        : (enabled ? AppColors.ink : AppColors.muted),
                fontWeight: FontWeight.w500,
              ),
            ),
            if (!enabled)
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Text('Yakında', style: TextStyle(fontSize: 11, color: AppColors.muted)),
              ),
          ],
        ),
      ),
    );
  }
}
