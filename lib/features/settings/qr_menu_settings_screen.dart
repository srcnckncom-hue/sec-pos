import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/async_view.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/settings_data.dart';
import '../auth/session.dart';
import '../management/qr_codes_screen.dart';
import 'settings_widgets.dart';

/// QR menü ayarları: müşterinin QR'dan sipariş vermesi ve garson çağırması
/// açılıp kapatılır. Değişiklik hemen kaydedilir, menü sayfası anında uyar.
class QrMenuSettingsScreen extends ConsumerWidget {
  const QrMenuSettingsScreen({super.key});

  Future<void> _save(BuildContext context, WidgetRef ref, Map<String, Object?> values, String message) async {
    final businessId = ref.read(staffSessionProvider).requireValue!.businessId;
    final ok = await runAction(context, () => saveBusinessSettings(businessId, values), success: message);
    if (ok) ref.invalidate(businessSettingsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(businessSettingsProvider);
    final s = settings.value;
    if (s == null) {
      return Scaffold(
        body: SafeArea(
          child: AsyncView<BusinessSettings>(
            value: settings,
            onRetry: () => ref.invalidate(businessSettingsProvider),
            builder: (_) => const SizedBox.shrink(),
          ),
        ),
      );
    }
    return SettingsPage(
        title: 'QR Menü',
        icon: Icons.qr_code_2_rounded,
        children: [
          const InfoBanner(
            text: 'Müşteri masadaki QR kodunu okutunca menüyü görür. Aşağıdakiler açıksa '
                'menü sayfasının altında düğmeleri çıkar. Masasız (işletme) QR\'da yalnız menü görünür.',
          ),
          SettingsSection(
            title: 'Müşteri işlemleri',
            icon: Icons.touch_app_rounded,
            children: [
              ToggleRow(
                label: 'Garson çağırma ve hesap isteme',
                subtitle: 'İstek ana ekrandaki zil simgesine ve masa kartına düşer.',
                value: s.qrWaiterCallEnabled,
                onChanged: (v) => _save(context, ref, {'qr_waiter_call_enabled': v},
                    v ? 'Garson çağırma açıldı' : 'Garson çağırma kapatıldı'),
              ),
              ToggleRow(
                label: 'QR\'dan sipariş verme',
                subtitle: 'Sipariş personel onaylayınca masanın adisyonuna eklenir.',
                value: s.qrOrderingEnabled,
                onChanged: (v) => _save(context, ref, {'qr_ordering_enabled': v},
                    v ? 'QR sipariş açıldı' : 'QR sipariş kapatıldı'),
              ),
            ],
          ),
          SettingsSection(
            title: 'QR kodları',
            icon: Icons.download_rounded,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.qr_code_2_rounded),
                title: const Text('Masa QR kodlarını aç'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const QrCodesScreen()),
                ),
              ),
            ],
          ),
        ],
    );
  }
}
