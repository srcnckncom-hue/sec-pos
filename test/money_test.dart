import 'package:flutter_test/flutter_test.dart';
import 'package:sec_pos/core/money/money.dart';

void main() {
  group('formatKurus', () {
    test('sıfır', () => expect(formatKurus(0), '0,00 ₺'));
    test('yalnız kuruş', () => expect(formatKurus(5), '0,05 ₺'));
    test('binlik ayraç', () => expect(formatKurus(123450), '1.234,50 ₺'));
    test(
      'milyon',
      () => expect(formatKurus(100000000), '1.000.000,00 ₺'),
    );
    test('eksi tutar', () => expect(formatKurus(-1250), '-12,50 ₺'));
    test('üç haneli lira', () => expect(formatKurus(99900), '999,00 ₺'));
  });
}
