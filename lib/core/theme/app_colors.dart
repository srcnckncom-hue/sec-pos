import 'package:flutter/material.dart';

/// SEC POS renk paleti (öneri, onay bekliyor).
///
/// Ekranlarda bu sabitler doğrudan değil, `Theme.of(context).colorScheme`
/// ve `context.statusColors` üzerinden kullanılır.
abstract final class AppColors {
  /// Koyu deniz yeşili: ana renk, başlıklar, ana düğmeler.
  static const Color primary = Color(0xFF0F3D3E);

  /// Kehribar: vurgu, dikkat isteyen ama acil olmayan durumlar.
  static const Color accent = Color(0xFFF2A541);

  /// Sıcak kırık beyaz: zemin (güneşli bahçede göz yormaz).
  static const Color background = Color(0xFFF7F5F0);

  /// Koyu mürekkep: yazı.
  static const Color ink = Color(0xFF1B1F23);

  // Masa / sipariş durumları (açık tema).
  static const Color statusEmpty = Color(0xFF1F8A5B);
  static const Color statusOccupied = Color(0xFF2459C7);
  static const Color statusBillRequested = Color(0xFFB86A00);
  static const Color statusWaiterCalled = Color(0xFFD12F35);

  // Masa / sipariş durumları (koyu tema; mutfak ekranı için).
  static const Color statusEmptyDark = Color(0xFF4CC38A);
  static const Color statusOccupiedDark = Color(0xFF6E9BFF);
  static const Color statusBillRequestedDark = Color(0xFFF2A541);
  static const Color statusWaiterCalledDark = Color(0xFFFF6B6F);
}
