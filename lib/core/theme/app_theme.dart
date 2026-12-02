import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_spacing.dart';
import 'status_colors.dart';

abstract final class AppTheme {
  static ThemeData light() => _build(Brightness.light);

  /// Koyu tema: mutfak/bar ekranı ve gece kullanımı için.
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isLight = brightness == Brightness.light;

    final base = ColorScheme.fromSeed(seedColor: AppColors.primary, brightness: brightness);
    final scheme = isLight
        ? base.copyWith(
            primary: AppColors.primary,
            onPrimary: Colors.white,
            primaryContainer: const Color(0xFFFFE7C7),
            onPrimaryContainer: AppColors.ink,
            secondary: AppColors.blue,
            onSecondary: Colors.white,
            surface: Colors.white,
            onSurface: AppColors.ink,
            outlineVariant: AppColors.border,
            surfaceContainerHighest: AppColors.chip,
          )
        : base.copyWith(primary: AppColors.primary, onPrimary: Colors.white);

    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
    );
    const buttonText = TextStyle(fontSize: 16, fontWeight: FontWeight.w700);
    const buttonMinSize = Size(64, AppSizes.touchTarget);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: isLight ? AppColors.background : scheme.surface,
      // TODO(tasarım): Font onaylanınca fontFamily burada ayarlanacak.
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: isLight ? Colors.white : scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonMinSize,
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonMinSize,
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[
        isLight ? StatusColors.light : StatusColors.dark,
      ],
    );
  }
}
