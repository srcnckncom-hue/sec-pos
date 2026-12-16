import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/supabase.dart';
import '../../core/text/normalize.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/dialogs.dart';
import '../auth/session.dart';
import 'bulk_import.dart';

/// SEC POS admin paneli: işletme ekle, patron şifresi ver, askıya al.
/// Yalnız platform_admins tablosundaki kullanıcılara görünür; tüm işlemler
/// sunucudaki "platform-admin" fonksiyonuyla yapılır.

class AdminBusiness {
  const AdminBusiness({
    required this.id,
    required this.code,
    required this.name,
    required this.status,
    required this.owners,
  });

  factory AdminBusiness.fromJson(Map<String, dynamic> json) => AdminBusiness(
        id: json['id'] as String,
        code: json['code'] as String? ?? '',
        name: json['name'] as String? ?? '',
        status: json['status'] as String? ?? 'trial',
        owners: [
          for (final o in (json['owners'] as List<dynamic>? ?? const []))
            (
              username: (o as Map<String, dynamic>)['username'] as String? ?? '',
              fullName: o['full_name'] as String? ?? '',
            ),
        ],
      );

  final String id;
  final String code;
  final String name;
  final String status;
  final List<({String username, String fullName})> owners;

  String get statusLabel => switch (status) {
        'active' => 'Aktif',
        'suspended' => 'Askıda',
        _ => 'Deneme',
      };
}

Future<Map<String, dynamic>> _call(Map<String, dynamic> body) async {
  final response = await supabase.functions.invoke('platform-admin', body: body);
  final data = response.data;
  return data is Map<String, dynamic> ? data : const {};
}

final adminBusinessesProvider = FutureProvider<List<AdminBusiness>>((ref) async {
  await ref.watch(authUserIdProvider.future);
  final data = await _call({'action': 'list'});
  final list = data['businesses'] as List<dynamic>? ?? const [];
  return [for (final b in list) AdminBusiness.fromJson(b as Map<String, dynamic>)];
});

class AdminScreen extends ConsumerWidget {
  const AdminScreen({super.key});

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final result = await showAppSheet<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _NewBusinessDialog(),
    );
    if (result == null || !context.mounted) return;
    final ok = await runAction(
      context,
      () => _call({'action': 'create', ...result}),
      success: '${result['business_name']} eklendi. '
          'Giriş: ${result['business_code']} / ${result['username']}',
    );
    if (ok) ref.invalidate(adminBusinessesProvider);
  }

  Future<void> _actions(BuildContext context, WidgetRef ref, AdminBusiness business) async {
    final action = await showAppSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(business.name, style: Theme.of(context).textTheme.titleMedium),
              subtitle: Text('Kod: ${business.code} · ${business.statusLabel}'),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Şirket adını değiştir'),
              onTap: () => Navigator.of(context).pop('rename'),
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add_rounded),
              title: const Text('Toplu ürün yükle'),
              subtitle: const Text('Excel ya da CSV: kategori, ürün adı, fiyat, resim, stok'),
              onTap: () => Navigator.of(context).pop('import'),
            ),
            for (final owner in business.owners)
              ListTile(
                leading: const Icon(Icons.key_outlined),
                title: Text('${owner.fullName} şifresini değiştir'),
                subtitle: Text('@${owner.username}'),
                onTap: () => Navigator.of(context).pop('password:${owner.username}'),
              ),
            if (business.status != 'active')
              ListTile(
                leading: const Icon(Icons.check_circle_outline),
                title: const Text('Aktif yap'),
                onTap: () => Navigator.of(context).pop('status:active'),
              ),
            if (business.status != 'suspended')
              ListTile(
                leading: const Icon(Icons.block),
                title: const Text('Askıya al'),
                subtitle: const Text('Personel giriş yapamaz, veri silinmez'),
                onTap: () => Navigator.of(context).pop('status:suspended'),
              ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;

    if (action == 'import') {
      await showAppSheet<void>(
        context: context,
        maxWidth: 900,
        builder: (_) => BulkImportDialog(businessId: business.id, businessName: business.name),
      );
      return;
    }

    if (action == 'rename') {
      final name = await nameDialog(
        context,
        title: 'Şirket adı',
        label: 'Şirket adı',
        initial: business.name,
      );
      if (name == null || name.trim().isEmpty || !context.mounted) return;
      final ok = await runAction(
        context,
        () async {
          await supabase.rpc('admin_rename_business', params: {'p_business_id': business.id, 'p_name': name.trim()});
        },
        success: 'Şirket adı değiştirildi',
      );
      if (ok) ref.invalidate(adminBusinessesProvider);
      return;
    }

    if (action.startsWith('password:')) {
      final username = action.substring('password:'.length);
      final password = await showAppSheet<String>(
        context: context,
        builder: (_) => _PasswordDialog(username: username),
      );
      if (password == null || !context.mounted) return;
      await runAction(
        context,
        () => _call({
          'action': 'reset_password',
          'business_id': business.id,
          'username': username,
          'password': password,
        }),
        success: 'Şifre değiştirildi',
      );
      return;
    }

    final status = action.substring('status:'.length);
    if (status == 'suspended') {
      final confirmed = await confirmDialog(
        context,
        title: 'Askıya al',
        message: '${business.name} askıya alınsın mı? Personeli giriş yapamaz.',
        confirmLabel: 'Askıya al',
      );
      if (!confirmed || !context.mounted) return;
    }
    final ok = await runAction(
      context,
      () => _call({'action': 'set_status', 'business_id': business.id, 'status': status}),
    );
    if (ok) ref.invalidate(adminBusinessesProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final businesses = ref.watch(adminBusinessesProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Admin paneli')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _create(context, ref),
        icon: const Icon(Icons.add_business_outlined),
        label: const Text('İşletme ekle'),
      ),
      body: AsyncView<List<AdminBusiness>>(
        value: businesses,
        onRetry: () => ref.invalidate(adminBusinessesProvider),
        builder: (list) {
          if (list.isEmpty) return const EmptyState(message: 'İşletme yok.');
          return ListView.separated(
            padding: const EdgeInsets.only(bottom: 96),
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final b = list[index];
              final suspended = b.status == 'suspended';
              return ListTile(
                title: Text(b.name),
                subtitle: Text(
                  [
                    'Kod: ${b.code}',
                    for (final o in b.owners) '@${o.username}',
                  ].join(' · '),
                ),
                trailing: Chip(
                  label: Text(b.statusLabel),
                  visualDensity: VisualDensity.compact,
                  backgroundColor: suspended ? theme.colorScheme.errorContainer : null,
                ),
                onTap: () => _actions(context, ref, b),
              );
            },
          );
        },
      ),
    );
  }
}

