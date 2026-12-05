import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Masaüstü (Windows) programının renkleri. Kurumsal iki renk (05.12.2026):
/// lacivert (zemin, çerçeve) + zümrüt turkuaz (vurgu, ana düğmeler).
/// Uygulamanın genel renkleri AppColors ile aynı kaynaktan gelir.
abstract final class DeskColors {
  static const accent = AppColors.primary;
  static const accentDeep = AppColors.primaryDeep;
  static const navyLight = Color(0xFF1C3F6E);
  static const navy = AppColors.navy;
  static const navyDeep = AppColors.navyDeep;
  static const content = Color(0xFFF1F4F8);
  static const ink = Color(0xFF162236);
  static const muted = Color(0xFF7A8698);
  static const green = Color(0xFF22A35A);

  /// Ekran arka planı: koyu lacivertten turkuaza.
  static const frame = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0A1B33), Color(0xFF10284A), Color(0xFF134A6B), Color(0xFF0E7C7B)],
    stops: [0, 0.35, 0.75, 1],
  );

  /// Sol / sağ şeritler (koyu, yarı saydam).
  static const rail = Color(0x8C06101F);

  /// Dolu masa kartı.
  static const occupied = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF19B8AD), Color(0xFF0B7F7B)],
  );

  /// QR isteği olan masa.
  static const calling = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF4F7CF0), Color(0xFF2E57C9)],
  );

  /// Hesap istenen masa.
  static const warm = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFE9A84E), Color(0xFFD27D3A)],
  );
}
