import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/supabase/menu_images.dart';
import '../../core/supabase/realtime.dart';
import '../../core/text/normalize.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/status_colors.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/order_api.dart';
import '../../data/order_models.dart';
import '../../data/providers.dart';
import '../auth/session.dart';
import 'item_select_sheet.dart';
import 'payment_sheet.dart';
import '../../core/widgets/qr_source_chip.dart';
import 'cart_edit_sheet.dart';
import '../../core/printing/print_service.dart';
import '../../data/settings_data.dart';
import '../printing/print_dispatch.dart';
import '../calls/calls_sheet.dart';
import '../desktop/desktop_theme.dart';
import '../desktop/desktop_frame.dart';
import '../../data/campaigns.dart';

const _favorites = '__favoriler__';

/// Masa içi tek ekran: solda ana kategoriler, sağ üstte alt kategori ve
/// ürün kartları, sağ altta adisyon ve işlem düğmeleri.
/// Ürüne dokunulunca adisyona "gönderilmedi" olarak eklenir; "Siparişi
/// gönder" ile mutfağa/bara gider.
class OrderScreen extends ConsumerStatefulWidget {
  const OrderScreen({super.key, required this.table});

  final DiningTable table;

  @override
  ConsumerState<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends ConsumerState<OrderScreen> {
  final Map<String, CartLine> _cart = {};
  final _search = TextEditingController();
  String? _rootId;
  final List<String> _path = [];
  String? _selectedOrderId;
  bool _busy = false;

  /// Adisyonda işaretlenen kalemler (toplu ödeme / silme).
  final Set<String> _checked = {};

  /// Adisyon açılmadan "otel müşterisi" seçildiyse ilk gönderimde uygulanır.
  bool _pendingHotel = false;
  String? _pendingRoom;
  OrderChangesSubscription? _subscription;

  String get _tableId => widget.table.id;
  int get _cartCount => _cart.values.fold(0, (sum, l) => sum + l.quantity);
  int get _cartTotal => _cart.values.fold(0, (sum, l) => sum + l.totalKurus);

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
    _search.dispose();
    super.dispose();
  }

  void _reload() {
    ref.invalidate(tableOrdersProvider(_tableId));
    ref.invalidate(openOrdersProvider);
  }

  Future<bool> _run(Future<void> Function() action, {String? success}) async {
    setState(() => _busy = true);
    final ok = await runAction(context, action, success: success);
    if (mounted) setState(() => _busy = false);
    _reload();
    return ok;
  }

  // ------------------------------------------------------------- sepet

  void _addToCart(MenuItem item) {
    if (!item.available) {
      showMessage(context, '${item.name} stokta yok');
      return;
    }
    setState(() {
      final line = _cart[item.id];
      if (line == null) {
        final categories = {for (final c in ref.read(menuCategoriesProvider).value ?? const <MenuCategory>[]) c.id: c};
        final cp = campaignPriceFor(item, ref.read(campaignsProvider).value ?? const <Campaign>[], categories);
        _cart[item.id] = CartLine(item: item)..campaignKurus = cp?.price;
      } else {
        line.quantity++;
      }
    });
  }

  void _changeCart(CartLine line, int delta) {
    setState(() {
      line.quantity += delta;
      if (line.quantity <= 0) _cart.remove(line.item.id);
    });
  }

  bool get _canEditPrice => ref.read(staffSessionProvider).value?.canTakePayment ?? false;

  Future<void> _editCart(CartLine line) async {
    final saved = await showCartLineEditor(context, line, canEditPrice: _canEditPrice);
    if (saved && mounted) setState(() {});
  }

  Future<void> _cartQuantity(CartLine line) async {
    final value = await showQuantityPad(context, title: line.item.name, initial: line.quantity);
    if (value != null && mounted) setState(() => line.quantity = value);
  }

  Future<void> _cartPrice(CartLine line) async {
    if (!_canEditPrice) return;
    final value = await showPricePad(
      context,
      title: line.item.name,
      initialKurus: line.customPriceKurus ?? line.baseKurus,
    );
    if (value != null && mounted) {
      setState(() => line.customPriceKurus = value == line.baseKurus ? null : value);
    }
  }

  /// Gönderilmiş kalemin adedi (tuş takımı). Azaltma iptal olarak kaydedilir.
  Future<void> _lineQuantity(OrderLine line) async {
    if (line.isCancelled) return;
    final value = await showQuantityPad(context, title: line.name, initial: line.quantity);
    if (value == null || value == line.quantity || !mounted) return;
    await _run(() => updateOrderItem(line.id, value), success: '${line.name}: $value adet');
  }

  /// Gönderilmiş kalemin birim fiyatı (tuş takımı; patron/kasa, ödenmemiş kalem).
  Future<void> _linePrice(OrderLine line) async {
    if (line.isCancelled || !_canEditPrice) return;
    if (line.paidQuantity > 0) {
      showMessage(context, 'Ödemesi alınmış kalemin fiyatı değiştirilemez');
      return;
    }
    final value = await showPricePad(context, title: line.name, initialKurus: line.unitPriceKurus);
    if (value == null || value == line.unitPriceKurus || !mounted) return;
    await _run(
      () => updateOrderItem(line.id, line.quantity, unitPriceKurus: value),
      success: '${line.name}: ${formatKurus(value)}',
    );
  }

  // ------------------------------------------------- işaretli kalemler

  void _toggleCheck(OrderLine line) => setState(() {
        if (!_checked.remove(line.id)) _checked.add(line.id);
      });

  /// İşaretli kalemlerin ödenmemiş adetleri.
  Map<String, int> _checkedItems(TableOrder order) => {
        for (final l in order.lines)
          if (_checked.contains(l.id) && l.unpaidQuantity > 0) l.id: l.unpaidQuantity,
      };

  Future<void> _payChecked(TableOrder order) async {
    final items = _checkedItems(order);
    if (items.isEmpty) return;
    final amount = order.lines.fold<int>(0, (sum, l) => sum + l.amountFor(items[l.id] ?? 0));
    final request = await showPaymentSheet(
      context,
      remainingKurus: order.remainingKurus,
      fixedAmountKurus: amount,
      title: 'Seçili ${items.length} kalemin hesabı',
    );
    if (request == null || !mounted) return;
    await _submitPayment(order, request, items: items);
    if (mounted) setState(_checked.clear);
  }

  Future<void> _cancelChecked(TableOrder order) async {
    final items = _checkedItems(order);
    if (items.isEmpty) return;
    final reason = await nameDialog(
      context,
      title: 'Seçili ${items.length} kalem iptal edilsin mi?',
      label: 'İptal sebebi (ör. Yanlış sipariş)',
      allowEmpty: true,
    );
    if (reason == null || !mounted) return;
    final ok = await _run(() async {
      for (final entry in items.entries) {
        await cancelOrderItem(entry.key, entry.value, reason);
      }
    }, success: '${items.length} kalem iptal edildi');
    if (ok && mounted) setState(_checked.clear);
  }

