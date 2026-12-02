import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sec_pos/app.dart';

void main() {
  testWidgets('Açılış ekranı SEC POS başlığını ve masaları gösterir', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: SecPosApp()));

    expect(find.text('SEC POS'), findsOneWidget);
    expect(find.text('Masa 1'), findsOneWidget);
    expect(find.text('Garson çağırdı'), findsOneWidget);
  });
}
