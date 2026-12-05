import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/supabase.dart';
import '../../core/text/normalize.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/list_card.dart';
import '../settings/settings_widgets.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../auth/session.dart';

/// Personel: ekle, düzenle (ad, rol, şifre), sil.
/// Giriş hesapları sunucudaki "staff-admin" fonksiyonuyla yönetilir.
class StaffScreen extends ConsumerWidget {
  const StaffScreen({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final result = await showAppSheet<_StaffEdit>(
      context: context,
      builder: (_) => const _StaffDialog(),
    );
    if (result == null || !context.mounted) return;
    final ok = await runAction(
      context,
      () => invokeFunction('staff-admin', {
        'action': 'create',
        'full_name': result.fullName,
        'username': result.username,
        'role': result.role.name,
        'password': result.password,
      }),
      success: '${result.fullName} eklendi. Kullanıcı adı: ${result.username}',
    );
    if (ok) ref.invalidate(staffMembersProvider);
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, StaffMember member, bool isMe) async {
    final result = await showAppSheet<_StaffEdit>(
      context: context,
      builder: (_) => _StaffDialog(member: member, isMe: isMe),
    );
    if (result == null || !context.mounted) return;

    if (result.delete) {
      final confirmed = await confirmDialog(
        context,
        title: 'Personeli sil',
        message: '${member.fullName} silinsin mi? Artık giriş yapamaz; '
            'geçmiş kayıtlarda adı görünmeye devam eder.',
      );
      if (!confirmed || !context.mounted) return;
      final ok = await runAction(
        context,
        () => invokeFunction('staff-admin', {'action': 'delete', 'staff_id': member.id}),
      );
      if (ok) ref.invalidate(staffMembersProvider);
      return;
    }

    final ok = await runAction(
      context,
      () => invokeFunction('staff-admin', {
        'action': 'update',
        'staff_id': member.id,
        'full_name': result.fullName,
        'role': result.role.name,
        if (result.password.isNotEmpty) 'password': result.password,
      }),
      success: 'Kaydedildi',
    );
    if (ok) {
      ref.invalidate(staffMembersProvider);
      if (isMe) ref.invalidate(staffSessionProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = ref.watch(staffMembersProvider);
    final session = ref.watch(staffSessionProvider).value;

    return SettingsPage(
      title: 'Çalışanlar - Kullanıcılar',
      icon: Icons.groups_rounded,
      bottom: SaveButton(onPressed: () => _add(context, ref), label: 'Personel ekle'),
      children: [
        InfoBanner(
          text: 'Girişte işletme kodu: ${session?.businessCode ?? ''}. '
              'Personel kendi kullanıcı adı ve şifresiyle girer; rolü neleri yapabileceğini belirler.',
        ),
        AsyncView<List<StaffMember>>(
          value: staff,
          onRetry: () => ref.invalidate(staffMembersProvider),
          builder: (list) {
            final counts = <StaffRole, int>{};
            for (final m in list) {
              counts[m.role] = (counts[m.role] ?? 0) + 1;
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    StatBox(label: 'Toplam', value: '${list.length}'),
                    for (final role in StaffRole.values) ...[
                      const SizedBox(width: 8),
                      StatBox(label: role.label, value: '${counts[role] ?? 0}'),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                for (final member in list)
                  ListCard(
                    title: member.id == session?.staffId ? '${member.fullName} (siz)' : member.fullName,
                    subtitle: '@${member.username}',
                    initials: member.fullName.isEmpty ? '?' : member.fullName[0].toUpperCase(),
                    highlight: member.id == session?.staffId,
                    onTap: () => _edit(context, ref, member, member.id == session?.staffId),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          color: AppColors.chip,
                          child: Text(member.role.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _StaffEdit {
  const _StaffEdit({
    this.fullName = '',
    this.username = '',
    this.role = StaffRole.waiter,
    this.password = '',
    this.delete = false,
  });

  final String fullName;
  final String username;
  final StaffRole role;
  final String password;
  final bool delete;
}

class _StaffDialog extends StatefulWidget {
  const _StaffDialog({this.member, this.isMe = false});

  final StaffMember? member;
  final bool isMe;

  @override
  State<_StaffDialog> createState() => _StaffDialogState();
}

class _StaffDialogState extends State<_StaffDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _fullName = TextEditingController(text: widget.member?.fullName ?? '');
  late final _username = TextEditingController(text: widget.member?.username ?? '');
  final _password = TextEditingController();
  late StaffRole _role = widget.member?.role ?? StaffRole.waiter;
  bool _usernameEdited = false;

  bool get _isNew => widget.member == null;

  @override
  void dispose() {
    _fullName.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(_StaffEdit(
      fullName: _fullName.text.trim(),
      username: normalizeUsername(_username.text),
      role: _role,
      password: _password.text,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppSheet(
      title: Text(_isNew ? 'Personel ekle' : 'Personeli düzenle'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _fullName,
                autofocus: _isNew,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Ad soyad'),
                onChanged: (v) {
                  if (_isNew && !_usernameEdited) {
                    _username.text = normalizeUsername(v.split(' ').first);
                  }
                },
                validator: (v) => (v ?? '').trim().length < 2 ? 'Adı yazın' : null,
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _username,
                enabled: _isNew,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: 'Kullanıcı adı',
                  helperText: _isNew ? null : 'Kullanıcı adı değiştirilemez',
                ),
                onChanged: (_) => _usernameEdited = true,
                validator: (v) => !_isNew || isValidUsername(normalizeUsername(v ?? ''))
                    ? null
                    : '2-30 karakter: harf, rakam, nokta, tire',
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<StaffRole>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'Rol'),
                items: [
                  for (final role in StaffRole.values)
                    DropdownMenuItem(value: role, child: Text(role.label)),
                ],
                onChanged: widget.isMe ? null : (v) => setState(() => _role = v ?? _role),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _password,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: _isNew ? 'Şifre (en az 8 karakter)' : 'Yeni şifre (boş bırakılabilir)',
                ),
                validator: (v) {
                  final text = v ?? '';
                  if (!_isNew && text.isEmpty) return null;
                  return text.length < 8 ? 'Şifre en az 8 karakter olmalı' : null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (!_isNew && !widget.isMe)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            onPressed: () => Navigator.of(context).pop(const _StaffEdit(delete: true)),
            child: const Text('Sil'),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: _submit, child: const Text('Kaydet')),
      ],
    );
  }
}
