import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/supabase/supabase.dart';
import 'scope.dart';

/// QR'dan gelen istek: garson çağırma, hesap isteme ya da sipariş.
enum CallKind {
  waiter('Garson çağırıyor'),
  bill('Hesap istiyor'),
  order('Sipariş verdi');

  const CallKind(this.label);
  final String label;

  static CallKind parse(Object? v) =>
      CallKind.values.firstWhere((k) => k.name == v, orElse: () => CallKind.waiter);
}

class CallItem {
  const CallItem({required this.name, required this.quantity, required this.unitPriceKurus, this.menuItemId});

  final String? menuItemId;
  final String name;
  final int quantity;
  final int unitPriceKurus;
}

class TableCall {
  const TableCall({
    required this.id,
    required this.tableId,
    required this.kind,
    required this.items,
    required this.totalKurus,
    required this.note,
    required this.createdAt,
  });

  factory TableCall.fromRow(Map<String, dynamic> row) {
    final items = row['items'];
    return TableCall(
      id: row['id'] as String,
      tableId: row['table_id'] as String,
      kind: CallKind.parse(row['kind']),
      items: [
        if (items is List)
          for (final i in items.whereType<Map>())
            CallItem(
              name: '${i['name'] ?? ''}',
              quantity: (i['quantity'] as num?)?.toInt() ?? 0,
              unitPriceKurus: (i['unit_price_kurus'] as num?)?.toInt() ?? 0,
              menuItemId: i['menu_item_id'] as String?,
            ),
      ],
      totalKurus: (row['total_kurus'] as num?)?.toInt() ?? 0,
      note: row['note'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String).toLocal(),
    );
  }

  final String id;
  final String tableId;
  final CallKind kind;
  final List<CallItem> items;
  final int totalKurus;
  final String? note;
  final DateTime createdAt;
}

/// Bekleyen (açık) istekler, eskiden yeniye.
final openCallsProvider = FutureProvider<List<TableCall>>((ref) async {
  final businessId = await currentBusinessId(ref);
  final rows = await supabase
      .from('table_calls')
      .select()
      .eq('business_id', businessId)
      .eq('status', 'open')
      .order('created_at');
  return rows.map(TableCall.fromRow).toList();
});

Future<void> resolveCall(String callId, {bool reject = false}) async {
  await supabase.rpc('resolve_table_call', params: {'p_call_id': callId, 'p_reject': reject});
}

Future<void> acceptQrOrder(String callId) async {
  await supabase.rpc('accept_qr_order', params: {'p_call_id': callId});
}

/// table_calls değişikliklerini dinler. Yeni istek gelince [onInsert]
/// (tablo kimliği ve tür ile), her değişiklikte [onChange] çağrılır.
class TableCallsSubscription {
  TableCallsSubscription({
    required String businessId,
    required void Function(String tableId, CallKind kind) onInsert,
    required void Function() onChange,
  }) {
    _channel = supabase
        .channel('calls-$businessId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'table_calls',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'business_id',
            value: businessId,
          ),
          callback: (payload) {
            if (payload.eventType == PostgresChangeEvent.insert) {
              final row = payload.newRecord;
              final tableId = row['table_id'];
              if (tableId is String) onInsert(tableId, CallKind.parse(row['kind']));
            }
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 300), onChange);
          },
        )
        .subscribe();
  }

  late final RealtimeChannel _channel;
  Timer? _debounce;

  void close() {
    _debounce?.cancel();
    supabase.removeChannel(_channel);
  }
}
