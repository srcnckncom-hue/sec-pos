const Map<String, String> _turkish = {
  'ç': 'c', 'Ç': 'c', 'ğ': 'g', 'Ğ': 'g', 'ı': 'i', 'I': 'i', 'İ': 'i',
  'ö': 'o', 'Ö': 'o', 'ş': 's', 'Ş': 's', 'ü': 'u', 'Ü': 'u',
};

String _ascii(String input) {
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    final ch = String.fromCharCode(rune);
    buffer.write(_turkish[ch] ?? ch.toLowerCase());
  }
  return buffer.toString();
}

/// İşletme kodu: "Liman Cafe" => "liman-cafe". Sunucudaki kural:
/// harf/rakam, arada tek tire, 3-30 karakter.
String normalizeBusinessCode(String input) {
  final text = _ascii(input.trim())
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return text;
}

/// Kullanıcı adı: "Ahmet Yılmaz" => "ahmet.yilmaz". Sunucudaki kural:
/// harf/rakam, arada tek nokta/tire/alt çizgi, 2-30 karakter.
String normalizeUsername(String input) {
  final text = _ascii(input.trim())
      .replaceAll(RegExp(r'\s+'), '.')
      .replaceAll(RegExp(r'[^a-z0-9._-]'), '')
      .replaceAllMapped(RegExp(r'([._-])[._-]+'), (m) => m.group(1)!)
      .replaceAll(RegExp(r'^[._-]+|[._-]+$'), '');
  return text;
}

final RegExp _codePattern = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');
final RegExp _usernamePattern = RegExp(r'^[a-z0-9]+([._-][a-z0-9]+)*$');

bool isValidBusinessCode(String code) =>
    code.length >= 3 && code.length <= 30 && _codePattern.hasMatch(code);

bool isValidUsername(String username) =>
    username.length >= 2 &&
    username.length <= 30 &&
    _usernamePattern.hasMatch(username);

/// Aramada büyük/küçük harf ve Türkçe karakter farkını yok sayar:
/// "ŞİŞE" ile "sise" eşleşir.
String foldForSearch(String input) => _ascii(input.trim());

/// Doğal sıralama: "Masa 2" < "Masa 10" (sayılar sayı olarak karşılaştırılır).
int naturalCompare(String a, String b) {
  final pattern = RegExp(r'(\d+)|(\D+)');
  final pa = pattern.allMatches(foldForSearch(a)).map((m) => m.group(0)!).toList();
  final pb = pattern.allMatches(foldForSearch(b)).map((m) => m.group(0)!).toList();
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final na = int.tryParse(pa[i]);
    final nb = int.tryParse(pb[i]);
    final c = na != null && nb != null ? na.compareTo(nb) : pa[i].compareTo(pb[i]);
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}
