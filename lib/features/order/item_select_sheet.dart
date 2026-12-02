import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../core/theme/app_spacing.dart';
import '../../data/order_models.dart';

/// Kalem + adet seçimi. Adisyonu ayırma ve kalem seçerek ödeme için.
/// Dönen değer: kalem id => adet (yalnız 0'dan büyükler).
Future<Map<String, int>?> showItemSelectSheet(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  required List<OrderLine> lines,
  bool showAmount = false,
  bool forbidAll = false,
}) {
  return showModalBottomSheet<Map<String, int>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ItemSelectSheet(
      title: title,
      confirmLabel: confirmLabel,
      lines: lines.where((l) => l.unpaidQuantity > 0).toList(),
      showAmount: showAmount,
      forbidAll: forbidAll,
    ),
  );
}

class _ItemSelectSheet extends StatefulWidget {
  const _ItemSelectSheet({
    required this.title,
    required this.confirmLabel,
    required this.lines,
    required this.showAmount,
    required this.forbidAll,
  });

  final String title;
  final String confirmLabel;
  final List<OrderLine> lines;
  final bool showAmount;
  final bool forbidAll;

  @override
  State<_ItemSelectSheet> createState() => _ItemSelectSheetState();
}

class _ItemSelectSheetState extends State<_ItemSelectSheet> {
  final Map<String, int> _selected = {};

  int get _amount => widget.lines.fold(0, (sum, l) => sum + l.amountFor(_selected[l.id] ?? 0));

  bool get _isAll => widget.lines.every((l) => (_selected[l.id] ?? 0) == l.unpaidQuantity);

  bool get _hasSelection => _selected.values.any((q) => q > 0);

  void _set(OrderLine line, int quantity) {
    final value = quantity < 0
        ? 0
        : quantity > line.unpaidQuantity
            ? line.unpaidQuantity
            : quantity;
    setState(() => _selected[line.id] = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blockedAll = widget.forbidAll && _isAll;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: Text(widget.title, style: theme.textTheme.titleLarge),
            ),
            const SizedBox(height: AppSpacing.sm),
            Flexible(
              child: widget.lines.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(AppSpacing.xl),
                      child: Text('Seçilebilecek kalem yok.', textAlign: TextAlign.center),
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final line in widget.lines)
                          ListTile(
                            title: Text(line.name),
                            subtitle: Text(
                              'Kalan ${line.unpaidQuantity} adet · ${formatKurus(line.amountFor(line.unpaidQuantity))}',
                            ),
                            onTap: () => _set(
                              line,
                              (_selected[line.id] ?? 0) == line.unpaidQuantity ? 0 : line.unpaidQuantity,
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline),
                                  onPressed: () => _set(line, (_selected[line.id] ?? 0) - 1),
                                ),
                                SizedBox(
                                  width: 28,
                                  child: Text(
                                    '${_selected[line.id] ?? 0}',
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.titleMedium,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.add_circle_outline),
                                  onPressed: () => _set(line, (_selected[line.id] ?? 0) + 1),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
            if (blockedAll)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: Text(
                  'Tüm kalemler seçildi. Bunun yerine masayı taşıyın.',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: FilledButton(
                onPressed: !_hasSelection || blockedAll
                    ? null
                    : () => Navigator.of(context).pop(
                          Map<String, int>.fromEntries(
                            _selected.entries.where((e) => e.value > 0),
                          ),
                        ),
                child: Text(
                  widget.showAmount && _hasSelection
                      ? '${widget.confirmLabel} · ${formatKurus(_amount)}'
                      : widget.confirmLabel,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