  Future<void> _sendCart(TableOrder? order) async {
    if (_cart.isEmpty) return;
    final lines = _cart.values.toList();
    final ok = await _run(() async {
      final orderId = order?.id ?? await openOrder(_tableId);
      if (order == null && _pendingHotel) {
        await setOrderHotel(orderId, true, room: _pendingRoom);
      }
      await addOrderItems(orderId, lines);
      _selectedOrderId = orderId;
    }, success: 'Sipariş gönderildi');
    if (ok) {
      _pendingHotel = false;
      _pendingRoom = null;
    }
    if (ok && mounted) {
      // Mutfak / bar fişleri (kategoriye atanmış yazıcılara).
      final note = await printKitchenTickets(
        ref,
        tableLabel: _tableLabel,
        lines: [
          for (final l in lines)
            (l.item, TicketLine(name: l.item.name, quantity: l.quantity, note: l.note, extraKurus: l.extraKurus)),
        ],
      ).catchError((Object e) => 'Fiş basılamadı: $e');
      if (!mounted) return;
      setState(_cart.clear);
      if (note != null) showMessage(context, note);
      Navigator.of(context).pop();
    }
  }

  // ---------------------------------------------------------- işlemler

  Future<void> _closeBill(TableOrder order) async {
    if (order.remainingKurus <= 0) {
      final ok = await _run(() => closeOrder(order.id), success: 'Adisyon kapatıldı');
      if (ok) await _afterClose();
      return;
    }
    await _pay(order);
  }

