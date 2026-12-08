import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/supabase/supabase.dart';
import 'models.dart';
import 'scope.dart';
import 'order_models.dart';

/// Masadaki açık adisyonlar (A/B ayrılmışsa birden çok) ve kalemleri.
final tableOrdersProvider =
    FutureProvider.family<List<TableOrder>, String>((ref, tableId) async {
  final businessId = await currentBusinessId(ref);
  final orderRows = await supabase
      .from('order_summaries')
      .select('id, label, note, total_kurus, paid_kurus, remaining_kurus, is_hotel, hotel_room, opened_at')
      .eq('business_id', businessId)
      .eq('table_id', tableId)
      .eq('status', 'open')
      .order('opened_at');
  if (orderRows.isEmpty) return const [];

  final ids = [for (final r in orderRows) r['id'] as String];
  final lineRows = await supabase
      .from('order_item_lines')
      .select()
      .eq('business_id', businessId)
      .inFilter('order_id', ids)
      .order('created_at');
  final lines = lineRows.map(OrderLine.fromRow).toList();

  return [
    for (final row in orderRows)
      TableOrder.fromRow(row, lines.where((l) => l.orderId == row['id']).toList()),
  ];
});

// Yazma işlemleri yalnız sunucu fonksiyonlarıyla (RPC). Yetki ve tutar
// kontrolleri sunucuda yapılır; hata metinleri Türkçe döner.

Future<String> openOrder(String tableId) async {
  final result = await supabase.rpc('open_order', params: {'p_table_id': tableId});
  return result as String;
}

Future<void> addOrderItems(String orderId, List<CartLine> cart) async {
  await supabase.rpc('add_order_items', params: {
    'p_order_id': orderId,
    'p_items': [
      for (final line in cart)
        {
          'menu_item_id': line.item.id,
          'quantity': line.quantity,
          if (line.note != null && line.note!.isNotEmpty) 'note': line.note,
          if (line.extraKurus > 0) 'extra_kurus': line.extraKurus,
          if (line.customPriceKurus != null) 'unit_price_kurus': line.customPriceKurus,
        },
    ],
  });
}

/// Gönderilmiş kalemde adet / birim fiyat düzeltme. Adet azalırsa fark iptal olur.
Future<void> updateOrderItem(String itemId, int quantity, {int? unitPriceKurus}) async {
  await supabase.rpc('update_order_item', params: {
    'p_item_id': itemId,
    'p_quantity': quantity,
    'p_unit_price_kurus': unitPriceKurus,
  });
}

Future<void> cancelOrderItem(String itemId, int quantity, String reason) async {
  await supabase.rpc('cancel_order_item', params: {
    'p_item_id': itemId,
    'p_quantity': quantity,
    'p_reason': reason,
  });
}

Future<void> setItemComplimentary(String itemId, bool value) async {
  await supabase.rpc('set_item_complimentary', params: {'p_item_id': itemId, 'p_value': value});
}

Future<void> setItemDiscount(String itemId, int discountKurus) async {
  await supabase.rpc('set_item_discount', params: {
    'p_item_id': itemId,
    'p_discount_kurus': discountKurus,
  });
}

Future<void> setItemStatus(String itemId, ItemStatus status) async {
  await supabase.rpc('set_item_status', params: {'p_item_id': itemId, 'p_status': status.value});
}

/// Adisyonu otel müşterisi yapar / geri alır (ödenmemiş kalemler yeniden fiyatlanır).
Future<void> setOrderHotel(String orderId, bool hotel, {String? room}) async {
  await supabase.rpc('set_order_hotel', params: {'p_order_id': orderId, 'p_hotel': hotel, 'p_room': room});
}

/// Masasız hızlı sipariş için gizli masa (yoksa sunucu oluşturur).
Future<DiningTable> quickOrderTable() async {
  final result = await supabase.rpc('quick_order_table');
  return DiningTable.fromRow(Map<String, dynamic>.from(result as Map));
}

Future<void> setOrderNote(String orderId, String note) async {
  await supabase.rpc('set_order_note', params: {'p_order_id': orderId, 'p_note': note});
}

/// Hedef masada açık adisyon varsa birleşir; dönen değer hedef adisyon.
Future<String> moveOrder(String orderId, String targetTableId) async {
  final result = await supabase.rpc('move_order', params: {
    'p_order_id': orderId,
    'p_target_table_id': targetTableId,
  });
  return result as String;
}

/// Seçilen kalemleri aynı masada yeni adisyona taşır; yeni adisyonu döner.
Future<String> splitOrder(String orderId, Map<String, int> quantities) async {
  final result = await supabase.rpc('split_order', params: {
    'p_order_id': orderId,
    'p_items': _itemsJson(quantities),
  });
  return result as String;
}

class PaymentResult {
  const PaymentResult({required this.amountKurus, required this.remainingKurus, required this.closed});

  final int amountKurus;
  final int remainingKurus;
  final bool closed;
}

/// [items] verilirse kalem seçerek ödeme: tutar sunucuda hesaplanır.
Future<PaymentResult> addPayment({
  required String orderId,
  required String methodId,
  required int amountKurus,
  int tipKurus = 0,
  String? accountId,
  Map<String, int>? items,
}) async {
  final result = await supabase.rpc('add_payment', params: {
    'p_order_id': orderId,
    'p_method_id': methodId,
    'p_amount_kurus': amountKurus,
    'p_tip_kurus': tipKurus,
    'p_account_id': accountId,
    'p_items': items == null || items.isEmpty ? null : _itemsJson(items),
  });
  final map = result as Map<String, dynamic>;
  return PaymentResult(
    amountKurus: (map['amount_kurus'] as num).toInt(),
    remainingKurus: (map['remaining_kurus'] as num).toInt(),
    closed: map['closed'] as bool? ?? false,
  );
}

Future<void> closeOrder(String orderId) async {
  await supabase.rpc('close_order', params: {'p_order_id': orderId});
}

List<Map<String, Object>> _itemsJson(Map<String, int> quantities) => [
      for (final entry in quantities.entries)
        if (entry.value > 0) {'order_item_id': entry.key, 'quantity': entry.value},
    ];
