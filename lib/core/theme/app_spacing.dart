/// Boşluk ölçüleri (4'ün katları).
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Köşe yuvarlaklıkları.
abstract final class AppRadius {
  // Tasarım kararı (04.12.2026): köşeler düz (0 px).
  static const double sm = 0;
  static const double md = 0;
  static const double lg = 0;
}

/// Dokunma alanları. Garson hızlı ve tek elle çalışır; kasa tableti
/// için daha büyük alan kullanılır.
abstract final class AppSizes {
  static const double touchTarget = 48;
  static const double touchTargetLarge = 56;
}
