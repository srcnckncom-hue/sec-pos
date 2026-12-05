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
            primaryContainer: const Color(0xFFCFF5FB),
            onPrimaryContainer: AppColors.ink,
            secondary: AppColors.navy,
            onSecondary: Colors.white,
            surface: Colors.white,
            onSurface: AppColors.ink,
            outlineVariant: AppColors.border,
            surfaceContainerHighest: AppColors.chip,
          )
        : base.copyWith(primary: AppColors.primary, onPrimary: Colors.white);

    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.zero,
    );
    const buttonText = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    const buttonMinSize = Size(64, AppSizes.touchTarget);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: isLight ? AppColors.background : scheme.surface,
      fontFamily: 'Poppins',
      // Poppins geniş ve iri bir yazı tipi: başlıklar küçük ve orta kalınlıkta.
      textTheme: const TextTheme(
        headlineLarge: TextStyle(fontSize: 26, fontWeight: FontWeight.w600),
        headlineMedium: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
        headlineSmall: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
        titleLarge: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        bodyLarge: TextStyle(fontSize: 15),
        bodyMedium: TextStyle(fontSize: 14),
        bodySmall: TextStyle(fontSize: 12),
        labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: isLight ? Colors.white : scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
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
      // Köşeler düz (0 px): varsayılan yuvarlak bileşenler de.
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: const RoundedRectangleBorder()),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(shape: const RoundedRectangleBorder()),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(shape: RoundedRectangleBorder()),
      chipTheme: const ChipThemeData(shape: RoundedRectangleBorder()),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(shape: const RoundedRectangleBorder()),
      ),
      checkboxTheme: const CheckboxThemeData(shape: RoundedRectangleBorder()),
      dialogTheme: const DialogThemeData(shape: RoundedRectangleBorder()),
      bottomSheetTheme: const BottomSheetThemeData(shape: RoundedRectangleBorder()),
      popupMenuTheme: const PopupMenuThemeData(shape: RoundedRectangleBorder()),
      snackBarTheme: const SnackBarThemeData(shape: RoundedRectangleBorder()),
      drawerTheme: const DrawerThemeData(shape: RoundedRectangleBorder()),
      extensions: <ThemeExtension<dynamic>>[
        isLight ? StatusColors.light : StatusColors.dark,
      ],
    );
  }
}