class _NewBusinessDialog extends StatefulWidget {
  const _NewBusinessDialog();

  @override
  State<_NewBusinessDialog> createState() => _NewBusinessDialogState();
}

class _NewBusinessDialogState extends State<_NewBusinessDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _code = TextEditingController();
  final _fullName = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _codeEdited = false;
  bool _usernameEdited = false;

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _fullName.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(<String, dynamic>{
      'business_name': _name.text.trim(),
      'business_code': normalizeBusinessCode(_code.text),
      'full_name': _fullName.text.trim(),
      'username': normalizeUsername(_username.text),
      'password': _password.text,
    });
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: const Text('İşletme ekle'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'İşletme adı'),
                onChanged: (v) {
                  if (!_codeEdited) _code.text = normalizeBusinessCode(v);
                },
                validator: (v) => (v ?? '').trim().length < 2 ? 'İşletme adını yazın' : null,
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _code,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'İşletme kodu',
                  helperText: 'Girişte kullanılır',
                ),
                onChanged: (_) => _codeEdited = true,
                validator: (v) => isValidBusinessCode(normalizeBusinessCode(v ?? ''))
                    ? null
                    : '3-30 karakter: harf, rakam ve tire',
              ),
              const SizedBox(height: AppSpacing.lg),
              TextFormField(
                controller: _fullName,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Patron ad soyad'),
                onChanged: (v) {
                  if (!_usernameEdited) _username.text = normalizeUsername(v.split(' ').first);
                },
                validator: (v) => (v ?? '').trim().length < 2 ? 'Adı yazın' : null,
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _username,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Patron kullanıcı adı'),
                onChanged: (_) => _usernameEdited = true,
                validator: (v) => isValidUsername(normalizeUsername(v ?? ''))
                    ? null
                    : '2-30 karakter: harf, rakam, nokta, tire',
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _password,
                decoration: const InputDecoration(labelText: 'Patron şifresi (en az 8)'),
                validator: (v) => (v ?? '').length < 8 ? 'En az 8 karakter' : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: _submit, child: const Text('Ekle')),
      ],
    );
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.username});

  final String username;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (_password.text.length < 8) {
      setState(() => _error = 'En az 8 karakter');
      return;
    }
    Navigator.of(context).pop(_password.text);
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: Text('@${widget.username} yeni şifre'),
      content: TextField(
        controller: _password,
        autofocus: true,
        decoration: InputDecoration(labelText: 'Yeni şifre', errorText: _error),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: _submit, child: const Text('Kaydet')),
      ],
    );
  }
}
