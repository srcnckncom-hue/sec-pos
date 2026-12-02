import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/supabase/realtime.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/status_colors.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/order_api.dart';
import '../../data/order_models.dart';
import '../../data/providers.dart';
import '../auth/session.dart';
import 'item_select_sheet.dart';
import 'menu_picker_screen.dart';
import 'payment_sheet.dart';

/// Masa içi: adisyon kalemleri, toplamlar ve tüm masa işlemleri.
class OrderScreen extends ConsumerStatefulWidget {
  const OrderScreen({super.key, required this.table});

  final DiningTable table;

  @override
  ConsumerState<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends ConsumerState<OrderScreen> {
  String? _selectedOrderId;
  bool _busy = false;
  OrderChangesSubscription? _subscription;

  String get _tableId => widget.table.id;

  @override
  void initState() {
    super.initState();
    final session = ref.read(staffSessionProvider).value;
    if (session != null) {
      _subscription = OrderChangesSubscription(
        channelName: 'table-$_tableId',
        businessId: session.businessId,
        onChange: () {
          if (mounted) ref.invalidate(tableOrdersProvider(_tableId));
        },
      );
    }
  }

  @override
  void dispose() {
    _subscription?.close();
    super.dispose();
  }

  void _reload() {
    ref.invalidate(tableOrdersProvider(_tableId));
    ref.invalidate(openOrdersProvider);
  }

  /// İşlemi çalıştırır, hata varsa gösterir, sonra yeniler.
  Future<bool> _run(Future<void> Function() action, {String? success}) async {
    setState(() => _busy = true);
    final ok = await runAction(context, action, success: success);
    if (mounted) setState(() => _busy = false);
    _reload();
    return ok;
  }

  // ------------------------------------------------------------ işlemler

  Future<void> _addItems(TableOrder? order) async {
    final cart = await Navigator.of(context).push<List<CartLine>>(
      MaterialPageRoute(builder: (_) => MenuPickerScreen(title: widget.table.name)),
    );
    if (cart == null || cart.isEmpty || !mounted) return;
    await _run(() async {
      final orderId = order?.id ?? await openOrder(_tableId);
      await addOrderItems(orderId, cart);
      _selectedOrderId = orderId;
    }, success: 'Sipariş gönderildi');
  }

  Future<void> _pay(TableOrder order, {PaymentKind? kind}) async {
    final request = await showPaymentSheet(
      context,
      remainingKurus: order.remainingKurus,
      initialKind: kind,
      title: kind == PaymentKind.account ? 'Cariye aktar' : 'Ödeme al',
    );
    if (request == null || !mounted) return;
    await _submitPayment(order, request);
  }

  Future<void> _payByItems(TableOrder order) async {
    final items = await showItemSelectSheet(
      context,
      title: 'Ödenecek kalemleri seçin',
      confirmLabel: 'Devam',
      lines: order.lines,
      showAmount: true,
    );
    if (items == null || items.isEmpty || !mounted) return;
    final amount = order.lines.fold<int>(0, (sum, l) => sum + l.amountFor(items[l.id] ?? 0));
    final request = await showPaymentSheet(
      context,
      remainingKurus: order.remainingKurus,
      fixedAmountKurus: amount,
      title: 'Kalem seçerek ödeme',
    );
    if (request == null || !mounted) return;
    await _submitPayment(order, request, items: items);
  }

  Future<void> _submitPayment(
    TableOrder order,
    PaymentRequest request, {
    Map<String, int>? items,
  }) async {
    PaymentResult? result;
    final ok = await _run(() async {
      result = await addPayment(
        orderId: order.id,
        methodId: request.method.id,
        amountKurus: request.amountKurus,
        tipKurus: request.tipKurus,
        accountId: request.accountId,
        items: items,
      );
    });
    if (!ok || !mounted || result == null) return;
    if (result!.closed) {
      showMessage(context, 'Hesap kapandı (${request.method.name} ${formatKurus(result!.amountKurus)})');
      _selectedOrderId = null;
      await _popIfEmpty();
    } else {
      showMessage(context, 'Ödeme alındı. Kalan: ${formatKurus(result!.remainingKurus)}');
    }
  }

  Future<void> _split(TableOrder order) async {
    final items = await showItemSelectSheet(
      context,
      title: 'Yeni adisyona ayrılacak kalemler',
      confirmLabel: 'Adisyonu ayır',
      lines: order.lines,
      forbidAll: true,
    );
    if (items == null || items.isEmpty || !mounted) return;
    await _run(() async {
      _selectedOrderId = await splitOrder(order.id, items);
    }, success: 'Adisyon ayrıldı');
  }

  Future<void> _move(TableOrder order) async {
    final target = await showModalBottomSheet<DiningTable>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MoveTableSheet(currentTableId: _tableId),
    );
    if (target == null || !mounted) return;

    final occupied = (ref.read(openOrdersProvider).value ?? const <OrderSummary>[])
        .any((o) => o.tableId == target.id);
    if (occupied) {
      final confirmed = await confirmDialog(
        context,
        title: 'Masaları birleştir',
        message: '${target.name} dolu. Bu adisyon oradaki adisyonla birleştirilecek.',
        confirmLabel: 'Birleştir',
        destructive: false,
      );
      if (!confirmed || !mounted) return;
    }
    final ok = await _run(
      () => moveOrder(order.id, target.id),
      success: '${target.name} masasına taşındı',
    );
    if (ok) {
      _selectedOrderId = null;
      await _popIfEmpty();
    }
  }