  Future<void> _pay(TableOrder order, {PaymentKind? kind}) async {
    final request = await showPaymentSheet(
      context,
      remainingKurus: order.remainingKurus,
      initialKind: kind,
      title: kind == PaymentKind.account ? 'Cariye aktar' : 'Hesabı kapat',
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

  Future<void> _submitPayment(TableOrder order, PaymentRequest request, {Map<String, int>? items}) async {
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
      // Masa kapanınca hesap fişi: Ayarlar > Yazıcılar > "Masa kapanınca adisyon yazıcısı".
      await _printBill(order, closed: true, paidNow: (request.method.name, result!.amountKurus), automatic: true);
      await _afterClose();
    } else {
      showMessage(context, 'Ödeme alındı. Kalan: ${formatKurus(result!.remainingKurus)}');
    }
  }

  /// Adisyon / hesap fişi yazdırır. [automatic]: masa kapanınca; yazıcı
  /// seçilmemişse sessiz geçer.
  Future<void> _printBill(
    TableOrder order, {
    required bool closed,
    (String, int)? paidNow,
    bool automatic = false,
  }) async {
    try {
      final settings = await ref.read(businessSettingsProvider.future);
      final printers = await ref.read(printersProvider.future);
      final printer = printers.where((p) => p.id == settings.closeReceiptPrinterId).firstOrNull ??
          (automatic ? null : printers.firstOrNull);
      if (printer == null) {
        if (!automatic && mounted) {
          showMessage(context, 'Yazıcı yok: Ayarlar > Yazıcılar bölümünden yazıcı ekleyin.');
        }
        return;
      }
      final business = await ref.read(businessProvider.future);
      final session = ref.read(staffSessionProvider).value;
      final bytes = billReceipt(
        business: business,
        settings: settings,
        tableLabel: _tableLabel,
        order: order,
        paperWidth: printer.paperWidth,
        closed: closed,
        staffName: ref.read(staffSessionProvider).value?.fullName,
        paidNow: paidNow,
      );
      final outcome = await dispatchPrint(
        printer: printer,
        bytes: bytes,
        businessId: business.id,
        staffId: session?.staffId,
        title: '${closed ? 'Hesap' : 'Adisyon'} · $_tableLabel',
      );
      if (!automatic && mounted) {
        showMessage(
          context,
          outcome == PrintOutcome.printed
              ? '"${printer.name}" yazıcısına gönderildi'
              : '"${printer.name}" yazıcı kuyruğuna gönderildi',
        );
      }
    } catch (e) {
      if (mounted) showMessage(context, 'Fiş yazdırılamadı: $e');
    }
  }

  void _printCurrent(TableOrder? order) {
    if (order == null) {
      showMessage(context, 'Yazdırılacak adisyon yok');
    } else {
      _printBill(order, closed: false);
    }
  }

  String get _tableLabel {
    final areas = {for (final a in ref.read(areasProvider).value ?? const <Area>[]) a.id: a.name};
    return tableLabel(widget.table, areas);
  }

  Future<void> _afterClose() async {
    _selectedOrderId = null;
    final orders = await ref.read(tableOrdersProvider(_tableId).future);
    if (orders.isEmpty && _cart.isEmpty && mounted) Navigator.of(context).pop();
  }

  Future<void> _trash(TableOrder? order, StaffSession session) async {
    if (_cart.isNotEmpty) {
      setState(_cart.clear);
      return;
    }
    if (order == null || !session.canTakePayment) return;
    final items = await showItemSelectSheet(
      context,
      title: 'İptal edilecek kalemler',
      confirmLabel: 'Devam',
      lines: order.lines,
    );
    if (items == null || items.isEmpty || !mounted) return;
    final reason = await nameDialog(
      context,
      title: 'İptal sebebi',
      label: 'ör. Yanlış sipariş',
      allowEmpty: true,
    );
    if (reason == null || !mounted) return;
    await _run(() async {
      for (final entry in items.entries) {
        await cancelOrderItem(entry.key, entry.value, reason);
      }
    }, success: 'İptal edildi');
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
    final target = await showAppSheet<DiningTable>(
      context: context,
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
    final ok = await _run(() => moveOrder(order.id, target.id), success: '${target.name} masasına taşındı');
    if (ok) await _afterClose();
  }

  bool _isHotel(TableOrder? order) => order?.isHotel ?? _pendingHotel;

  /// Otel müşterisi seç / kaldır (patron, kasa). Otel fiyatı girilmiş
  /// ürünler o fiyatla yazılır; ödenmemiş kalemler yeniden fiyatlanır.
  Future<void> _hotel(TableOrder? order) async {
    if (!_canEditPrice) {
      showMessage(context, 'Otel müşterisini patron ya da kasa seçebilir');
      return;
    }
    final result = await showAppSheet<(bool, String?)>(
      context: context,
      maxWidth: 440,
      builder: (_) => _HotelDialog(
        hotel: _isHotel(order),
        room: order == null ? _pendingRoom : order.hotelRoom,
      ),
    );
    if (result == null || !mounted) return;
    final (hotel, room) = result;
    if (order == null) {
      setState(() {
        _pendingHotel = hotel;
        _pendingRoom = hotel ? room : null;
      });
      showMessage(context, hotel ? 'Otel müşterisi: otel fiyatları uygulanacak' : 'Otel müşterisi kaldırıldı');
      return;
    }
    await _run(
      () => setOrderHotel(order.id, hotel, room: room),
      success: hotel ? 'Otel müşterisi: otel fiyatları uygulandı' : 'Otel fiyatları kaldırıldı',
    );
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

  Future<void> _more(TableOrder? order, StaffSession session) async {
    final hasOrder = order?.hasItems ?? false;
    final remaining = order?.remainingKurus ?? 0;
    final action = await showAppSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (session.canTakePayment && hasOrder && remaining > 0) ...[
              ListTile(
                leading: const Icon(Icons.payments_outlined),
                title: const Text('Kısmi ödeme al'),
                subtitle: const Text('Tutar, eşit bölme, bahşiş'),
                onTap: () => Navigator.of(context).pop('pay'),
              ),
              ListTile(
                leading: const Icon(Icons.checklist),
                title: const Text('Kalem seçerek öde'),
                onTap: () => Navigator.of(context).pop('items'),
              ),
            ],
            if (session.canTakeOrders && hasOrder)
              ListTile(
                leading: const Icon(Icons.call_split),
                title: const Text('Adisyonu ayır'),
                onTap: () => Navigator.of(context).pop('split'),
              ),
            if (session.canTakeOrders && order != null)
              ListTile(
                leading: const Icon(Icons.sticky_note_2_outlined),
                title: const Text('Masa notu'),
                onTap: () => Navigator.of(context).pop('note'),
              ),
            if (session.canTakePayment)
              ListTile(
                leading: const Icon(Icons.hotel_rounded),
                title: const Text('Otel müşterisi'),
                subtitle: Text(_isHotel(order) ? 'Açık · otel fiyatları' : 'Otel fiyatlarını uygula'),
                onTap: () => Navigator.of(context).pop('hotel'),
              ),
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text('Yenile'),
              onTap: () => Navigator.of(context).pop('reload'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'pay':
        await _pay(order!);
      case 'items':
        await _payByItems(order!);
      case 'split':
        await _split(order!);
      case 'note':
        await _editNote(order!);
      case 'hotel':
        await _hotel(order);
      case 'reload':
        _reload();
    }
  }

  /// Kaleme / kalem simgesine dokununca: fotoğraflı düzenleme penceresi
  /// (adet, fiyat, hızlı adet, işlemler).
  Future<void> _lineEditor(OrderLine line, StaffSession session) async {
    if (line.isCancelled) return;
    final item = (ref.read(menuItemsProvider).value ?? const <MenuItem>[])
        .where((i) => i.id == line.menuItemId)
        .firstOrNull;
    final edit = await showOrderLineEditor(context, line: line, item: item, canManage: session.canTakePayment);
    if (edit == null || !mounted) return;
    if (edit.action != null) {
      final preset = switch (edit.action) {
        'served' => _LineAction.served,
        'complimentary' => _LineAction.complimentary,
        'discount' => _LineAction.discount,
        _ => _LineAction.cancel,
      };
      await _lineActions(line, session, preset: preset);
      return;
    }
    if (edit.priceKurus == null && edit.quantity == line.quantity) return;
    await _run(
      () => updateOrderItem(line.id, edit.quantity, unitPriceKurus: edit.priceKurus),
      success: '${line.name} güncellendi',
    );
  }

  Future<void> _lineActions(OrderLine line, StaffSession session, {_LineAction? preset}) async {
    if (line.isCancelled) return;
    final canManage = session.canTakePayment;
    final paid = line.paidQuantity > 0;
    final action = preset ?? await showAppSheet<_LineAction>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('${line.quantity} × ${line.name}', style: Theme.of(context).textTheme.titleMedium),
              subtitle: Text(line.status.label),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.dialpad_rounded),
              title: const Text('Adet değiştir'),
              subtitle: Text('Şu an ${line.quantity} adet'),
              onTap: () => Navigator.of(context).pop(_LineAction.quantity),
            ),
            if (canManage && !paid)
              ListTile(
                leading: const Icon(Icons.sell_outlined),
                title: const Text('Fiyat değiştir'),
                subtitle: Text('Birim fiyat ${formatKurus(line.unitPriceKurus)}'),
                onTap: () => Navigator.of(context).pop(_LineAction.price),
              ),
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
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case _LineAction.quantity:
        await _lineQuantity(line);
      case _LineAction.price:
        await _linePrice(line);
      case _LineAction.served:
        await _run(() => setItemStatus(line.id, ItemStatus.served));
      case _LineAction.complimentary:
        await _run(() => setItemComplimentary(line.id, !line.isComplimentary));
      case _LineAction.cancel:
        final result = await showAppSheet<(int, String)>(
          context: context,
          builder: (_) => _CancelDialog(line: line),
        );
        if (result == null || !mounted) return;
        await _run(() => cancelOrderItem(line.id, result.$1, result.$2), success: 'İptal edildi');
      case _LineAction.discount:
        final discount = await showAppSheet<int>(
          context: context,
          builder: (_) => _DiscountDialog(line: line),
        );
        if (discount == null || !mounted) return;
        await _run(() => setItemDiscount(line.id, discount));
    }
  }

  // ----------------------------------------------------------- görünüm

