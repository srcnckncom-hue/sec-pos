import 'package:flutter/material.dart';

import '../theme/status_colors.dart';

/// Masa durumları. Etiketler şimdilik Türkçe; personel ekranlarının
/// çok dilli olması gerekirse yerelleştirmeye taşınacak.
enum TableStatus {
  empty('Boş'),
  occupied('Dolu'),
  billRequested('Hesap istendi'),
  waiterCalled('Garson çağırdı');

  const TableStatus(this.label);

  final String label;

  Color color(StatusColors colors) => switch (this) {
    TableStatus.empty => colors.empty,
    TableStatus.occupied => colors.occupied,
    TableStatus.billRequested => colors.billRequested,
    TableStatus.waiterCalled => colors.waiterCalled,
  };
}
