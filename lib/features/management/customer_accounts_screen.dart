import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/supabase/supabase.dart';
import '../../core/supabase/menu_images.dart';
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

/// Cari hesaplar: adisyonu cariye aktarılan müşteriler/kurumlar.
/// Bakiye pozitifse müşterinin borcudur.
class CustomerAccountsScreen extends ConsumerWidget {
  const CustomerAccountsScreen({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref, {CustomerAccount? account}) async {
    final result = await showAppSheet<_AccountEdit>(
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
    return SettingsPage(
      title: 'Cari Hesaplar',
      icon: Icons.account_balance_wallet_rounded,
      bottom: SaveButton(onPressed: () => _edit(context, ref), label: 'Cari ekle'),
      children: [
        AsyncView<List<CustomerAccount>>(
          value: accounts,
          onRetry: () => ref.invalidate(customerAccountsProvider),
          builder: (list) => _AccountList(
            list: list,
            onOpen: (a) => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => _AccountDetailScreen(accountId: a.id)),
            ),
            onEdit: (a) => _edit(context, ref, account: a),
          ),
        ),
      ],
    );
  }
}

class _AccountList extends StatefulWidget {
  const _AccountList({required this.list, required this.onOpen, required this.onEdit});

  final List<CustomerAccount> list;
  final ValueChanged<CustomerAccount> onOpen;
  final ValueChanged<CustomerAccount> onEdit;

  @override
  State<_AccountList> createState() => _AccountListState();
}

class _AccountListState extends State<_AccountList> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.list;
    final receivable = all.where((a) => a.balanceKurus > 0).fold<int>(0, (s, a) => s + a.balanceKurus);
    final debtors = all.where((a) => a.balanceKurus > 0).length;
    final q = foldForSearch(_search.text);
    final list = all
        .where((a) => q.isEmpty || foldForSearch('${a.name} ${a.phone ?? ''}').contains(q))
        .toList()
      ..sort((a, b) => b.balanceKurus.compareTo(a.balanceKurus));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            StatBox(label: 'Toplam alacak', value: formatKurus(receivable), color: receivable > 0 ? AppColors.red : null),
            const SizedBox(width: 8),
            StatBox(label: 'Borçlu cari', value: '$debtors'),
            const SizedBox(width: 8),
            StatBox(label: 'Toplam cari', value: '${all.length}'),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            isDense: true,
            prefixIcon: Icon(Icons.search_rounded, size: 20),
            hintText: 'Cari ara (ad, telefon)',
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        if (all.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Text('Henüz cari hesap yok. Adisyonu cariye aktarınca ya da "Cari ekle" ile oluşur.',
                textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
          ),
        for (final a in list)
          ListCard(
            title: a.name,
            subtitle: [if (a.phone != null) a.phone!, if (a.note != null) a.note!].join(' · '),
            initials: MenuImage.initials(a.name),
            onTap: () => widget.onOpen(a),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      formatKurus(a.balanceKurus),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: a.balanceKurus > 0 ? AppColors.red : AppColors.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(a.balanceKurus > 0 ? 'Borçlu' : (a.balanceKurus < 0 ? 'Alacaklı' : 'Kapalı'),
                        style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                  ],
                ),
                IconButton(
                  tooltip: 'Düzenle',
                  onPressed: () => widget.onEdit(a),
                  icon: const Icon(Icons.edit_outlined, size: 20, color: AppColors.muted),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _AccountDetailScreen extends ConsumerWidget {
  const _AccountDetailScreen({required this.accountId});

  final String accountId;

  Future<void> _collect(BuildContext context, WidgetRef ref, CustomerAccount account) async {
    final result = await showAppSheet<(int, String)>(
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
    final account = accounts.value?.where((a) => a.id == accountId).firstOrNull;

    String date(DateTime d) => '${d.day.toString().padLeft(2, '0')}.'
        '${d.month.toString().padLeft(2, '0')}.${d.year} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

    return SettingsPage(
      title: account?.name ?? 'Cari',
      icon: Icons.person_outline_rounded,
      bottom: account == null
          ? null
          : Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: () => const CustomerAccountsScreen()._edit(context, ref, account: account),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Düzenle'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: SaveButton(onPressed: () => _collect(context, ref, account), label: 'Tahsilat al'),
                ),
              ],
            ),
      children: [
        if (account != null) ...[
          Row(
            children: [
              StatBox(
                label: 'Bakiye',
                value: formatKurus(account.balanceKurus),
                color: account.balanceKurus > 0 ? AppColors.red : null,
              ),
              const SizedBox(width: 8),
              StatBox(label: 'Telefon', value: account.phone ?? '—'),
            ],
          ),
          if (account.note != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: InfoBanner(text: account.note!),
            ),
          const SizedBox(height: 16),
        ],
        const Text('HAREKETLER', style: TextStyle(fontSize: 11, letterSpacing: 1.5, color: AppColors.muted)),
        const SizedBox(height: 8),
        AsyncView<List<AccountEntry>>(
          value: entries,
          onRetry: () => ref.invalidate(accountEntriesProvider(accountId)),
          builder: (list) {
            if (list.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('Hareket yok.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
              );
            }
            return Column(
              children: [
                for (final e in list)
                  ListCard(
                    title: e.note ?? (e.amountKurus > 0 ? 'Borç' : 'Tahsilat'),
                    subtitle: date(e.createdAt),
                    icon: e.amountKurus > 0 ? Icons.receipt_long_rounded : Icons.payments_rounded,
                    trailing: Text(
                      formatKurus(e.amountKurus),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: e.amountKurus > 0 ? AppColors.red : AppColors.green,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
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
    return AppSheet(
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
    return AppSheet(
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