  /// Masaüstü düzeni: solda işlem şeridi, adisyon, ortada ürünler, sağda
  /// menü sekmeleri (pembe-mor çerçeve).
  Widget _desktopLayout({
    required StaffSession session,
    required TableOrder? order,
    required Widget panel,
    required Widget menu,
    required List<MenuCategory> roots,
    required String? rootId,
    required bool hasFavorites,
  }) {
    final labels = [if (hasFavorites) 'Favoriler', for (final c in roots) c.name];
    final ids = [if (hasFavorites) _favorites, for (final c in roots) c.id];
    final selected = ids.indexOf(rootId ?? '');
    final rootName = selected < 0 ? 'Menü' : labels[selected];
    final canPay = session.canTakePayment;
    VoidCallback? guard(VoidCallback? f) => _busy ? null : f;
    return DesktopFrame(
      section: 'Sipariş · $_tableLabel',
      onBack: () => Navigator.of(context).maybePop(),
      onBell: () => showCallsSheet(context, tableId: widget.table.id),
      leftRail: [
        RailButton(icon: Icons.chair_alt_rounded, label: 'Taşı', onTap: guard(order == null || !order.hasItems ? null : () => _move(order))),
        RailButton(
          icon: Icons.person_add_alt_1_rounded,
          label: 'Cari',
          onTap: guard(order == null || order.remainingKurus <= 0 || !canPay ? null : () => _pay(order, kind: PaymentKind.account)),
        ),
        RailButton(
          icon: Icons.hotel_rounded,
          label: 'Otel',
          active: _isHotel(order),
          onTap: guard(canPay ? () => _hotel(order) : null),
        ),
        RailButton(icon: Icons.print_rounded, label: 'Yazdır', onTap: guard(() => _printCurrent(order))),
        RailButton(icon: Icons.cancel_outlined, label: 'İptal', onTap: guard(() => _trash(order, session))),
        RailButton(icon: Icons.more_horiz_rounded, label: 'Diğer', onTap: guard(() => _more(order, session))),
        RailButton(icon: Icons.refresh_rounded, label: 'Yenile', onTap: guard(_reload)),
      ],
      rightRail: SideTabs(
        title: 'Menüler',
        labels: labels,
        selected: _search.text.isEmpty ? selected : -1,
        onSelect: (i) => setState(() {
          _rootId = ids[i];
          _path.clear();
          _search.clear();
        }),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 400, child: ColoredBox(color: Colors.white, child: panel)),
          const VerticalDivider(width: 1),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    children: [
                      const Text('Menüler', style: TextStyle(color: DeskColors.muted, fontSize: 13)),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Icon(Icons.chevron_right_rounded, size: 18, color: DeskColors.accent),
                      ),
                      Text(_search.text.isEmpty ? rootName : 'Arama',
                          style: const TextStyle(color: DeskColors.ink, fontSize: 13, fontWeight: FontWeight.w600)),
                      const Spacer(),
                      SizedBox(
                        width: 220,
                        height: 36,
                        child: TextField(
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          style: const TextStyle(fontSize: 13),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Ara',
                            prefixIcon: const Icon(Icons.search_rounded, size: 18),
                            suffixIcon: _search.text.isEmpty
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.close_rounded, size: 16),
                                    onPressed: () => setState(_search.clear),
                                  ),
                            filled: true,
                            fillColor: Colors.white,
                            border: const OutlineInputBorder(),
                            contentPadding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: menu),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(staffSessionProvider).value;
    final orders = ref.watch(tableOrdersProvider(_tableId));
    final categories = ref.watch(menuCategoriesProvider).value ?? const <MenuCategory>[];
    final items = ref.watch(menuItemsProvider).value ?? const <MenuItem>[];
    if (session == null) return const Scaffold();

    final orderList = orders.value ?? const <TableOrder>[];
    final order = orderList.isEmpty
        ? null
        : orderList.firstWhere((o) => o.id == _selectedOrderId, orElse: () => orderList.first);

    // Otel müşterisiyse sepetteki ürünler otel fiyatıyla görünür.
    final hotel = _isHotel(order);
    for (final line in _cart.values) {
      line.hotelKurus = hotel ? line.item.hotelPriceKurus : null;
    }

    final ids = {for (final c in categories) c.id};
    final roots = categories.where((c) => c.parentId == null || !ids.contains(c.parentId)).toList();
    final hasFavorites = items.any((i) => i.isFavorite);
    final rootId = _rootId ?? (hasFavorites ? _favorites : roots.firstOrNull?.id);

    final menu = _MenuArea(
      categories: categories,
      items: items,
      rootId: rootId,
      path: _path,
      query: _search.text,
      cart: _cart,
      onOpenCategory: (id) => setState(() => _path.add(id)),
      onBack: () => setState(() {
        if (_path.isNotEmpty) _path.removeLast();
      }),
      onAdd: session.canTakeOrders ? _addToCart : null,
      campaigns: ref.watch(campaignsProvider).value ?? const <Campaign>[],
      hotel: hotel,
    );

    final room = order == null ? _pendingRoom : order.hotelRoom;
    final panel = _OrderPanel(
      hotelLabel: hotel ? 'Otel müşterisi${(room ?? '').isEmpty ? '' : ' · Oda $room'} · otel fiyatları' : null,
      orders: orderList,
      order: order,
      loading: orders.isLoading && !orders.hasValue,
      error: orders.hasError ? orders.error : null,
      cart: _cart.values.toList(),
      cartCount: _cartCount,
      cartTotal: _cartTotal,
      session: session,
      busy: _busy,
      onSelectOrder: (id) => setState(() {
        _selectedOrderId = id;
        _checked.clear();
      }),
      onCartChange: _changeCart,
      onCartEdit: _editCart,
      onCartQuantity: _cartQuantity,
      onCartPrice: _cartPrice,
      onLineQuantity: _lineQuantity,
      onLinePrice: _linePrice,
      checked: _checked,
      onToggleCheck: _toggleCheck,
      onClearChecked: () => setState(_checked.clear),
      onPayChecked: order == null || !session.canTakePayment ? null : () => _payChecked(order),
      onCancelChecked: order == null || !session.canTakePayment ? null : () => _cancelChecked(order),
      onLineTap: (line) => _lineEditor(line, session),
      onSend: () => _sendCart(order),
      onCloseBill: order == null ? null : () => _closeBill(order),
      onTrash: () => _trash(order, session),
      onMore: () => _more(order, session),
      onMove: order == null || !order.hasItems ? null : () => _move(order),
      onAccount: order == null || order.remainingKurus <= 0
          ? null
          : () => _pay(order, kind: PaymentKind.account),
      onPrint: () => _printCurrent(order),
      railActions: MediaQuery.sizeOf(context).width >= 1000,
    );

    final categoryColumn = _CategoryColumn(
      roots: roots,
      selectedId: rootId,
      showFavorites: hasFavorites,
      onSelect: (id) => setState(() {
        _rootId = id;
        _path.clear();
        _search.clear();
      }),
    );

    final desktop = MediaQuery.sizeOf(context).width >= 1000;
    final body = desktop
        ? _desktopLayout(
            session: session,
            order: order,
            panel: panel,
            menu: menu,
            roots: roots,
            rootId: rootId,
            hasFavorites: hasFavorites,
          )
        : null;

    return PopScope(
      canPop: _cart.isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirmDialog(
          context,
          title: 'Gönderilmemiş ürünler',
          message: 'Sepetteki $_cartCount ürün gönderilmedi. Çıkılsın mı?',
          confirmLabel: 'Çık',
        );
        if (leave && mounted) {
          setState(_cart.clear);
          Navigator.of(this.context).pop();
        }
      },
      child: body ?? Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              BrandTopBar(
                badge: _tableBadge(widget.table.name),
                onBack: () => Navigator.of(context).maybePop(),
                search: _search,
                searchHint: 'Ürün ara',
                onSearchChanged: () => setState(() {}),
                trailing: _busy
                    ? const SizedBox(
                        width: 48,
                        height: 48,
                        child: Padding(
                          padding: EdgeInsets.all(14),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : SquareIconButton(icon: Icons.refresh, onPressed: _reload, color: AppColors.primary),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 900;
                    if (wide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(width: 150, child: categoryColumn),
                          Expanded(child: menu),
                          SizedBox(width: 400, child: panel),
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(width: constraints.maxWidth * 0.26, child: categoryColumn),
                        Expanded(
                          child: Column(
                            children: [
                              Expanded(flex: 11, child: menu),
                              Expanded(flex: 10, child: panel),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _LineAction { quantity, price, served, cancel, complimentary, discount }

/// Otel müşterisi: aç/kapa ve oda numarası.
class _HotelDialog extends StatefulWidget {
  const _HotelDialog({required this.hotel, this.room});

  final bool hotel;
  final String? room;

  @override
  State<_HotelDialog> createState() => _HotelDialogState();
}

class _HotelDialogState extends State<_HotelDialog> {
  late bool _hotel = widget.hotel;
  late final _room = TextEditingController(text: widget.room ?? '');

  @override
  void dispose() {
    _room.dispose();
    super.dispose();
  }

  void _save() {
    final room = _room.text.trim();
    Navigator.of(context).pop((_hotel, room.isEmpty ? null : room));
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: const Text('Otel müşterisi'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Otel fiyatlarını uygula'),
            subtitle: const Text('Otel fiyatı girilmiş ürünler o fiyatla yazılır. Ödenmemiş kalemler yeniden fiyatlanır.'),
            value: _hotel,
            onChanged: (v) => setState(() => _hotel = v),
          ),
          if (_hotel) ...[
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _room,
              autofocus: true,
              maxLength: 40,
              decoration: const InputDecoration(labelText: 'Oda numarası (isteğe bağlı)'),
              onSubmitted: (_) => _save(),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(onPressed: _save, child: const Text('Kaydet')),
      ],
    );
  }
}

String _tableBadge(String name) {
  final words = name.trim().split(RegExp(r'\s+'));
  final last = words.isEmpty ? '' : words.last;
  if (RegExp(r'\d').hasMatch(last) && last.length <= 4) return last;
  return MenuImage.initials(name);
}

// ------------------------------------------------------- sol kategoriler

class _CategoryColumn extends StatelessWidget {
  const _CategoryColumn({
    required this.roots,
    required this.selectedId,
    required this.showFavorites,
    required this.onSelect,
  });

  final List<MenuCategory> roots;
  final String? selectedId;
  final bool showFavorites;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: scheme.outlineVariant)),
      ),
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.sm),
        children: [
          if (showFavorites)
            _Tile(
              name: 'Favoriler',
              image: const ColoredBox(
                color: Colors.white,
                child: Center(child: Icon(Icons.star_rounded, size: 56, color: AppColors.amber)),
              ),
              selected: selectedId == _favorites,
              onTap: () => onSelect(_favorites),
            ),
          for (final c in roots)
            _Tile(
              name: c.name,
              image: MenuImage(path: c.imagePath, name: c.name),
              selected: selectedId == c.id,
              onTap: () => onSelect(c.id),
            ),
        ],
      ),
    );
  }
}

/// Fotoğraflı kart (kategori / alt kategori / ürün).
class _Tile extends StatelessWidget {
  const _Tile({
    required this.name,
    required this.image,
    required this.onTap,
    this.selected = false,
  });

