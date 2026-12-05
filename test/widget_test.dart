import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sec_pos/app.dart';
import 'package:sec_pos/core/theme/app_theme.dart';
import 'package:sec_pos/features/design_preview/design_preview_screen.dart';

void main() {
  testWidgets('Sunucu ayarı yoksa uyarı ekranı açılır', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: SecPosApp()));

    expect(find.text('SEC ADİSYON'), findsOneWidget);
    expect(find.textContaining('Ayar eksik'), findsOneWidget);
  });

  testWidgets('Tasarım önizlemesi masa durumlarını gösterir', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const DesignPreviewScreen()),
    );

    expect(find.text('Masa 1'), findsOneWidget);
    expect(find.text('Garson çağırdı'), findsOneWidget);
  });
}