  Future<void> _editNote(TableOrder order) async {
    final note = await nameDialog(
      context,
      title: 'Masa notu',
      label: 'Not (boş bırakılırsa silinir)',
      initial: order.note ?? '',
      allowEmpty: true,
    );
    if (note == null || !mounted) return;
    await _run(() => setOrderNote(order.id, note));
  }

  Future<void> _close(TableOrder order) async {
    final confirmed = await confirmDialog(
      context,
      title: 'Adisyonu kapat',
      message: order.hasItems
          ? 'Ödenecek tutar kalmadı. Adisyon kapatılsın mı?'
          : 'Adisyonda ürün yok. Kapatılsın mı?',
      confirmLabel: 'Kapat',
      destructive: false,
    );
    if (!confirmed || !mounted) return;
    final ok = await _run(() => closeOrder(order.id), success: 'Adisyon kapatıldı');
    if (ok) {
      _selectedOrderId = null;
      await _popIfEmpty();
    }
  }

  /// Masada başka açık adisyon kalmadıysa ana ekrana döner.
  Future<void> _popIfEmpty() async {
    final orders = await ref.read(tableOrdersProvider(_tableId).future);
    if (orders.isEmpty && mounted) Navigator.of(context).pop();
  }

  Future<void> _lineActions(TableOrder order, OrderLine line, StaffSession session) async {
    if (line.isCancelled) return;
    final canManage = session.canTakePayment;
    final paid = line.paidQuantity > 0;

    final action = await showModalBottomSheet<_LineAction>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('${line.quantity} × ${line.name}',
                  style: Theme.of(context).textTheme.titleMedium),
              subtitle: Text(line.status.label),
            ),
            const Divider(height: 1),
            if (line.status != ItemStatus.served)
              ListTile(
                leading: const Icon(Icons.room_service_outlined),
                title: const Text('Servis edildi'),
                onTap: () => Navigator.of(context).pop(_LineAction.served),
              ),
            if (canManage && line.unpaidQuantity > 0)
              ListTile(
                leading: const Icon(Icons.cancel_outlined),
                title: const Text('İptal et'),
                onTap: () => Navigator.of(context).pop(_LineAction.cancel),
              ),
            if (canManage && !paid)
              ListTile(
                leading: const Icon(Icons.card_giftcard),
                title: Text(line.isComplimentary ? 'İkramı kaldır' : 'İkram yap'),
                onTap: () => Navigator.of(context).pop(_LineAction.complimentary),
              ),
            if (canManage && !paid && !line.isComplimentary)
              ListTile(
                leading: const Icon(Icons.percent),
                title: Text(line.discountKurus > 0 ? 'İndirimi değiştir' : 'İndirim yap'),
                onTap: () => Navigator.of(context).pop(_LineAction.discount),
              ),
            if (paid)
              const ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('Ödemesi alınmış kalemde ikram/indirim yapılamaz.'),
              ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;

