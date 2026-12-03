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
  final suffix = symbol.isEmpty ? '' : ' $symbol';
  return '$sign$grouped,$kurusPart$suffix';
}

/// Kullanıcının yazdığı tutarı kuruşa çevirir. Hatalıysa null.
///
/// Kabul edilenler: `12`, `12,5`, `12,50`, `1.234,50`, `1.250`, `12.50`, `₺ 12,50`.
/// Virgül varsa ondalık ayracı odur, noktalar binlik sayılır.
int? parseKurus(String input) {
  var text = input.replaceAll('₺', '').replaceAll('TL', '').replaceAll(' ', '');
  if (text.isEmpty) return null;

  if (text.contains(',')) {
    text = text.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(text)) {
    // "1.250" ya da "1.234.567": noktalar binlik ayracı.
    text = text.replaceAll('.', '');
  }

  final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(text);
  if (match == null) return null;
  final lira = int.parse(match.group(1)!);
  final fraction = (match.group(2) ?? '').padRight(2, '0');
  return lira * 100 + int.parse(fraction);
}

/// Formlarda tutarı düzenlerken gösterilecek yazı (sembolsüz, binliksiz).
String kurusToInput(int kurus) {
  final lira = kurus ~/ 100;
  final rest = kurus % 100;
  return rest == 0 ? '$lira' : '$lira,${rest.toString().padLeft(2, '0')}';
}
