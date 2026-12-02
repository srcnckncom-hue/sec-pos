import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/supabase/supabase.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../auth/session.dart';

/// Cari hesaplar: adisyonu cariye aktarılan müşteriler/kurumlar.
/// Bakiye pozitifse müşterinin borcudur.
class CustomerAccountsScreen extends ConsumerWidget {
  const CustomerAccountsScreen({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref, {CustomerAccount? account}) async {
    final result = await showDialog<_AccountEdit>(
      context: context,
      builder: (_) => _AccountDialog(account: account),
    );
    if (result == null || !context.mounted) return;

    if (result.delete && account != null) {
      if (account.balanceKurus != 0) {
        showMessage(context, 'Bakiyesi sıfır olmayan cari silinemez.');
        return;
      }
      final confirmed = await confirmDialog(
        context,
        title: 'Cariyi sil',
        message: '"${account.name}" silinsin mi?',
      );
      if (!confirmed || !context.mounted) return;
      final ok = await runAction(context, () async {
        await supabase.from('customer_accounts').update({'active': false}).eq('id', account.id);
      });
      if (ok) ref.invalidate(customerAccountsProvider);
      return;
    }

    final values = {'name': result.name, 'phone': result.phone, 'note': result.note};
    final ok = await runAction(context, () async {
      if (account == null) {
        await supabase.from('customer_accounts').insert({
          ...values,
          'business_id': ref.read(staffSessionProvider).requireValue!.businessId,
        });
      } else {
        await supabase.from('customer_accounts').update(values).eq('id', account.id);
      }
    });
    if (ok) ref.invalidate(customerAccountsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(customerAccountsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Cari hesaplar')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Cari ekle'),
      ),
      body: AsyncView<List<CustomerAccount>>(
        value: accounts,
        onRetry: () => ref.invalidate(customerAccountsProvider),
        builder: (list) {
          if (list.isEmpty) {
            return const EmptyState(
              icon: Icons.account_balance_wallet_outlined,
              message: 'Henüz cari hesap yok.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.only(bottom: 96),
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final account = list[index];
              final owes = account.balanceKurus > 0;
              return ListTile(
                title: Text(account.name),
                subtitle: account.phone == null ? null : Text(account.phone!),
                trailing: Text(
                  formatKurus(account.balanceKurus),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: owes ? theme.colorScheme.error : null,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => _AccountDetailScreen(accountId: account.id),
                  ),
                ),
                onLongPress: () => _edit(context, ref, account: account),
              );
            },
          );
        },
      ),
    );
  }
}

class _AccountDetailScreen extends ConsumerWidget {
  const _AccountDetailScreen({required this.accountId});

  final String accountId;

  Future<void> _collect(BuildContext context, WidgetRef ref, CustomerAccount account) async {
    final result = await showDialog<(int, String)>(
      context: context,
      builder: (_) => _CollectDialog(balanceKurus: account.balanceKurus),
    );
    if (result == null || !context.mounted) return;
    final ok = await runAction(
      context,
      () async {
        await supabase.rpc('record_account_payment', params: {
          'p_account_id': account.id,
          'p_amount_kurus': result.$1,
          'p_note': result.$2,
        });
      },
      success: 'Tahsilat kaydedildi',
    );
    if (ok) {
      ref.invalidate(customerAccountsProvider);
      ref.invalidate(accountEntriesProvider(account.id));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(customerAccountsProvider);
    final entries = ref.watch(accountEntriesProvider(accountId));
    final theme = Theme.of(context);
    final account = accounts.value?.where((a) => a.id == accountId).firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(account?.name ?? 'Cari'),
        actions: [
          if (account != null)
            IconButton(
              tooltip: 'Düzenle',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => const CustomerAccountsScreen()._edit(context, ref, account: account),
            ),
        ],
      ),
      floatingActionButton: account == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _collect(context, ref, account),
              icon: const Icon(Icons.payments_outlined),
              label: const Text('Tahsilat al'),
            ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (account != null)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Bakiye', style: theme.textTheme.labelLarge),
                  Text(
                    formatKurus(account.balanceKurus),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (account.note != null) Text(account.note!),
                ],
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: AsyncView<List<AccountEntry>>(
              value: entries,
              onRetry: () => ref.invalidate(accountEntriesProvider(accountId)),
              builder: (list) {
                if (list.isEmpty) return const EmptyState(message: 'Hareket yok.');
                return ListView.separated(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final entry = list[index];
                    final d = entry.createdAt;
                    final date = '${d.day.toString().padLeft(2, '0')}.'
                        '${d.month.toString().padLeft(2, '0')}.${d.year} '
                        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
                    return ListTile(
                      title: Text(entry.note ?? (entry.amountKurus > 0 ? 'Borç' : 'Tahsilat')),
                      subtitle: Text(date),
                      trailing: Text(
                        formatKurus(entry.amountKurus),
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: entry.amountKurus > 0 ? theme.colorScheme.error : null,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CollectDialog extends StatefulWidget {
  const _CollectDialog({required this.balanceKurus});

  final int balanceKurus;

  @override
  State<_CollectDialog> createState() => _CollectDialogState();
}

class _CollectDialogState extends State<_CollectDialog> {
  late final _amount = TextEditingController(
    text: widget.balanceKurus > 0 ? kurusToInput(widget.balanceKurus) : '',
  );
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final amount = parseKurus(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Tutarı yazın');
      return;
    }
    Navigator.of(context).pop((amount, _note.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tahsilat al'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Tutar', suffixText: '₺', errorText: _error),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Not (ör. Nakit, Havale)'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: _submit, child: const Text('Kaydet')),
      ],
    );
  }
}

class _AccountEdit {
  const _AccountEdit({this.name = '', this.phone, this.note, this.delete = false});

  final String name;
  final String? phone;
  final String? note;
  final bool delete;
}

class _AccountDialog extends StatefulWidget {
  const _AccountDialog({this.account});

  final CustomerAccount? account;

  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  late final _name = TextEditingController(text: widget.account?.name ?? '');
  late final _phone = TextEditingController(text: widget.account?.phone ?? '');
  late final _note = TextEditingController(text: widget.account?.note ?? '');

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _note.dispose();
    super.dispose();
  }

  String? _orNull(String text) => text.trim().isEmpty ? null : text.trim();

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(_AccountEdit(
      name: name,
      phone: _orNull(_phone.text),
      note: _orNull(_note.text),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.account == null ? 'Cari ekle' : 'Cariyi düzenle'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: widget.account == null,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Ad / kurum'),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Telefon (isteğe bağlı)'),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'Not (isteğe bağlı)'),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.account != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            onPressed: () => Navigator.of(context).pop(const _AccountEdit(delete: true)),
            child: const Text('Sil'),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: _submit, child: const Text('Kaydet')),
      ],
    );
  }
}