    switch (action) {
      case _LineAction.served:
        await _run(() => setItemStatus(line.id, ItemStatus.served));
      case _LineAction.complimentary:
        await _run(() => setItemComplimentary(line.id, !line.isComplimentary));
      case _LineAction.cancel:
        final result = await showDialog<(int, String)>(
          context: context,
          builder: (_) => _CancelDialog(line: line),
        );
        if (result == null || !mounted) return;
        await _run(() => cancelOrderItem(line.id, result.$1, result.$2), success: 'İptal edildi');
      case _LineAction.discount:
        final discount = await showDialog<int>(
          context: context,
          builder: (_) => _DiscountDialog(line: line),
        );
        if (discount == null || !mounted) return;
        await _run(() => setItemDiscount(line.id, discount));
    }
  }

  // ------------------------------------------------------------ görünüm

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(staffSessionProvider).value;
    final ordersAsync = ref.watch(tableOrdersProvider(_tableId));

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.table.name),
        actions: [
          IconButton(tooltip: 'Yenile', icon: const Icon(Icons.refresh), onPressed: _reload),
        ],
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(3),
                child: LinearProgressIndicator(minHeight: 3),
              )
            : null,
      ),
      body: session == null
          ? const SizedBox.shrink()
          : AsyncView<List<TableOrder>>(
              value: ordersAsync,
              onRetry: _reload,
              builder: (orders) {
                if (orders.isEmpty) return _emptyTable(session);
                final order = orders.firstWhere(
                  (o) => o.id == _selectedOrderId,
                  orElse: () => orders.first,
                );
                return _orderView(orders, order, session);
              },
            ),
    );
  }

  Widget _emptyTable(StaffSession session) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const EmptyState(icon: Icons.table_restaurant_outlined, message: 'Masa boş.'),
          if (session.canTakeOrders)
            FilledButton.icon(
              onPressed: _busy ? null : () => _addItems(null),
              icon: const Icon(Icons.add),
              label: const Text('Sipariş al'),
            ),
        ],
      ),
    );
  }

  Widget _orderView(List<TableOrder> orders, TableOrder order, StaffSession session) {
    final theme = Theme.of(context);
    final active = order.lines.where((l) => !l.isCancelled).toList();
    final cancelled = order.lines.where((l) => l.isCancelled).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (orders.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
            child: Row(
              children: [
                for (final o in orders)
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.sm),
                    child: ChoiceChip(
                      label: Text('Adisyon ${o.label ?? ''} · ${formatKurus(o.remainingKurus)}'),
                      selected: o.id == order.id,
                      onSelected: (_) => setState(() => _selectedOrderId = o.id),
                    ),
                  ),
              ],
            ),
          ),
        if (order.note != null)
          Container(
            margin: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondary.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                const Icon(Icons.sticky_note_2_outlined, size: 20),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(order.note!)),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              _reload();
              await ref.read(tableOrdersProvider(_tableId).future);
            },
            child: ListView(
              children: [
                if (active.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(AppSpacing.xl),
                    child: Text('Bu adisyonda ürün yok.', textAlign: TextAlign.center),
                  ),
                for (final line in active)
                  _LineTile(line: line, onTap: () => _lineActions(order, line, session)),
                if (cancelled.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 0),
                    child: Text('İptal edilenler', style: theme.textTheme.labelMedium),
                  ),
                  for (final line in cancelled) _LineTile(line: line, onTap: null),
                ],
              ],
            ),
          ),
        ),
        _Totals(order: order),
        _Actions(
          order: order,
          session: session,
          busy: _busy,
          onAdd: () => _addItems(order),
          onPay: () => _pay(order),
          onPayByItems: () => _payByItems(order),
          onAccount: () => _pay(order, kind: PaymentKind.account),
          onMove: () => _move(order),
          onSplit: () => _split(order),
          onNote: () => _editNote(order),
          onClose: () => _close(order),
        ),
      ],
    );
  }
}

