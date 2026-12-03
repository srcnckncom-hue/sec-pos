import 'package:flutter_test/flutter_test.dart';
import 'package:sec_pos/core/money/money.dart';

void main() {
  group('formatKurus', () {
    test('sıfır', () => expect(formatKurus(0), '0,00 ₺'));
    test('yalnız kuruş', () => expect(formatKurus(5), '0,05 ₺'));
    test('binlik ayraç', () => expect(formatKurus(123450), '1.234,50 ₺'));
    test('milyon', () => expect(formatKurus(100000000), '1.000.000,00 ₺'));
    test('eksi tutar', () => expect(formatKurus(-1250), '-12,50 ₺'));
    test('üç haneli lira', () => expect(formatKurus(99900), '999,00 ₺'));
    test('sembolsüz', () => expect(formatKurus(1250, symbol: ''), '12,50'));
  });

  group('parseKurus', () {
    test('tam sayı', () => expect(parseKurus('45'), 4500));
    test('virgüllü', () => expect(parseKurus('42,5'), 4250));
    test('iki haneli kuruş', () => expect(parseKurus('42,50'), 4250));
    test('binlik + virgül', () => expect(parseKurus('1.234,50'), 123450));
    test('noktalı ondalık', () => expect(parseKurus('12.50'), 1250));
    test('çok noktalı binlik', () => expect(parseKurus('1.234.567'), 123456700));
    test('tek noktalı binlik', () => expect(parseKurus('1.250'), 125000));
    test('sembollü', () => expect(parseKurus('₺ 12,50'), 1250));
    test('boş', () => expect(parseKurus(''), isNull));
    test('harf', () => expect(parseKurus('abc'), isNull));
    test('üç haneli kuruş hatalı', () => expect(parseKurus('1,234'), isNull));
    test('eksi kabul edilmez', () => expect(parseKurus('-5'), isNull));
  });

  group('kurusToInput', () {
    test('tam', () => expect(kurusToInput(4500), '45'));
    test('kuruşlu', () => expect(kurusToInput(4250), '42,50'));
    test('geri dönüş', () => expect(parseKurus(kurusToInput(123456)), 123456));
  });
}
