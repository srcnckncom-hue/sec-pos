import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/async_view.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/settings_data.dart';
import '../auth/session.dart';
import '../management/qr_codes_screen.dart';
import '../management/qr_visibility_screen.dart';
import 'settings_widgets.dart';

/// QR menü ayarları: müşterinin QR'dan sipariş vermesi ve garson çağırması
/// (anında kaydedilir) + menüde görünen işletme bilgileri (Kaydet ile).
class QrMenuSettingsScreen extends ConsumerWidget {
  const QrMenuSettingsScreen({super.key});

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
    return _QrMenuSettingsForm(initial: s);
  }
}

class _QrMenuSettingsForm extends ConsumerStatefulWidget {
  const _QrMenuSettingsForm({required this.initial});

  final BusinessSettings initial;

  @override
  ConsumerState<_QrMenuSettingsForm> createState() => _QrMenuSettingsFormState();
}

class _QrMenuSettingsFormState extends ConsumerState<_QrMenuSettingsForm> {
  late final _wifiName = TextEditingController(text: widget.initial.qrWifiName ?? '');
  late final _wifiPassword = TextEditingController(text: widget.initial.qrWifiPassword ?? '');
  late final _address = TextEditingController(text: widget.initial.qrAddress ?? '');
  late final _phone = TextEditingController(text: widget.initial.qrPhone ?? '');
  late final _email = TextEditingController(text: widget.initial.qrEmail ?? '');
  bool _busy = false;

  String get _businessId => ref.read(staffSessionProvider).requireValue!.businessId;

  @override
  void dispose() {
    for (final c in [_wifiName, _wifiPassword, _address, _phone, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _toggle(Map<String, Object?> values, String message) async {
    final ok = await runAction(context, () => saveBusinessSettings(_businessId, values), success: message);
    if (ok) ref.invalidate(businessSettingsProvider);
  }

  /// Adres ve telefon boşsa İşletme Ayarları'ndakini getirir.
  Future<void> _fillFromBusiness() async {
    final info = await ref.read(businessProvider.future);
    if (!mounted) return;
    setState(() {
      final address = [info.address, info.district, info.city].whereType<String>().where((e) => e.trim().isNotEmpty);
      if (_address.text.trim().isEmpty) _address.text = address.join(', ');
      if (_phone.text.trim().isEmpty) _phone.text = info.phone ?? '';
    });
  }

  Future<void> _save() async {
    final email = _email.text.trim();
    if (email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      showMessage(context, 'E-posta adresini kontrol edin');
      return;
    }
    String? v(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    setState(() => _busy = true);
    final ok = await runAction(
      context,
      () => saveBusinessSettings(_businessId, {
        'qr_wifi_name': v(_wifiName),
        'qr_wifi_password': v(_wifiPassword),
        'qr_address': v(_address),
        'qr_phone': v(_phone),
        'qr_email': email.isEmpty ? null : email,
      }),
      success: 'QR menü bilgileri kaydedildi',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) ref.invalidate(businessSettingsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(businessSettingsProvider).value ?? widget.initial;
    return SettingsPage(
      title: 'QR Menü',
      icon: Icons.qr_code_2_rounded,
      bottom: SaveButton(onPressed: _save, busy: _busy, label: 'Bilgileri kaydet'),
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
              subtitle: 'İstek ana ekrandaki "QR" sekmesine ve masa kartına düşer.',
              value: s.qrWaiterCallEnabled,
              onChanged: (v) => _toggle({'qr_waiter_call_enabled': v},
                  v ? 'Garson çağırma açıldı' : 'Garson çağırma kapatıldı'),
            ),
            ToggleRow(
              label: 'QR\'dan sipariş verme',
              subtitle: 'Sipariş "QR" sekmesine düşer; onaylanınca masaya yazılır.',
              value: s.qrOrderingEnabled,
              onChanged: (v) => _toggle({'qr_ordering_enabled': v},
                  v ? 'QR sipariş açıldı' : 'QR sipariş kapatıldı'),
            ),
          ],
        ),
        SettingsSection(
          title: 'Menüde görünen bilgiler',
          icon: Icons.info_outline_rounded,
          trailing: TextButton(onPressed: _fillFromBusiness, child: const Text('İşletmeden doldur')),
          children: [
            LabeledField(label: 'Wi-Fi adı', controller: _wifiName, hint: 'ör. LimanCafe_Misafir'),
            LabeledField(label: 'Wi-Fi şifresi', controller: _wifiPassword),
            LabeledField(label: 'Adres', controller: _address, maxLines: 2),
            LabeledField(label: 'Telefon', controller: _phone, keyboardType: TextInputType.phone),
            LabeledField(label: 'E-posta', controller: _email, keyboardType: TextInputType.emailAddress),
          ],
        ),
        SettingsSection(
          title: 'QR kodları',
          icon: Icons.download_rounded,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.checklist_rounded),
              title: const Text('QR menü içeriği'),
              subtitle: const Text('Hangi kategori ve ürünler QR menüde görünsün'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const QrVisibilityScreen()),
              ),
            ),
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