enum _LineAction { served, cancel, complimentary, discount }

class _LineTile extends StatelessWidget {
  const _LineTile({required this.line, required this.onTap});

  final OrderLine line;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = context.statusColors;
    final cancelled = line.isCancelled;
    final details = <String>[
      if (line.note != null) 'Not: ${line.note}',
      if (!cancelled) line.status.label,
      if (line.isComplimentary) 'İkram',
      if (line.discountKurus > 0) 'İndirim ${formatKurus(line.discountKurus)}',
      if (line.isFullyPaid) 'Ödendi' else if (line.paidQuantity > 0) '${line.paidQuantity} adet ödendi',
      if (cancelled && line.cancelReason != null) line.cancelReason!,
    ];
    final statusColor = switch (line.status) {
      ItemStatus.ready => status.empty,
      ItemStatus.preparing => status.billRequested,
      ItemStatus.cancelled => theme.disabledColor,
      _ => theme.colorScheme.outline,
    };
    final textStyle = cancelled
        ? TextStyle(color: theme.disabledColor, decoration: TextDecoration.lineThrough)
        : null;

    return ListTile(
      onTap: onTap,
      leading: SizedBox(
        width: 40,
        child: Text(
          '${line.quantity}×',
          style: theme.textTheme.titleMedium?.merge(textStyle),
        ),
      ),
      title: Text(line.name, style: textStyle),
      subtitle: details.isEmpty
          ? null
          : Text(
              details.join(' · '),
              style: TextStyle(color: line.isFullyPaid ? status.empty : statusColor),
            ),
      trailing: Text(
        formatKurus(line.lineTotalKurus),
        style: theme.textTheme.titleSmall?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ).merge(textStyle),
      ),
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals({required this.order});

