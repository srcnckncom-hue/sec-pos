/// Para her yerde **kuruş cinsinden tam sayı** (int) olarak tutulur.
/// Örnek: 1.234,50 TL => 123450. Ondalıklı sayı (double) kullanılmaz.
///
/// Ekranda gösterim: `formatKurus(123450)` => `1.234,50 ₺`
String formatKurus(int kurus, {String symbol = '₺'}) {
  final negative = kurus < 0;
  final abs = kurus.abs();
  final lira = (abs ~/ 100).toString();
  final kurusPart = (abs % 100).toString().padLeft(2, '0');

  final grouped = StringBuffer();
  for (var i = 0; i < lira.length; i++) {
    if (i > 0 && (lira.length - i) % 3 == 0) grouped.write('.');
    grouped.write(lira[i]);
  }

  final sign = negative ? '-' : '';
  return '$sign$grouped,$kurusPart $symbol';
}