  final String name;
  final Widget image;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: selected ? scheme.primary : scheme.outlineVariant,
                width: selected ? 2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(aspectRatio: 1.35, child: image),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
                  child: Text(
                    name.toUpperCase(),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, height: 1.2, color: AppColors.ink),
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

// ----------------------------------------------- alt kategori + ürünler

class _MenuArea extends StatelessWidget {
  const _MenuArea({
    required this.categories,
    required this.items,
    required this.rootId,
    required this.path,
    required this.query,
    required this.cart,
    required this.onOpenCategory,
    required this.onBack,
    required this.onAdd,
    this.campaigns = const [],
    this.hotel = false,
  });

  final List<Campaign> campaigns;

  /// Otel müşterisi: otel fiyatı olan ürünlerde o fiyat gösterilir.
  final bool hotel;
  final List<MenuCategory> categories;
  final List<MenuItem> items;
  final String? rootId;
  final List<String> path;
  final String query;
  final Map<String, CartLine> cart;
  final ValueChanged<String> onOpenCategory;
  final VoidCallback onBack;
  final ValueChanged<MenuItem>? onAdd;

  Widget _productCard(MenuItem item) {
    final hotelPrice = hotel ? item.hotelPriceKurus : null;
    if (hotelPrice != null) {
      return _ProductCard(
        name: item.name,
        imagePath: item.imagePath,
        priceKurus: hotelPrice,
        oldPriceKurus: hotelPrice == item.priceKurus ? null : item.priceKurus,
        quantity: cart[item.id]?.quantity ?? 0,
        closed: !item.available,
        stock: item.trackStock ? item.stockQty : null,
        onTap: onAdd == null ? null : () => onAdd!(item),
      );
    }
    final cp = item.available
        ? campaignPriceFor(item, campaigns, {for (final c in categories) c.id: c})
        : null;
    return _ProductCard(
      name: item.name,
      imagePath: item.imagePath,
      priceKurus: cp?.price ?? item.priceKurus,
      oldPriceKurus: cp == null ? null : item.priceKurus,
      percent: cp?.campaign.percent,
      quantity: cart[item.id]?.quantity ?? 0,
      closed: !item.available,
      stock: item.trackStock ? item.stockQty : null,
      onTap: onAdd == null ? null : () => onAdd!(item),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = foldForSearch(query);
    final byId = {for (final c in categories) c.id: c};

    List<MenuCategory> subCategories = const [];
    List<MenuItem> products;
    MenuCategory? current;

    if (q.isNotEmpty) {
      products = items.where((i) => foldForSearch(i.name).contains(q)).toList();
    } else if (rootId == _favorites) {
      products = items.where((i) => i.isFavorite).toList();
    } else {
      final currentId = path.isNotEmpty ? path.last : rootId;
      current = currentId == null ? null : byId[currentId];
      subCategories = categories.where((c) => c.parentId == currentId && currentId != null).toList();
      products = items.where((i) => i.categoryId == currentId).toList();
    }

    if (categories.isEmpty) {
      return const EmptyState(
        icon: Icons.restaurant_menu_outlined,
        message: 'Menüde ürün yok.\nSol menü > Kategoriler ve ürünler.',
      );
    }

    return ColoredBox(
      color: theme.colorScheme.surface,
      child: CustomScrollView(
        slivers: [
          if (q.isEmpty && path.isNotEmpty && current != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.sm, AppSpacing.sm, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                    avatar: const Icon(Icons.chevron_left),
                    label: Text(current.name),
                    onPressed: onBack,
                  ),
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.all(12),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 172,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.8,
              ),
              delegate: SliverChildListDelegate([
                for (final c in subCategories)
                  _ProductCard(
                    name: c.name,
                    imagePath: c.imagePath,
                    caption: 'Kategori',
                    onTap: () => onOpenCategory(c.id),
                  ),
                for (final item in products)
                  _productCard(item),
              ]),
            ),
          ),
          if (subCategories.isEmpty && products.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Text(
                  q.isNotEmpty ? 'Ürün bulunamadı.' : 'Bu kategoride ürün yok.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// --------------------------------------------------- adisyon + düğmeler

class _OrderPanel extends StatelessWidget {
  const _OrderPanel({
    this.hotelLabel,
    required this.orders,
    required this.order,
    required this.loading,
    required this.error,
    required this.cart,
    required this.cartCount,
    required this.cartTotal,
    required this.session,
    required this.busy,
    required this.onSelectOrder,
    required this.onCartChange,
    required this.onCartEdit,
    required this.onCartQuantity,
    required this.onCartPrice,
    required this.onLineQuantity,
    required this.onLinePrice,
    required this.checked,
    required this.onToggleCheck,
    required this.onClearChecked,
    required this.onPayChecked,
    required this.onCancelChecked,
    required this.onLineTap,
    required this.onSend,
    required this.onCloseBill,
    required this.onTrash,
    required this.onMore,
    required this.onMove,
    required this.onAccount,
    required this.onPrint,
    this.railActions = false,
  });

  /// Masaüstünde Diğer/Taşı/Cari/Yazdır sol şeritte; panelde gizlenir.
  final bool railActions;

  final List<TableOrder> orders;
  final TableOrder? order;
  final bool loading;
  final Object? error;
  final List<CartLine> cart;
  final int cartCount;
  final int cartTotal;
  final StaffSession session;
  final bool busy;
  final ValueChanged<String> onSelectOrder;
  final void Function(CartLine line, int delta) onCartChange;
  final ValueChanged<CartLine> onCartEdit;
  final ValueChanged<CartLine> onCartQuantity;
  final ValueChanged<CartLine> onCartPrice;
  final ValueChanged<OrderLine> onLineQuantity;
  final ValueChanged<OrderLine> onLinePrice;
  final Set<String> checked;
  final ValueChanged<OrderLine> onToggleCheck;
  final VoidCallback onClearChecked;
  final VoidCallback? onPayChecked;
  final VoidCallback? onCancelChecked;
  final ValueChanged<OrderLine> onLineTap;
  final VoidCallback onSend;
  final VoidCallback? onCloseBill;
  final VoidCallback onTrash;
  final VoidCallback onMore;
  final VoidCallback? onMove;
  final VoidCallback? onAccount;
  final VoidCallback onPrint;

  /// Otel müşterisi bilgisi (adisyonun üstünde şerit).
  final String? hotelLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final current = order;
    final active = current?.lines.where((l) => !l.isCancelled).toList() ?? const <OrderLine>[];
    final cancelled = current?.lines.where((l) => l.isCancelled).toList() ?? const <OrderLine>[];
    final empty = cart.isEmpty && active.isEmpty;

    Widget list;
    if (loading) {
      list = const Center(child: CircularProgressIndicator());
    } else if (error != null && current == null) {
      list = Center(child: Text('Adisyon yüklenemedi. Yenileyin.', style: TextStyle(color: scheme.error)));
    } else if (empty) {
      list = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.shopping_cart, size: 36, color: scheme.outline),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Henüz sipariş yok', style: theme.textTheme.titleMedium?.copyWith(color: scheme.outline)),
            Text('Ürünlere dokunarak sipariş ekleyin',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.outline)),
          ],
        ),
      );
    } else {
      list = ListView(
        padding: EdgeInsets.zero,
        children: [
          if (cart.isNotEmpty)
            _CartBox(
              count: cartCount,
              children: [
                for (final line in cart)
                  _CartTile(
                    line: line,
                    onChange: onCartChange,
                    onEdit: onCartEdit,
                    onQuantity: onCartQuantity,
                    onPrice: session.canTakePayment ? onCartPrice : null,
                  ),
              ],
            ),
          for (final line in active)
            _LineTile(
              line: line,
              onTap: () => onLineTap(line),
              checked: checked.contains(line.id),
              onCheck: line.unpaidQuantity > 0 ? () => onToggleCheck(line) : null,
              onQuantity: () => onLineQuantity(line),
              onPrice: session.canTakePayment && line.paidQuantity == 0 ? () => onLinePrice(line) : null,
            ),
          for (final line in cancelled) _LineTile(line: line, onTap: null),
        ],
      );
    }

