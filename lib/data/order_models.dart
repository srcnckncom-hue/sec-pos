import 'models.dart';

int _int(Object? value) => (value as num?)?.toInt() ?? 0;

enum ItemStatus {
  newItem('new', 'Yeni'),
  preparing('preparing', 'Hazırlanıyor'),
  ready('ready', 'Hazır'),
  served('served', 'Servis edildi'),
  cancelled('cancelled', 'İptal');

  const ItemStatus(this.value, this.label);

  final String value;
  final String label;

  static ItemStatus parse(Object? value) =>
      ItemStatus.values.firstWhere((s) => s.value == value, orElse: () => ItemStatus.newItem);
}

/// Adisyondaki bir kalem (order_item_lines görünümü).
class OrderLine {
  const OrderLine({
    required this.id,
    required this.orderId,
    required this.name,
    required this.unitPriceKurus,
    required this.quantity,
    required this.discountKurus,
    required this.isComplimentary,
    required this.note,
    required this.status,
    required this.lineTotalKurus,
    required this.paidQuantity,
    required this.paidAmountKurus,
    required this.cancelReason,
    this.fromQr = false,
    this.menuItemId,
  });

  factory OrderLine.fromRow(DbRow row) => OrderLine(
        id: row['id'] as String,
        orderId: row['order_id'] as String,
        name: row['name'] as String? ?? '',
        unitPriceKurus: _int(row['unit_price_kurus']),
        quantity: _int(row['quantity']),
        discountKurus: _int(row['discount_kurus']),
        isComplimentary: row['is_complimentary'] as bool? ?? false,
        note: row['note'] as String?,
        status: ItemStatus.parse(row['status']),
        lineTotalKurus: _int(row['line_total_kurus']),
        paidQuantity: _int(row['paid_quantity']),
        paidAmountKurus: _int(row['paid_amount_kurus']),
        cancelReason: row['cancel_reason'] as String?,
        fromQr: row['source'] == 'qr',
        menuItemId: row['menu_item_id'] as String?,
      );

  final String id;
  final String orderId;
  final String name;
  final int unitPriceKurus;
  final int quantity;
  final int discountKurus;
  final bool isComplimentary;
  final String? note;
  final ItemStatus status;

  /// İptal/ikram/indirim sonrası satır tutarı.
  final int lineTotalKurus;
  final int paidQuantity;
  final int paidAmountKurus;
  final String? cancelReason;

  /// Müşteri QR menüden sipariş verdi (personel onayladı).
  final bool fromQr;

  /// Menüdeki ürün (fotoğraf için); ürün silinmişse null.
  final String? menuItemId;

  bool get isCancelled => status == ItemStatus.cancelled;
  int get unpaidQuantity => isCancelled ? 0 : quantity - paidQuantity;
  bool get isFullyPaid => !isCancelled && unpaidQuantity == 0;

  /// [count] adedin ödenecek tutarı (sunucudaki hesapla aynı).
  int amountFor(int count) {
    if (count <= 0) return 0;
    if (count == unpaidQuantity) return lineTotalKurus - paidAmountKurus;
    return (lineTotalKurus * count / quantity).round();
  }
}

/// Masadaki açık adisyon ve kalemleri.
class TableOrder {
  const TableOrder({
    required this.id,
    required this.label,
    required this.note,
    required this.totalKurus,
    required this.paidKurus,
    required this.remainingKurus,
    required this.lines,
    this.isHotel = false,
    this.hotelRoom,
  });

  factory TableOrder.fromRow(DbRow row, List<OrderLine> lines) => TableOrder(
        id: row['id'] as String,
        label: row['label'] as String?,
        note: row['note'] as String?,
        totalKurus: _int(row['total_kurus']),
        paidKurus: _int(row['paid_kurus']),
        remainingKurus: _int(row['remaining_kurus']),
        lines: lines,
        isHotel: row['is_hotel'] as bool? ?? false,
        hotelRoom: row['hotel_room'] as String?,
      );

  final String id;
  final String? label;
  final String? note;
  final int totalKurus;
  final int paidKurus;
  final int remainingKurus;
  final List<OrderLine> lines;

  /// Otel müşterisi: otel fiyatı olan ürünler o fiyatla yazılır.
  final bool isHotel;
  final String? hotelRoom;

  List<OrderLine> get activeLines => lines.where((l) => !l.isCancelled).toList();
  List<OrderLine> get unpaidLines => lines.where((l) => l.unpaidQuantity > 0).toList();
  bool get hasItems => activeLines.isNotEmpty;
}

/// Ürün seçerken sepetteki satır.
class CartLine {
  CartLine({required this.item, this.quantity = 1, this.note, this.extraKurus = 0, this.customPriceKurus});

  final MenuItem item;
  int quantity;
  String? note;

  /// Siparişe özel ekstra ücret (birim başına; ör. ekstra peynir).
  int extraKurus;

  /// Siparişe özel fiyat (menü fiyatı yerine; patron/kasa). Null: menü fiyatı.
  int? customPriceKurus;

  /// Ekleme anındaki kampanya fiyatı (happy hour vb.; gösterim için, asıl
  /// fiyatı sunucu hesaplar).
  int? campaignKurus;

  /// Otel müşterisi adisyonunda ürünün otel fiyatı (gösterim için).
  int? hotelKurus;

  /// Elle fiyat yoksa geçerli fiyat: otel > kampanya > menü.
  int get baseKurus => hotelKurus ?? campaignKurus ?? item.priceKurus;

  int get unitKurus => (customPriceKurus ?? baseKurus) + extraKurus;
  int get totalKurus => unitKurus * quantity;
}
