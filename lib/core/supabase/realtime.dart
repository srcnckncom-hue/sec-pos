import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase.dart';

/// İşletmenin adisyon/ödeme tablolarındaki her değişiklikte [onChange]
/// çağrılır (art arda gelenler 300 ms içinde birleştirilir).
/// Dönen nesne kapatılınca abonelik biter.
class OrderChangesSubscription {
  OrderChangesSubscription({
    required String channelName,
    required String businessId,
    required void Function() onChange,
  }) {
    final filter = PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'business_id',
      value: businessId,
    );
    var channel = supabase.channel(channelName);
    for (final table in const ['orders', 'order_items', 'payments']) {
      channel = channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        filter: filter,
        callback: (_) {
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 300), onChange);
        },
      );
    }
    _channel = channel.subscribe();
  }

  late final RealtimeChannel _channel;
  Timer? _debounce;

  void close() {
    _debounce?.cancel();
    supabase.removeChannel(_channel);
  }
}