    final canOrder = session.canTakeOrders;
    final canPay = session.canTakePayment;
    final hasCart = cart.isNotEmpty;

    // Ana (yeşil) düğme: sepet varsa gönder, yoksa hesabı kapat.
    final String mainLabel;
    final IconData mainIcon;
    VoidCallback? mainAction;
    if (hasCart) {
      mainLabel = 'Siparişi gönder · ${formatKurus(cartTotal)}';
      mainIcon = Icons.send_rounded;
      mainAction = canOrder ? onSend : null;
    } else {
      final remaining = current?.remainingKurus ?? 0;
      mainLabel = current != null && remaining > 0 ? 'Hesabı Kapat · ${formatKurus(remaining)}' : 'Hesabı Kapat';
      mainIcon = Icons.check_circle;
      mainAction = canPay ? onCloseBill : null;
    }
    VoidCallback? guard(VoidCallback? action) => busy ? null : action;
    final checkedLines = active.where((l) => checked.contains(l.id) && l.unpaidQuantity > 0).toList();
    final checkedAmount = checkedLines.fold<int>(0, (sum, l) => sum + l.amountFor(l.unpaidQuantity));

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (orders.length > 1)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 4),
                children: [
                  for (final o in orders)
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.xs),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text('${o.label ?? ''} · ${formatKurus(o.remainingKurus)}'),
                        selected: o.id == current?.id,
                        onSelected: (_) => onSelectOrder(o.id),
                      ),
                    ),
                ],
              ),
            ),
          if (hotelLabel != null)
            Container(
              margin: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, 0),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 7),
              color: AppColors.navy,
              child: Row(
                children: [
                  const Icon(Icons.hotel_rounded, size: 16, color: Colors.white),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(hotelLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500)),
                  ),
                ],
              ),
            ),
          if (current?.note != null)
            Container(
              margin: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, 0),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.18),
                borderRadius: BorderRadius.zero,
              ),
              child: Text('Not: ${current!.note}', maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          Expanded(child: list),
          if (current != null && current.paidKurus > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Text(
                'Toplam ${formatKurus(current.totalKurus)} · Ödenen ${formatKurus(current.paidKurus)}',
                style: theme.textTheme.bodySmall,
                textAlign: TextAlign.end,
              ),
            ),
          if (checkedLines.isNotEmpty)
            _CheckedBar(
              count: checkedLines.length,
              amountKurus: checkedAmount,
              onPay: guard(onPayChecked),
              onCancel: guard(onCancelChecked),
              onClear: onClearChecked,
            ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 52,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: hasCart ? scheme.primary : context.statusColors.empty,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
                          ),
                          onPressed: guard(mainAction),
                          icon: Icon(mainIcon),
                          label: FittedBox(child: Text(mainLabel)),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    SizedBox(
                      width: 52,
                      height: 52,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.zero,
                          backgroundColor: scheme.errorContainer.withValues(alpha: 0.5),
                          side: BorderSide(color: scheme.error.withValues(alpha: 0.3)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
                        ),
                        onPressed: guard(hasCart || (canPay && active.isNotEmpty) ? onTrash : null),
                        child: Icon(Icons.delete_outline, color: scheme.error),
                      ),
                    ),
                  ],
                ),
                if (!railActions) const SizedBox(height: AppSpacing.sm),
                if (!railActions)
                Row(
                  children: [
                    _ActionButton(
                      label: 'Diğer',
                      icon: Icons.more_horiz,
                      background: AppColors.blue,
                      foreground: Colors.white,
                      onPressed: guard(onMore),
                    ),
                    _ActionButton(
                      label: 'Taşı',
                      icon: Icons.chair_alt_outlined,
                      background: AppColors.amber.withValues(alpha: 0.35),
                      foreground: AppColors.ink,
                      onPressed: guard(canOrder ? onMove : null),
                    ),
                    _ActionButton(
                      label: 'Cari',
                      icon: Icons.person_add_alt_1_outlined,
                      background: const Color(0xFF8E97A3),
                      foreground: Colors.white,
                      onPressed: guard(canPay ? onAccount : null),
                    ),
                    _ActionButton(
                      label: 'Yazdır',
                      icon: Icons.print_outlined,
                      background: Colors.white,
                      foreground: AppColors.ink,
                      outlined: true,
                      onPressed: guard(onPrint),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onPressed,
    this.outlined = false,
  });

  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback? onPressed;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: SizedBox(
          height: 48,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: background,
              foregroundColor: foreground,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: const Size(0, 48),
              side: outlined ? BorderSide(color: scheme.outlineVariant, width: 1.5) : null,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
            ),
            onPressed: onPressed,
            child: FittedBox(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20),
                  const SizedBox(width: 6),
                  Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Gönderilmemiş ürünler kutusu ("Sepet").
class _CartBox extends StatelessWidget {
  const _CartBox({required this.count, required this.children});

  final int count;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.sm, AppSpacing.sm, AppSpacing.xs),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.zero,
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
            child: Row(
              children: [
                const Icon(Icons.shopping_basket_outlined, size: 22),
                const SizedBox(width: 8),
                const Expanded(child: Text('Sepet', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: BoxDecoration(color: const Color(0xFFF1F2F5), borderRadius: BorderRadius.zero),
                  child: Text('$count', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

class _CartTile extends StatelessWidget {
  const _CartTile({
    required this.line,
    required this.onChange,
    required this.onEdit,
    required this.onQuantity,
    required this.onPrice,
  });

  final CartLine line;
  final void Function(CartLine line, int delta) onChange;
  final ValueChanged<CartLine> onEdit;
  final ValueChanged<CartLine> onQuantity;

  /// Null: fiyat değiştirme yetkisi yok.
  final ValueChanged<CartLine>? onPrice;

  @override
  Widget build(BuildContext context) {
    final extras = [
      '${formatKurus(line.unitKurus)} / Adet${line.customPriceKurus != null ? ' (özel)' : ''}',
      if (line.extraKurus > 0) '+${formatKurus(line.extraKurus)} ekstra',
      if (line.note != null && line.note!.isNotEmpty) 'Not: ${line.note}',
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.zero,
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => onEdit(line),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.item.name.toUpperCase(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, height: 1.2)),
                  Text(extras.join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                ],
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(color: const Color(0xFFF1F2F5), borderRadius: BorderRadius.zero),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _QtyButton(icon: Icons.remove_rounded, onTap: () => onChange(line, -1)),
                InkWell(
                  onTap: () => onQuantity(line),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Text('${line.quantity}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  ),
                ),
                _QtyButton(icon: Icons.add_rounded, onTap: () => onChange(line, 1), filled: true),
              ],
            ),
          ),
          InkWell(
            onTap: onPrice == null ? null : () => onPrice!(line),
            borderRadius: BorderRadius.zero,
            child: SizedBox(
              width: 86,
              child: Text(
                formatKurus(line.totalKurus),
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: AppColors.primaryDeep,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                  decoration: onPrice == null ? null : TextDecoration.underline,
                  decorationStyle: TextDecorationStyle.dotted,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Düzenle',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.edit_note_rounded, color: AppColors.muted),
            onPressed: () => onEdit(line),
          ),
        ],
      ),
    );
  }
}

class _QtyButton extends StatelessWidget {
  const _QtyButton({required this.icon, required this.onTap, this.filled = false});

  final IconData icon;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(3),
      child: Material(
        color: filled ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.zero,
        child: InkWell(
          borderRadius: BorderRadius.zero,
          onTap: onTap,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(icon, size: 20, color: filled ? AppColors.primaryDeep : AppColors.ink),
          ),
        ),
      ),
    );
  }
}

