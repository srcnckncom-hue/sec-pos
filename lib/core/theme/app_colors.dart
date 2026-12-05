import 'package:flutter/material.dart';

/// SEC POS kurumsal renkleri (05.12.2026): iki renk —
/// **zümrüt turkuaz** (ana renk: düğmeler, seçili öğe, rozet, kenarlar) ve
/// **lacivert** (ikinci renk: masaüstü çerçevesi, başlık zeminleri).
abstract final class AppColors {
  /// Zümrüt turkuaz: ana renk.
  static const Color primary = Color(0xFF0E9F9A);
  static const Color primaryDeep = Color(0xFF0B7F7B);

  /// Vurgu (turkuazın açığı).
  static const Color accent = Color(0xFF23C2B5);

  /// Lacivert: ikinci kurumsal renk.
  static const Color navy = Color(0xFF10284A);
  static const Color navyDeep = Color(0xFF0A1B33);

  /// Açık gri zemin; kartlar beyaz.
  static const Color background = Color(0xFFF1F3F6);
  static const Color card = Colors.white;
  static const Color chip = Color(0xFFEEF1F5);
  static const Color border = Color(0xFFE3E7ED);

  /// Koyu mürekkep: yazı ve boş masa kartı.
  static const Color ink = Color(0xFF1B1F26);
  static const Color muted = Color(0xFF6B7280);

  static const Color blue = Color(0xFF3B82F6);
  static const Color green = Color(0xFF10B981);
  static const Color purple = Color(0xFF8B5CF6);
  static const Color red = Color(0xFFEF4444);
  static const Color amber = Color(0xFFF59E0B);

  static const LinearGradient orangeGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF16B3AA), Color(0xFF0B7F7B)],
  );

  /// Turkuaz öğelerin altındaki yumuşak gölge.
  static final List<BoxShadow> orangeGlow = [
    BoxShadow(
      color: const Color(0xFF0E9F9A).withValues(alpha: 0.30),
      blurRadius: 16,
      offset: const Offset(0, 6),
    ),
  ];

  // Masa / sipariş durumları (açık tema).
  static const Color statusEmpty = green;
  static const Color statusOccupied = primary;
  static const Color statusBillRequested = purple;
  static const Color statusWaiterCalled = red;

  // Koyu tema (mutfak ekranı için).
  static const Color statusEmptyDark = Color(0xFF34D399);
  static const Color statusOccupiedDark = Color(0xFF5EEAD4);
  static const Color statusBillRequestedDark = Color(0xFFA78BFA);
  static const Color statusWaiterCalledDark = Color(0xFFF87171);
}
