import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/table_calls.dart';

IconData callIcon(CallKind kind) => switch (kind) {
      CallKind.waiter => Icons.notifications_active_rounded,
      CallKind.bill => Icons.receipt_long_rounded,
      CallKind.order => Icons.shopping_bag_rounded,
    };

Color callColor(CallKind kind) => switch (kind) {
      CallKind.waiter => AppColors.red,
      CallKind.bill => AppColors.purple,
      CallKind.order => AppColors.green,
    };

/// Bekleyen QR istekleri (alttan açılır). [tableId] verilirse yalnız o masa.
Future<void> showCallsSheet(BuildContext context, {String? tableId}) {
  return showAppSheet<void>(
    context: context,
    builder: (context) => _CallsSheet(tableId: tableId),
  );
}

class _CallsSheet extends ConsumerStatefulWidget {
  const _CallsSheet({this.tableId});

  final String? tableId;

  @override
  ConsumerState<_CallsSheet> createState() => _CallsSheetState();
}

class _CallsSheetState extends ConsumerState<_CallsSheet> {
  final _busy = <String>{};

  Future<void> _run(String id, Future<void> Function() action, String success) async {
    setState(() => _busy.add(id));
    final ok = await runAction(context, action, success: success);
    if (mounted) {
      setState(() => _busy.remove(id));
      if (ok) {
        ref.invalidate(openCallsProvider);
        ref.invalidate(openOrdersProvider);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final calls = (ref.watch(openCallsProvider).value ?? const <TableCall>[])
        .where((c) => widget.tableId == null || c.tableId == widget.tableId)
        .toList();
    final tables = {for (final t in ref.watch(tablesProvider).value ?? const <DiningTable>[]) t.id: t.name};

    return AppSheet(
      title: Text(calls.isEmpty ? 'Bekleyen istek yok' : 'Bekleyen istekler (${calls.length})'),
      content: calls.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
              child: Text('Müşteriler QR menüden garson çağırınca, hesap isteyince ya da sipariş verince burada görünür.',
                  textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
            )
          : ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: calls.length,
                separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
                itemBuilder: (context, i) => _CallCard(
                  call: calls[i],
                  tableName: tables[calls[i].tableId] ?? 'Masa',
                  busy: _busy.contains(calls[i].id),
                  onDone: () => _run(calls[i].id, () => resolveCall(calls[i].id), 'İstek kapatıldı'),
                  onAccept: () => _run(calls[i].id, () => acceptQrOrder(calls[i].id), 'Sipariş adisyona eklendi'),
                  onReject: () => _run(calls[i].id, () => resolveCall(calls[i].id, reject: true), 'Sipariş reddedildi'),
                ),
              ),
            ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Kapat')),
      ],
    );
  }
}

class _CallCard extends StatelessWidget {
  const _CallCard({
    required this.call,
    required this.tableName,
    required this.busy,
    required this.onDone,
    required this.onAccept,
    required this.onReject,
  });

  final TableCall call;
  final String tableName;
  final bool busy;
  final VoidCallback onDone;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final color = callColor(call.kind);
    final minutes = DateTime.now().difference(call.createdAt).inMinutes;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.5), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                child: Icon(callIcon(call.kind), color: color),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tableName.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    Text('${call.kind.label} · ${minutes < 1 ? 'şimdi' : '$minutes dk önce'}',
                        style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                  ],
                ),
              ),
              if (call.kind != CallKind.order)
                FilledButton(onPressed: busy ? null : onDone, child: const Text('Tamam')),
            ],
          ),
          if (call.kind == CallKind.order) ...[
            const SizedBox(height: AppSpacing.sm),
            for (final item in call.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Text('${item.quantity} ×', style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: Text(item.name)),
                    Text(formatKurus(item.unitPriceKurus * item.quantity)),
                  ],
                ),
              ),
            if (call.note != null && call.note!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text('Not: ${call.note}', style: const TextStyle(color: AppColors.muted)),
              ),
            const Divider(height: AppSpacing.lg),
            Row(
              children: [
                const Text('Toplam', style: TextStyle(fontWeight: FontWeight.w600)),
                const Spacer(),
                Text(formatKurus(call.totalKurus), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
                    onPressed: busy ? null : onReject,
                    child: const Text('Reddet'),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: AppColors.green),
                    onPressed: busy ? null : onAccept,
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Onayla, adisyona ekle'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