/// İşaretli kalemler için alt çubuk: hesap al / sil / temizle.
class _CheckedBar extends StatelessWidget {
  const _CheckedBar({
    required this.count,
    required this.amountKurus,
    required this.onPay,
    required this.onCancel,
    required this.onClear,
  });

  final int count;
  final int amountKurus;
  final VoidCallback? onPay;
  final VoidCallback? onCancel;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, 0),
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 6, 6, 6),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.zero,
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text('$count kalem seçili · ${formatKurus(amountKurus)}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          IconButton(tooltip: 'Seçimi temizle', onPressed: onClear, icon: const Icon(Icons.close_rounded)),
          const SizedBox(width: 4),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.red,
              side: BorderSide(color: AppColors.red.withValues(alpha: 0.4)),
            ),
            onPressed: onCancel,
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('Sil'),
          ),
          const SizedBox(width: 6),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.green),
            onPressed: onPay,
            icon: const Icon(Icons.payments_outlined),
            label: const Text('Hesap al'),
          ),
        ],
      ),
    );
  }
}

class _LineTile extends StatelessWidget {
  const _LineTile({
    required this.line,
    required this.onTap,
    this.checked = false,
    this.onCheck,
    this.onQuantity,
    this.onPrice,
  });

  final OrderLine line;
  final VoidCallback? onTap;
  final bool checked;

