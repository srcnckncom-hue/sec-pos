import 'dart:typed_data';

/// Basit ESC/POS fiş oluşturucu (Epson uyumlu termal yazıcılar).
/// Türkçe karakterler CP857 kod sayfasıyla gönderilir.
class EscPos {
  EscPos({this.paperWidth = 80});

  /// 58 mm: 32 karakter, 80 mm: 48 karakter (Font A).
  final int paperWidth;
  final _bytes = BytesBuilder();

  int get columns => paperWidth == 58 ? 32 : 48;

  EscPos init() {
    _bytes.add([0x1B, 0x40]); // ESC @ sıfırla
    _bytes.add([0x1B, 0x74, 13]); // ESC t 13 → PC857 (Türkçe)
    return this;
  }

  EscPos align(String where) {
    _bytes.add([0x1B, 0x61, where == 'center' ? 1 : (where == 'right' ? 2 : 0)]);
    return this;
  }

  EscPos bold(bool on) {
    _bytes.add([0x1B, 0x45, on ? 1 : 0]);
    return this;
  }

  /// 1 normal, 2 iki kat genişlik + yükseklik.
  EscPos size(int scale) {
    final n = scale >= 2 ? 0x11 : 0x00;
    _bytes.add([0x1D, 0x21, n]);
    return this;
  }

  EscPos text(String value) {
    _bytes.add(cp857(value));
    _bytes.add([0x0A]);
    return this;
  }

  /// Solda ad, sağda tutar; satır genişliğine sığdırır.
  EscPos row(String left, String right) {
    final width = columns;
    var l = left;
    if (l.length + right.length + 1 > width) l = l.substring(0, (width - right.length - 1).clamp(0, l.length));
    return text(l + ' ' * (width - l.length - right.length) + right);
  }

  EscPos line() => text('-' * columns);

  EscPos feed(int lines) {
    _bytes.add([0x1B, 0x64, lines]);
    return this;
  }

  /// Kâğıdı keser (kesicisi olmayan yazıcı yok sayar).
  EscPos cut() {
    _bytes.add([0x1D, 0x56, 0x42, 0x00]);
    return this;
  }

  Uint8List build() => _bytes.toBytes();

  static const _cp857 = {
    'Ç': 0x80, 'ü': 0x81, 'é': 0x82, 'â': 0x83, 'ä': 0x84, 'à': 0x85, 'å': 0x86, 'ç': 0x87,
    'ê': 0x88, 'ë': 0x89, 'è': 0x8A, 'ï': 0x8B, 'î': 0x8C, 'ı': 0x8D, 'Ä': 0x8E, 'Å': 0x8F,
    'É': 0x90, 'æ': 0x91, 'Æ': 0x92, 'ô': 0x93, 'ö': 0x94, 'ò': 0x95, 'û': 0x96, 'ù': 0x97,
    'İ': 0x98, 'Ö': 0x99, 'Ü': 0x9A, 'Ş': 0x9E, 'ş': 0x9F, 'á': 0xA0, 'í': 0xA1, 'ó': 0xA2,
    'ú': 0xA3, 'ñ': 0xA4, 'Ñ': 0xA5, 'Ğ': 0xA6, 'ğ': 0xA7,
  };

  /// Metni CP857 baytlarına çevirir; karşılığı olmayan karakter "?" olur.
  static List<int> cp857(String value) {
    final out = <int>[];
    for (final rune in value.runes) {
      final ch = String.fromCharCode(rune);
      if (rune < 0x80) {
        out.add(rune);
      } else {
        out.add(_cp857[ch] ?? 0x3F);
      }
    }
    return out;
  }
}

/// Yazıcı denemesi fişi.
Uint8List testReceipt({required String businessName, required String printerName, required int paperWidth}) {
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final p = EscPos(paperWidth: paperWidth)
    ..init()
    ..align('center')
    ..size(2)
    ..bold(true)
    ..text(businessName)
    ..size(1)
    ..bold(false)
    ..text('Yazıcı denemesi')
    ..align('left')
    ..line()
    ..row('Yazıcı', printerName)
    ..row('Kâğıt', '$paperWidth mm')
    ..row('Tarih', '${two(now.day)}.${two(now.month)}.${now.year} ${two(now.hour)}:${two(now.minute)}')
    ..line()
    ..text('Türkçe: ÇçĞğİıÖöŞşÜü')
    ..row('Örnek ürün', '125,00 TL')
    ..line()
    ..align('center')
    ..text('SEC ADİSYON')
    ..feed(4)
    ..cut();
  return p.build();
}
