import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/supabase.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/settings_data.dart';
import '../auth/session.dart';
import 'settings_widgets.dart';

/// İşletme Ayarları: şirket/yetkili adı, para birimi, kapanış saati, adres.
class BusinessSettingsScreen extends ConsumerWidget {
  const BusinessSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final business = ref.watch(businessProvider);
    return Material(
      color: AppColors.background,
      child: AsyncView<BusinessInfo>(
        value: business,
        onRetry: () => ref.invalidate(businessProvider),
        builder: (info) => _Form(info: info),
      ),
    );
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.info});

  final BusinessInfo info;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final _name = TextEditingController(text: widget.info.name);
  late final _contact = TextEditingController(text: widget.info.contactName ?? '');
  late final _country = TextEditingController(text: widget.info.country);
  late final _city = TextEditingController(text: widget.info.city ?? '');
  late final _district = TextEditingController(text: widget.info.district ?? '');
  late final _address = TextEditingController(text: widget.info.address ?? '');
  late final _phone = TextEditingController(text: widget.info.phone ?? '');
  late int _closing = widget.info.closingMinutes;
  bool _busy = false;

  static final List<int> _times = [for (var m = 0; m < 24 * 60; m += 30) m];

  static String _label(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  @override
  void dispose() {
    for (final c in [_name, _contact, _country, _city, _district, _address, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _orNull(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _save() async {
    setState(() => _busy = true);
    final ok = await runAction(
      context,
      () async {
        await supabase.from('businesses').update({
          'contact_name': _orNull(_contact),
          'closing_time': '${_label(_closing)}:00',
          'country': _country.text.trim().isEmpty ? 'Türkiye' : _country.text.trim(),
          'city': _orNull(_city),
          'district': _orNull(_district),
          'address': _orNull(_address),
          'phone': _orNull(_phone),
        }).eq('id', widget.info.id);
      },
      success: 'İşletme ayarları kaydedildi',
    );
    if (mounted) setState(() => _busy = false);
    if (ok) {
      ref.invalidate(businessProvider);
      ref.invalidate(staffSessionProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: 'İşletme Ayarları',
      icon: Icons.apartment_rounded,
      bottom: SaveButton(onPressed: _save, busy: _busy),
      children: [
        SettingsSection(
          title: 'İşletme Ayarları',
          icon: Icons.apartment_rounded,
          children: [
            // Şirket adını yalnız SEC POS yönetimi (admin paneli) değiştirir.
            LabeledField(label: 'Şirket Adı', controller: _name, enabled: false),
            Transform.translate(
              offset: const Offset(0, -AppSpacing.sm),
              child: const Text(
                'Şirket adını değiştirmek için SEC ADİSYON ile iletişime geçin.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            LabeledField(label: 'Yetkili Adı', controller: _contact),
            PickerField<String>(
              label: 'Para Birimi',
              value: 'TRY',
              options: const ['TRY'],
              optionLabel: (_) => 'Türk lirası (₺)',
              onChanged: (_) {},
            ),
            PickerField<int>(
              label: 'Kapanış Saati (gün sonu)',
              value: _closing,
              options: _times,
              optionLabel: _label,
              onChanged: (v) => setState(() => _closing = v ?? _closing),
            ),
            const Text(
              'Raporlarda iş günü bu saatte biter. Örneğin 02:00 seçilirse gece 01:30\'daki '
              'satış bir önceki güne yazılır.',
              style: TextStyle(color: AppColors.muted),
            ),
          ],
        ),
        SettingsSection(
          title: 'Adres Bilgileri',
          icon: Icons.location_on_rounded,
          children: [
            LabeledField(label: 'Ülke', controller: _country),
            LabeledField(label: 'Şehir', controller: _city, hint: 'ör. Balıkesir'),
            LabeledField(label: 'İlçe', controller: _district, hint: 'ör. Erdek'),
            LabeledField(label: 'Adres', controller: _address, maxLines: 3),
            LabeledField(label: 'Telefon', controller: _phone, keyboardType: TextInputType.phone),
            Row(
              children: [
                const Icon(Icons.schedule, size: 18, color: AppColors.muted),
                const SizedBox(width: 6),
                Text(
                  'Saat dilimi: İstanbul (GMT+03:00) · İşletme kodu: ${widget.info.code}',
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
