import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/table_calls.dart';
import '../printing/print_dispatch.dart';
import '../../core/printing/print_service.dart';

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

class _CallsSheet extends ConsumerWidget {
  const _CallsSheet({this.tableId});

  final String? tableId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = (ref.watch(openCallsProvider).value ?? const <TableCall>[])
        .where((c) => tableId == null || c.tableId == tableId)
        .length;
    return AppSheet(
      title: Text(count == 0 ? 'Bekleyen istek yok' : 'Bekleyen istekler ($count)'),
      content: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
        child: QrRequestsList(tableId: tableId, shrinkWrap: true),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Kapat')),
      ],
    );
  }
}

/// Bekleyen QR istekleri listesi: ana ekrandaki "QR" sekmesi ve alttan açılan
/// pencere aynı listeyi kullanır. Sipariş onaylanınca masanın adisyonuna yazılır.
class QrRequestsList extends ConsumerStatefulWidget {
  const QrRequestsList({super.key, this.tableId, this.shrinkWrap = false, this.padding = EdgeInsets.zero});

  final String? tableId;
  final bool shrinkWrap;
  final EdgeInsetsGeometry padding;

  @override
  ConsumerState<QrRequestsList> createState() => _QrRequestsListState();
}

class _QrRequestsListState extends ConsumerState<QrRequestsList> {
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

  /// Onaylanan QR siparişinin mutfak / bar fişleri.
  Future<void> _printQr(TableCall call, String label) async {
    final items = {for (final i in await ref.read(menuItemsProvider.future)) i.id: i};
    final note = await printKitchenTickets(
      ref,
      tableLabel: label,
      source: 'QR sipariş',
      lines: [
        for (final (index, ci) in call.items.indexed)
          if (items[ci.menuItemId] != null)
            (
              items[ci.menuItemId]!,
              TicketLine(name: ci.name, quantity: ci.quantity, note: index == 0 ? call.note : null),
            ),
      ],
    ).catchError((Object e) => 'Fiş basılamadı: $e');
    if (note != null && mounted) showMessage(context, note);
  }

  @override
  Widget build(BuildContext context) {
    final calls = (ref.watch(openCallsProvider).value ?? const <TableCall>[])
        .where((c) => widget.tableId == null || c.tableId == widget.tableId)
        .toList();
    final areaNames = {for (final a in ref.watch(areasProvider).value ?? const <Area>[]) a.id: a.name};
    final tables = {
      for (final t in ref.watch(tablesProvider).value ?? const <DiningTable>[]) t.id: tableLabel(t, areaNames),
    };

    if (calls.isEmpty) {
      return ListView(
        shrinkWrap: widget.shrinkWrap,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: widget.padding,
        children: const [
          SizedBox(height: AppSpacing.xl),
          Icon(Icons.qr_code_2_rounded, size: 48, color: AppColors.muted),
          SizedBox(height: AppSpacing.md),
          Text(
            'Bekleyen QR isteği yok.\nMüşteriler QR menüden sipariş verince, garson çağırınca '
            'ya da hesap isteyince burada görünür.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted),
          ),
        ],
      );
    }

    Widget card(TableCall c) => CallCard(
          call: c,
          tableName: tables[c.tableId] ?? 'Masa',
          busy: _busy.contains(c.id),
          onDone: () => _run(c.id, () => resolveCall(c.id), 'İstek kapatıldı'),
          onAccept: () => _run(c.id, () async {
            await acceptQrOrder(c.id);
            await _printQr(c, tables[c.tableId] ?? 'Masa');
          }, '${tables[c.tableId] ?? 'Masa'} adisyonuna yazıldı'),
          onReject: () => _run(c.id, () => resolveCall(c.id, reject: true), 'Sipariş reddedildi'),
        );

    if (widget.shrinkWrap) {
      return ListView.separated(
        shrinkWrap: true,
        padding: widget.padding,
        itemCount: calls.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
        itemBuilder: (context, i) => card(calls[i]),
      );
    }
    // Ana ekran sekmesi: genişse yan yana sütunlar.
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 380).floor().clamp(1, 4);
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: widget.padding,
          child: Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.md,
            children: [
              for (final c in calls)
                SizedBox(
                  width: (constraints.maxWidth - widget.padding.horizontal - AppSpacing.md * (columns - 1)) / columns,
                  child: card(c),
                ),
            ],
          ),
        );
      },
    );
  }
}

class CallCard extends StatelessWidget {
  const CallCard({super.key, 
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
        borderRadius: BorderRadius.zero,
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
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.zero),
                child: Icon(callIcon(call.kind), color: color),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tableName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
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
                    label: const Text('Onayla, masaya yaz'),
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
