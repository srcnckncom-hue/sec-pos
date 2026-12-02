import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/supabase.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../auth/session.dart';

/// Ödeme yöntemleri: Nakit, Kredi Kartı, Cari hazır gelir; yenileri eklenebilir
/// (ör. Yemek kartı, Havale). Türü "Cari" olan yöntemde cari hesap seçilir.
class PaymentMethodsScreen extends ConsumerWidget {
  const PaymentMethodsScreen({super.key});

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, {
    PaymentMethod? method,
    int nextOrder = 0,
  }) async {
    final result = await showAppSheet<_MethodEdit>(
      context: context,
      builder: (_) => _MethodDialog(method: method),
    );
    if (result == null || !context.mounted) return;

    if (result.delete && method != null) {
      final confirmed = await confirmDialog(
        context,
        title: 'Ödeme yöntemini sil',
        message: '"${method.name}" silinsin mi? Geçmiş ödemeler etkilenmez.',
      );
      if (!confirmed || !context.mounted) return;
      final ok = await runAction(context, () async {
        await supabase.from('payment_methods').update({'active': false}).eq('id', method.id);
      });
      if (ok) ref.invalidate(paymentMethodsProvider);
      return;
    }

    final ok = await runAction(context, () async {
      if (method == null) {
        await supabase.from('payment_methods').insert({
          'business_id': ref.read(staffSessionProvider).requireValue!.businessId,
          'name': result.name,
          'kind': result.kind.name,
          'sort_order': nextOrder,
        });
      } else {
        await supabase
            .from('payment_methods')
            .update({'name': result.name, 'kind': result.kind.name})
            .eq('id', method.id);
      }
    });
    if (ok) ref.invalidate(paymentMethodsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final methods = ref.watch(paymentMethodsProvider);
    final list = methods.value ?? const <PaymentMethod>[];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ödeme yöntemleri'),
        actions: [
          if (list.length > 1)
            IconButton(
              tooltip: 'Sırala',
              icon: const Icon(Icons.swap_vert_rounded),
              onPressed: () async {
                final ids = await showReorderSheet<PaymentMethod>(
                  context,
                  title: 'Ödeme yöntemlerini sırala',
                  items: list,
                  id: (m) => m.id,
                  label: (m) => m.name,
                );
                if (ids == null || !context.mounted) return;
                final ok = await runAction(
                  context,
                  () => saveSortOrder('payment_methods', ids),
                  success: 'Sıralama kaydedildi',
                );
                if (ok) ref.invalidate(paymentMethodsProvider);
              },
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, ref, nextOrder: (methods.value?.length ?? 0) + 1),
        icon: const Icon(Icons.add),
        label: const Text('Yöntem ekle'),
      ),
      body: AsyncView<List<PaymentMethod>>(
        value: methods,
        onRetry: () => ref.invalidate(paymentMethodsProvider),
        builder: (list) {
          if (list.isEmpty) {
            return const EmptyState(message: 'Ödeme yöntemi yok.');
          }
          return ListView.separated(
            padding: const EdgeInsets.only(bottom: 96),
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final method = list[index];
              return ListTile(
                leading: Icon(_icon(method.kind)),
                title: Text(method.name),
                subtitle: Text('Tür: ${method.kind.label}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _edit(context, ref, method: method),
              );
            },
          );
        },
      ),
    );
  }

  static IconData _icon(PaymentKind kind) => switch (kind) {
        PaymentKind.cash => Icons.payments_outlined,
        PaymentKind.card => Icons.credit_card,
        PaymentKind.account => Icons.account_balance_wallet_outlined,
        PaymentKind.other => Icons.more_horiz,
      };
}

class _MethodEdit {
  const _MethodEdit({this.name = '', this.kind = PaymentKind.other, this.delete = false});

  final String name;
  final PaymentKind kind;
  final bool delete;
}

class _MethodDialog extends StatefulWidget {
  const _MethodDialog({this.method});

  final PaymentMethod? method;

  @override
  State<_MethodDialog> createState() => _MethodDialogState();
}

class _MethodDialogState extends State<_MethodDialog> {
  late final _name = TextEditingController(text: widget.method?.name ?? '');
  late PaymentKind _kind = widget.method?.kind ?? PaymentKind.other;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(_MethodEdit(name: name, kind: _kind));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppSheet(
      title: Text(widget.method == null ? 'Ödeme yöntemi ekle' : 'Ödeme yöntemini düzenle'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            autofocus: widget.method == null,
            decoration: const InputDecoration(labelText: 'Ad (ör. Yemek kartı)'),
          ),
          const SizedBox(height: AppSpacing.md),
          DropdownButtonFormField<PaymentKind>(
            initialValue: _kind,
            decoration: const InputDecoration(
              labelText: 'Tür',
              helperText: 'Cari: tutar seçilen cari hesaba borç yazılır',
            ),
            items: [
              for (final kind in PaymentKind.values)
                DropdownMenuItem(value: kind, child: Text(kind.label)),
            ],
            onChanged: (v) => setState(() => _kind = v ?? _kind),
          ),
        ],
      ),
      actions: [
        if (widget.method != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            onPressed: () => Navigator.of(context).pop(const _MethodEdit(delete: true)),
            child: const Text('Sil'),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: _submit, child: const Text('Kaydet')),
      ],
    );
  }
}