  /// Null ise seçilemez (iptal ya da tamamen ödenmiş).
  final VoidCallback? onCheck;

  /// Adet tuş takımı (null: değiştirilemez).
  final VoidCallback? onQuantity;

  /// Fiyat tuş takımı (null: yetki yok ya da ödenmiş).
  final VoidCallback? onPrice;

  @override
  Widget build(BuildContext context) {
    final status = context.statusColors;
    final cancelled = line.isCancelled;
    final details = <String>[
      '${formatKurus(line.unitPriceKurus)} / Adet',
      if (!cancelled) line.status.label,
      if (line.note != null) 'Not: ${line.note}',
      if (line.isComplimentary) 'İkram',
      if (line.discountKurus > 0) 'İndirim ${formatKurus(line.discountKurus)}',
      if (line.isFullyPaid) 'Ödendi' else if (line.paidQuantity > 0) '${line.paidQuantity} adet ödendi',
      if (cancelled) 'İptal${line.cancelReason == null ? '' : ': ${line.cancelReason}'}',
    ];
    final muted = cancelled ? AppColors.muted : null;
    final strike = cancelled ? TextDecoration.lineThrough : null;

    return Container(
      margin: const EdgeInsets.fromLTRB(AppSpacing.sm, 0, AppSpacing.sm, 6),
      decoration: BoxDecoration(
        color: checked ? AppColors.primary.withValues(alpha: 0.08) : Colors.white,
        borderRadius: BorderRadius.zero,
        border: Border.all(color: checked ? AppColors.primary.withValues(alpha: 0.5) : AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.zero,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 4, 4, 4),
          child: Row(
            children: [
              SizedBox(
                width: 40,
                child: cancelled
                    ? null
                    : Checkbox(
                        value: checked,
                        onChanged: onCheck == null ? null : (_) => onCheck!(),
                      ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            line.name.toUpperCase(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              height: 1.2,
                              color: muted,
                              decoration: strike,
                            ),
                          ),
                        ),
                        if (line.fromQr) ...[
                          const SizedBox(width: 6),
                          const QrSourceChip(),
                        ],
                      ],
                    ),
                    Text(
                      details.join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: line.isFullyPaid || line.status == ItemStatus.ready ? status.empty : AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (!cancelled)
                Material(
                  color: const Color(0xFFF1F2F5),
                  borderRadius: BorderRadius.zero,
                  child: InkWell(
                    borderRadius: BorderRadius.zero,
                    onTap: onQuantity,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Text('${line.quantity}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    ),
                  ),
                )
              else
                Text('${line.quantity}', style: const TextStyle(color: AppColors.muted)),
              InkWell(
                borderRadius: BorderRadius.zero,
                onTap: onPrice,
                child: SizedBox(
                  width: 84,
                  child: Text(
                    formatKurus(line.lineTotalKurus),
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: cancelled ? AppColors.muted : AppColors.ink,
                      decoration: strike ?? (onPrice == null ? null : TextDecoration.underline),
                      decorationStyle: TextDecorationStyle.dotted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'İşlemler',
                visualDensity: VisualDensity.compact,
                onPressed: onTap,
                icon: const Icon(Icons.edit_note_rounded, color: AppColors.muted),
              ),
            ],
          ),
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
                  for (final table in tables.where((t) => t.areaId == area.id && t.id != currentTableId))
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
    return AppSheet(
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
    return AppSheet(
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
              for (final p in const [10, 20, 50]) ActionChip(label: Text('%$p'), onPressed: () => _percent(p)),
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


/// Sipariş ekranı ürün kartı: üstte fotoğraf (yoksa ince harfle baş harf),
/// altta ad, solda fiyat, sağda küçük durum simgesi. Satışta değilse
/// fotoğrafın üstünde "Satışa Kapalı".
class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.name,
    required this.imagePath,
    this.priceKurus,
    this.oldPriceKurus,
    this.percent,
    this.caption,
    this.quantity = 0,
    this.closed = false,
    this.stock,
    this.onTap,
  });

  final String name;
  final String? imagePath;
  final int? priceKurus;
  final int? oldPriceKurus;
  final int? percent;
  final String? caption;
  final int quantity;
  final bool closed;
  final int? stock;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final picked = quantity > 0;
    final initial = name.trim().isEmpty ? '?' : name.trim().substring(0, 1).toUpperCase();
    return Material(
      color: Colors.white,
      elevation: picked ? 3 : 1,
      shadowColor: Colors.black26,
      child: InkWell(
        onTap: closed ? null : onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: picked ? AppColors.primary : Colors.transparent, width: 2),
          ),
          padding: const EdgeInsets.all(7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1.3,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (imagePath != null && imagePath!.isNotEmpty)
                      MenuImage(path: imagePath, name: name)
                    else
                      ColoredBox(
                        color: const Color(0xFFF1F4F8),
                        child: Center(
                          child: Text(
                            initial,
                            style: const TextStyle(
                              fontSize: 44,
                              fontWeight: FontWeight.w300,
                              color: Color(0xFF9AA5B4),
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                    if (closed)
                      const ColoredBox(
                        color: Color(0xB3000000),
                        child: Center(
                          child: Text(
                            'Satışa\nKapalı',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500, height: 1.2),
                          ),
                        ),
                      ),
                    if (percent != null)
                      Positioned(
                        top: 0,
                        left: 0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          color: AppColors.primary,
                          child: Text('%$percent',
                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                        ),
                      ),
                    if (picked)
                      Positioned(
                        top: 0,
                        right: 0,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 24),
                          height: 24,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          color: AppColors.primary,
                          child: Text('$quantity',
                              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 7),
              Expanded(
                child: Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1.25,
                    color: closed ? AppColors.muted : AppColors.ink,
                  ),
                ),
              ),
              Row(
                children: [
                  if (priceKurus != null)
                    Text(
                      formatKurus(priceKurus!),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: closed ? AppColors.muted : AppColors.primary,
                      ),
                    )
                  else if (caption != null)
                    Text(caption!, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                  if (oldPriceKurus != null) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        formatKurus(oldPriceKurus!),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppColors.muted,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (stock != null)
                    Tooltip(
                      message: 'Stok $stock',
                      child: Icon(
                        Icons.inventory_2_rounded,
                        size: 15,
                        color: stock! <= 0 ? AppColors.red : AppColors.primary,
                      ),
                    )
                  else if (caption != null)
                    const Icon(Icons.folder_open_rounded, size: 15, color: AppColors.muted),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
