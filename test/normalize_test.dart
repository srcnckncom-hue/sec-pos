import 'package:flutter_test/flutter_test.dart';
import 'package:sec_pos/core/text/normalize.dart';
import 'package:sec_pos/features/auth/session.dart';

void main() {
  group('İşletme kodu', () {
    test('Türkçe karakter ve boşluk', () {
      expect(normalizeBusinessCode('Liman Çay Bahçesi'), 'liman-cay-bahcesi');
    });
    test('baş/son tire ve sembol', () {
      expect(normalizeBusinessCode('  --Köşk & Cafe!! '), 'kosk-cafe');
    });
    test('büyük İ ve I', () => expect(normalizeBusinessCode('İSKELE'), 'iskele'));
    test('geçerlilik', () {
      expect(isValidBusinessCode('liman-cafe'), isTrue);
      expect(isValidBusinessCode('ab'), isFalse);
      expect(isValidBusinessCode('abc-'), isFalse);
      expect(isValidBusinessCode('a--b'), isFalse);
    });
  });

  group('Kullanıcı adı', () {
    test('ad soyad', () => expect(normalizeUsername('Şükrü Öztürk'), 'sukru.ozturk'));
    test('art arda ayraç', () => expect(normalizeUsername('ali..veli'), 'ali.veli'));
    test('geçerlilik', () {
      expect(isValidUsername('ahmet'), isTrue);
      expect(isValidUsername('ahmet.y'), isTrue);
      expect(isValidUsername('a'), isFalse);
      expect(isValidUsername('.ahmet'), isFalse);
    });
  });

  test('Giriş e-postası sunucuyla aynı biçimde', () {
    expect(staffEmail('ahmet', 'liman-cafe'), 'ahmet@liman-cafe.secpos.app');
  });

  test('Doğal sıralama', () {
    final names = ['Masa 10', 'Masa 2', 'Bahçe 1', 'Masa 1'];
    names.sort(naturalCompare);
    expect(names, ['Bahçe 1', 'Masa 1', 'Masa 2', 'Masa 10']);
  });
}
