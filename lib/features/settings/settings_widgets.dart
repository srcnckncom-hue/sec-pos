import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/dialogs.dart';

/// Ayar ekranlarının ortak iskeleti: üst çubuk + "GENEL AYARLAR / Başlık"
/// kartı + içerik + isteğe bağlı sabit alt düğme.
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.bottom,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    // Ayar sayfalarında yazılar ana sayfadaki gibi küçük (%90).
    final media = MediaQuery.of(context);
    final wide = media.size.width >= 1000;
    return MediaQuery(
      data: media.copyWith(textScaler: const TextScaler.linear(0.9)),
      child: Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            BrandTopBar(
              badge: title.isEmpty ? 'S' : title[0],
              onBack: () => Navigator.of(context).maybePop(),
              title: title,
            ),
            Expanded(
              child: ListView(
                padding: wide
                    ? EdgeInsets.symmetric(horizontal: (media.size.width - 1100) / 2 > 24 ? (media.size.width - 1100) / 2 : 24, vertical: 20)
                    : const EdgeInsets.all(AppSpacing.lg),
                children: [
                  Container(
                    margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.zero,
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        IconBox(icon: icon, size: 42),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'GENEL AYARLAR',
                                style: TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 11,
                                  letterSpacing: 1.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  ...children,
                ],
              ),
            ),
            if (bottom != null)
              Container(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.md),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: bottom,
              ),
          ],
        ),
      ),
    ),
    );
  }
}

/// Ayar sayfalarındaki gibi küçük yazı (%90): SettingsPage kullanmayan
/// ayar ekranlarını (ürünler, ödeme yöntemleri, oturma düzeni) sarar.
class CompactText extends StatelessWidget {
  const CompactText({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(0.9)),
      child: child,
    );
  }
}

/// Başlıklı beyaz bölüm (ikon + başlık + çizgi + içerik).
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.zero,
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: AppColors.primary),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ),
              ?trailing,
            ],
          ),
          const Divider(height: AppSpacing.xl, color: AppColors.border),
          ...children,
        ],
      ),
    );
  }
}

/// Etiket + yuvarlak kenarlı alan.
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.keyboardType,
    this.maxLines = 1,
    this.enabled = true,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboardType;
  final int maxLines;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Color(0xFF374151))),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: controller,
            enabled: enabled,
            keyboardType: keyboardType,
            maxLines: maxLines,
            style: const TextStyle(fontSize: 15),
            decoration: roundedInput(hint),
          ),
        ],
      ),
    );
  }
}

InputDecoration roundedInput(String? hint) {
  OutlineInputBorder border(Color color, [double width = 1.5]) => OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    hintText: hint,
    contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl, vertical: AppSpacing.lg),
    filled: true,
    fillColor: Colors.white,
    border: border(AppColors.border),
    enabledBorder: border(AppColors.border),
    disabledBorder: border(AppColors.border),
    focusedBorder: border(AppColors.primary, 2),
  );
}

/// Seçim alanı: dokununca alttan liste açılır.
class PickerField<T> extends StatelessWidget {
  const PickerField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.optionLabel,
    required this.onChanged,
    this.hint = 'Seçin',
    this.allowNone = false,
    this.noneLabel = 'Yok',
  });

  final String label;
  final T? value;
  final List<T> options;
  final String Function(T) optionLabel;
  final ValueChanged<T?> onChanged;
  final String hint;
  final bool allowNone;
  final String noneLabel;

  Future<void> _open(BuildContext context) async {
    final picked = await showAppSheet<(T?,)>(
      context: context,
      builder: (context) => AppSheet(
        title: Text(label),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (allowNone)
              _option(context, noneLabel, value == null, () => Navigator.of(context).pop((null,))),
            for (final o in options)
              _option(context, optionLabel(o), o == value, () => Navigator.of(context).pop((o,))),
          ],
        ),
      ),
    );
    if (picked != null) onChanged(picked.$1);
  }

  Widget _option(BuildContext context, String text, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Material(
        color: selected ? AppColors.primary.withValues(alpha: 0.10) : AppColors.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: selected ? AppColors.primary : AppColors.border, width: selected ? 2 : 1),
        ),
        child: ListTile(
          onTap: onTap,
          title: Text(text, style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
          trailing: selected ? const Icon(Icons.check_circle, color: AppColors.primary) : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = value;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Color(0xFF374151))),
          const SizedBox(height: AppSpacing.sm),
          InkWell(
            borderRadius: BorderRadius.zero,
            onTap: () => _open(context),
            child: InputDecorator(
              decoration: roundedInput(null).copyWith(
                suffixIcon: const Icon(Icons.keyboard_arrow_down_rounded),
              ),
              child: Text(
                v == null ? (allowNone ? noneLabel : hint) : optionLabel(v),
                style: TextStyle(fontSize: 15, color: v == null ? AppColors.muted : AppColors.ink),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Anahtarlı satır; açıkken turkuaz kenarlı.
class ToggleRow extends StatelessWidget {
  const ToggleRow({super.key, required this.label, required this.value, required this.onChanged, this.subtitle});

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      decoration: BoxDecoration(
        color: value ? AppColors.primary.withValues(alpha: 0.08) : AppColors.background.withValues(alpha: 0.6),
        borderRadius: BorderRadius.zero,
        border: Border.all(color: value ? AppColors.primary : AppColors.border, width: value ? 2 : 1.5),
      ),
      child: SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        title: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
        subtitle: subtitle == null ? null : Text(subtitle!),
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}

/// Açılır-kapanır beyaz kart.
class CollapsibleCard extends StatelessWidget {
  const CollapsibleCard({super.key, required this.title, required this.children, this.initiallyExpanded = false});

  final String title;
  final List<Widget> children;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.zero,
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: initiallyExpanded,
          tilePadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl, vertical: AppSpacing.sm),
          childrenPadding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xl),
          title: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          children: children,
        ),
      ),
    );
  }
}

/// Bilgi şeridi (ör. "yazdırma sonraki sürümde").
class InfoBanner extends StatelessWidget {
  const InfoBanner({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.zero,
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: AppColors.primaryDeep),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14.5))),
        ],
      ),
    );
  }
}

/// Alttaki büyük kaydet düğmesi.
class SaveButton extends StatelessWidget {
  const SaveButton({super.key, required this.onPressed, this.busy = false, this.label = 'Kaydet'});

  final VoidCallback? onPressed;
  final bool busy;
  final String label;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: FilledButton.icon(
        onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        icon: busy
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : const Icon(Icons.check_rounded),
        label: Text(label),
      ),
    );
  }
}
