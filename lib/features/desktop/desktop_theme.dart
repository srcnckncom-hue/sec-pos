import 'package:flutter/material.dart';

/// Masaüstü (Windows) programının renkleri: pembe → mor degrade çerçeve.
abstract final class DeskColors {
  static const pink = Color(0xFFEC1C5B);
  static const magenta = Color(0xFFC2185B);
  static const purple = Color(0xFF5B2A9C);
  static const deep = Color(0xFF2B1153);
  static const night = Color(0xFF1B0B36);
  static const content = Color(0xFFF2F0F7);
  static const ink = Color(0xFF231A33);
  static const muted = Color(0xFF8A8399);
  static const green = Color(0xFF2EAD5B);

  /// Ekran arka planı.
  static const frame = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [pink, magenta, purple, deep],
    stops: [0, 0.25, 0.65, 1],
  );

  /// Sol / sağ şeritler (koyu, yarı saydam).
  static const rail = Color(0x8C140630);

  /// Dolu masa kartı.
  static const occupied = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFF3436F), Color(0xFFD81B60)],
  );

  /// QR isteği olan masa.
  static const calling = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF6C8CFF), Color(0xFF3F5BD8)],
  );

  /// Hesap istenen / uzun süredir açık masa.
  static const warm = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFE7A25C), Color(0xFFD0745A)],
  );
}