  final TableOrder order;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const tabular = [FontFeature.tabularFigures()];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Toplam ${formatKurus(order.totalKurus)}',
                    style: theme.textTheme.bodyMedium?.copyWith(fontFeatures: tabular)),
                if (order.paidKurus > 0)
                  Text('Ödenen ${formatKurus(order.paidKurus)}',
                      style: theme.textTheme.bodyMedium?.copyWith(fontFeatures: tabular)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('Kalan', style: theme.textTheme.labelMedium),
              Text(
                formatKurus(order.remainingKurus),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: tabular,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.order,
    required this.session,
    required this.busy,
    required this.onAdd,
    required this.onPay,
    required this.onPayByItems,
    required this.onAccount,
    required this.onMove,
    required this.onSplit,
    required this.onNote,
    required this.onClose,
  });

  final TableOrder order;
  final StaffSession session;
  final bool busy;
  final VoidCallback onAdd;
  final VoidCallback onPay;
  final VoidCallback onPayByItems;
  final VoidCallback onAccount;
  final VoidCallback onMove;
  final VoidCallback onSplit;
  final VoidCallback onNote;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final canOrder = session.canTakeOrders;
    final canPay = session.canTakePayment;
    final hasRemaining = order.remainingKurus > 0;
    VoidCallback? guard(VoidCallback action, [bool enabled = true]) =>
        busy || !enabled ? null : action;

    Widget secondary(IconData icon, String label, VoidCallback? onPressed) => OutlinedButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 18),
          label: Text(label),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
        );

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (canOrder)
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: guard(onAdd),
                      icon: const Icon(Icons.add),
                      label: const Text('Ürün ekle'),
                    ),
                  ),
                if (canOrder && canPay) const SizedBox(width: AppSpacing.sm),
                if (canPay)
                  Expanded(
                    child: hasRemaining || !order.hasItems
                        ? FilledButton.icon(
                            onPressed: hasRemaining ? guard(onPay) : guard(onClose),
                            icon: Icon(hasRemaining ? Icons.payments_outlined : Icons.check),
                            label: Text(hasRemaining ? 'Ödeme al' : 'Kapat'),
                          )
                        : FilledButton.icon(
                            onPressed: guard(onClose),
                            icon: const Icon(Icons.check),
                            label: const Text('Kapat'),
                          ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (canPay)
                  secondary(Icons.checklist, 'Kalem seç öde', guard(onPayByItems, hasRemaining)),
                if (canPay)
                  secondary(Icons.account_balance_wallet_outlined, 'Cariye aktar',
                      guard(onAccount, hasRemaining)),
                if (canOrder)
                  secondary(Icons.swap_horiz, 'Masa taşı', guard(onMove, order.hasItems)),
                if (canOrder)
                  secondary(Icons.call_split, 'Adisyonu ayır', guard(onSplit, order.hasItems)),
                if (canOrder) secondary(Icons.sticky_note_2_outlined, 'Not', guard(onNote)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MoveTableSheet extends ConsumerWidget {
  const _MoveTableSheet({required this.currentTableId});

  final String currentTableId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final areas = ref.watch(areasProvider).value ?? const <Area>[];
    final tables = ref.watch(tablesProvider).value ?? const <DiningTable>[];
    final open = ref.watch(openOrdersProvider).value ?? const <OrderSummary>[];
    final occupied = {for (final o in open) o.tableId};
    final theme = Theme.of(context);
    final status = context.statusColors;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
          children: [
            Text('Hangi masaya taşınsın?', style: theme.textTheme.titleLarge),
            for (final area in areas) ...[
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm),
                child: Text(area.name, style: theme.textTheme.labelLarge),
              ),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final table in tables.where(
                    (t) => t.areaId == area.id && t.id != currentTableId,
                  ))
                    ActionChip(
                      avatar: Icon(
                        Icons.circle,
                        size: 12,
                        color: occupied.contains(table.id) ? status.occupied : status.empty,
                      ),
                      label: Text(table.name),
                      onPressed: () => Navigator.of(context).pop(table),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CancelDialog extends StatefulWidget {
  const _CancelDialog({required this.line});

  final OrderLine line;

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  late int _quantity = widget.line.unpaidQuantity;
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final max = widget.line.unpaidQuantity;
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text('${widget.line.name} iptal'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (max > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: _quantity > 1 ? () => setState(() => _quantity--) : null,
                ),
                Text('$_quantity adet', style: Theme.of(context).textTheme.titleMedium),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: _quantity < max ? () => setState(() => _quantity++) : null,
                ),
              ],
            ),
          TextField(
            controller: _reason,
            decoration: const InputDecoration(labelText: 'Sebep (ör. yanlış sipariş)'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
          onPressed: () => Navigator.of(context).pop((_quantity, _reason.text.trim())),
          child: const Text('İptal et'),
        ),
      ],
    );
  }
}

class _DiscountDialog extends StatefulWidget {
  const _DiscountDialog({required this.line});

  final OrderLine line;

  @override
  State<_DiscountDialog> createState() => _DiscountDialogState();
}

class _DiscountDialogState extends State<_DiscountDialog> {
  late final _amount = TextEditingController(
    text: widget.line.discountKurus > 0 ? kurusToInput(widget.line.discountKurus) : '',
  );
  String? _error;

  int get _gross => widget.line.unitPriceKurus * widget.line.quantity;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _percent(int percent) {
    setState(() => _amount.text = kurusToInput((_gross * percent / 100).round()));
  }

  void _submit() {
    final text = _amount.text.trim();
    final value = text.isEmpty ? 0 : parseKurus(text);
    if (value == null || value > _gross) {
      setState(() => _error = 'En fazla ${formatKurus(_gross)}');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${widget.line.name} indirim'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Satır tutarı: ${formatKurus(_gross)}'),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final p in const [10, 20, 50])
                ActionChip(label: Text('%$p'), onPressed: () => _percent(p)),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'İndirim tutarı (0 = kaldır)',
              suffixText: '₺',
              errorText: _error,
            ),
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
