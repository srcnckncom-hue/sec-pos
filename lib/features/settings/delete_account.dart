import 'package:flutter/material.dart';

import '../../core/supabase/supabase.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../auth/session.dart';

/// Hesap silme akışı. Patron işletmenin tamamını (işletme kodunu yazarak
/// onaylar) ya da başka patron varsa yalnız kendi girişini siler; diğer
/// personel yalnız kendi girişini siler.
Future<void> startDeleteAccount(BuildContext context, StaffSession session) async {
  final scope = await showAppSheet<String>(
    context: context,
    builder: (context) => _ScopeSheet(session: session),
  );
  if (scope == null || !context.mounted) return;

  String? confirmCode;
  if (scope == 'business') {
    confirmCode = await showAppSheet<String>(
      context: context,
      builder: (_) => _ConfirmCodeSheet(code: session.businessCode),
    );
    if (confirmCode == null || !context.mounted) return;
  } else {
    final ok = await confirmDialog(
      context,
      title: 'Hesabımı sil',
      message: 'Giriş hesabınız kalıcı olarak silinecek ve bir daha bu kullanıcı adıyla '
          'giriş yapamayacaksınız. Geçmiş kayıtlarda adınız kalır.',
      confirmLabel: 'Hesabımı sil',
    );
    if (!ok || !context.mounted) return;
  }

  final done = await runAction(context, () async {
    await invokeFunction('delete-account', {
      'scope': scope,
      if (confirmCode != null) 'confirm_code': confirmCode,
    });
  });
  if (!done || !context.mounted) return;
  final navigator = Navigator.of(context);
  navigator.popUntil((route) => route.isFirst);
  showMessage(navigator.context, scope == 'business' ? 'İşletme hesabı silindi' : 'Hesabınız silindi');
  try {
    await signOut();
  } catch (_) {
    // Kullanıcı sunucuda silindiği için çıkış hatası önemsiz.
  }
}

class _ScopeSheet extends StatelessWidget {
  const _ScopeSheet({required this.session});

  final StaffSession session;

  @override
  Widget build(BuildContext context) {
    final isOwner = session.role == StaffRole.owner;
    return AppSheet(
      title: const Text('Hesabı sil'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isOwner)
            _Option(
              icon: Icons.delete_forever_rounded,
              color: AppColors.red,
              title: 'İşletme hesabını tamamen sil',
              text: '${session.businessName} ve tüm verisi kalıcı olarak silinir: masalar, menü, '
                  'fotoğraflar, adisyonlar, ödemeler, cari hesaplar, raporlar ve tüm personel '
                  'girişleri. Bu işlem geri alınamaz.',
              onTap: () => Navigator.of(context).pop('business'),
            ),
          _Option(
            icon: Icons.person_remove_rounded,
            color: AppColors.amber,
            title: 'Yalnız kendi hesabımı sil',
            text: isOwner
                ? 'Yalnız işletmede başka bir patron varsa kullanılabilir.'
                : 'Giriş hesabınız silinir; işletmenin verisi olduğu gibi kalır.',
            onTap: () => Navigator.of(context).pop('self'),
          ),
        ],
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Material(
        color: color.withValues(alpha: 0.07),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: color.withValues(alpha: 0.5), width: 1.5),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: color, size: 30),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(text, style: const TextStyle(color: AppColors.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConfirmCodeSheet extends StatefulWidget {
  const _ConfirmCodeSheet({required this.code});

  final String code;

  @override
  State<_ConfirmCodeSheet> createState() => _ConfirmCodeSheetState();
}

class _ConfirmCodeSheetState extends State<_ConfirmCodeSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _matches => _controller.text.trim().toLowerCase() == widget.code;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppSheet(
      title: const Text('Silmeyi onaylayın'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Onaylamak için işletme kodunu yazın: '),
              TextSpan(text: widget.code, style: const TextStyle(fontWeight: FontWeight.w800)),
            ]),
            style: const TextStyle(fontSize: 16),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _controller,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'İşletme kodu'),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
          onPressed: _matches ? () => Navigator.of(context).pop(_controller.text.trim().toLowerCase()) : null,
          child: const Text('Kalıcı olarak sil'),
        ),
      ],
    );
  }
}
