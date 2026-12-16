import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/money/money.dart';
import '../../core/platform/desktop.dart';
import '../../core/supabase/supabase.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/dialogs.dart';

/// Toplu ürün yükleme (admin paneli). Dosya: Excel (.xlsx, ilk sayfa) ya da
/// CSV. Sütunlar: kategori; ürün adı; ürün fiyatı; resim; stok (isteğe bağlı).
/// - Stok yazılırsa ürünün stok takibi açılır ve stok o sayı olur (ör. 0).
/// - Kategori "Tatlılar > Şerbetli" yazılırsa alt kategori açılır.
/// - Resim: http(s) adresi ya da dosya adı (seçilen resim klasöründen yüklenir).
/// - Aynı kategoride aynı adlı ürün varsa fiyatı güncellenir.

class ImportRow {
  ImportRow({
    required this.line,
    required this.category,
    required this.name,
    required this.priceText,
    this.image,
    this.stockText = '',
  });

  final int line;
  final String category;
  final String name;
  final String priceText;
  final String? image;
  final String stockText;

  /// Boş: stoka dokunulmaz. Sayı: stok takibi açık, stok bu sayı.
  int? get stock => stockText.trim().isEmpty ? null : int.tryParse(stockText.trim().split(RegExp('[.,]')).first);

  int? get priceKurus => parseKurus(priceText);

  bool get imageIsUrl => image != null && RegExp(r'^https?://', caseSensitive: false).hasMatch(image!);

  String? error({required String? imageDir}) {
    if (category.trim().isEmpty) return 'Kategori boş';
    if (name.trim().isEmpty) return 'Ürün adı boş';
    if (name.trim().length > 120) return 'Ürün adı çok uzun';
    if (priceKurus == null) return 'Fiyat hatalı ($priceText)';
    if (stockText.trim().isNotEmpty && stock == null) return 'Stok hatalı ($stockText)';
    return null;
  }

  /// Resimle ilgili uyarı (ürün yine yüklenir, resimsiz).
  String? imageWarning({required String? imageDir}) {
    if (image == null || imageIsUrl) return null;
    if (imageDir == null) return 'Resim klasörü seçilmedi';
    if (!File('$imageDir${Platform.pathSeparator}$image').existsSync()) return 'Resim bulunamadı';
    final lower = image!.toLowerCase();
    if (!(lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.png') || lower.endsWith('.webp'))) {
      return 'Resim jpg/png/webp olmalı';
    }
    return null;
  }
}

// ------------------------------------------------------------- dosya okuma

/// UTF-8 değilse Windows Türkçe (1254) kabul edilir (Excel'in CSV'si).
String decodeCsvBytes(Uint8List bytes) {
  var data = bytes;
  if (data.length >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF) {
    data = Uint8List.sublistView(data, 3);
  }
  try {
    return utf8.decode(data);
  } on FormatException {
    const tr = {0xD0: 'Ğ', 0xDD: 'İ', 0xDE: 'Ş', 0xF0: 'ğ', 0xFD: 'ı', 0xFE: 'ş', 0x80: '€'};
    final out = StringBuffer();
    for (final b in data) {
      out.write(tr[b] ?? String.fromCharCode(b));
    }
    return out.toString();
  }
}

/// Basit CSV ayrıştırıcı: ; , ya da sekme ayraç, tırnaklı alanlar.
List<List<String>> parseCsv(String text) {
  final firstLine = text.split('\n').first;
  final counts = {
    ';': ';'.allMatches(firstLine).length,
    ',': ','.allMatches(firstLine).length,
    '\t': '\t'.allMatches(firstLine).length,
  };
  final sep = counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;

  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        field.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == sep) {
      row.add(field.toString());
      field.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(field.toString());
      field.clear();
      rows.add(row);
      row = <String>[];
    } else {
      field.write(ch);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return [
    for (final r in rows)
      if (r.any((c) => c.trim().isNotEmpty)) [for (final c in r) c.trim()],
  ];
}

String _key(String s) => s
    .toLowerCase()
    .replaceAll('ı', 'i')
    .replaceAll('İ', 'i')
    .replaceAll('ü', 'u')
    .replaceAll('ö', 'o')
    .replaceAll('ş', 's')
    .replaceAll('ğ', 'g')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp(r'[^a-z]'), '');

/// Başlık satırı varsa sütunları adından bulur; yoksa sıra: kategori, ad, fiyat, resim.
List<ImportRow> rowsFromCsv(List<List<String>> table) {
  if (table.isEmpty) return const [];
  int? cat, name, price, image, stock;
  final header = [for (final h in table.first) _key(h)];
  for (var i = 0; i < header.length; i++) {
    final h = header[i];
    // "CategoryId" gibi kimlik sütunları atlanır.
    if (h.endsWith('id')) continue;
    if (cat == null && (h.contains('kategori') || h.contains('category'))) {
      cat = i;
    } else if (price == null && (h.contains('fiyat') || h.contains('price'))) {
      price = i;
    } else if (image == null &&
        (h.contains('resim') || h.contains('image') || h.contains('gorsel') || h.contains('foto'))) {
      image = i;
    } else if (stock == null && (h.contains('stok') || h.contains('stock'))) {
      stock = i;
    } else if (name == null && (h.contains('urun') || h == 'ad' || h.contains('name') || h.contains('adi'))) {
      name = i;
    }
  }
  final hasHeader = cat != null && name != null && price != null;
  if (!hasHeader) {
    cat = 0;
    name = 1;
    price = 2;
    image = 3;
  }
  String at(List<String> r, int? i) => i == null || i >= r.length ? '' : r[i];
  final start = hasHeader ? 1 : 0;
  return [
    for (var i = start; i < table.length; i++)
      ImportRow(
        line: i + 1,
        category: at(table[i], cat),
        name: at(table[i], name),
        priceText: at(table[i], price),
        image: at(table[i], image).isEmpty ? null : at(table[i], image),
        stockText: at(table[i], stock),
      ),
  ];
}

const _template = '\uFEFFkategori;ürün adı;ürün fiyatı;resim;stok\r\n'
    'Sıcak İçecekler;Çay;25;;\r\n'
    'Sıcak İçecekler;Türk Kahvesi;60;turk-kahvesi.jpg;\r\n'
    'Tatlılar > Sütlü;Sütlaç;90,50;https://ornek.com/sutlac.jpg;0\r\n';

// ------------------------------------------------------------- Excel (.xlsx)

/// .xlsx dosyasının ilk sayfasını satır/sütun olarak okur (paket gerektirmez:
/// xlsx bir zip; içindeki XML'ler dart:io ile açılır).
List<List<String>> readXlsx(Uint8List bytes) {
  final files = _unzip(
    bytes,
    (n) =>
        n == 'xl/sharedStrings.xml' ||
        n == 'xl/workbook.xml' ||
        n == 'xl/_rels/workbook.xml.rels' ||
        n.startsWith('xl/worksheets/sheet'),
  );
  // İlk sayfanın dosyası (workbook → ilişkiler); bulunamazsa sheet1.xml.
  var sheetPath = 'xl/worksheets/sheet1.xml';
  final rid = RegExp(r'<sheet\b[^>]*\br:id="([^"]+)"').firstMatch(files['xl/workbook.xml'] ?? '')?.group(1);
  if (rid != null) {
    final rels = files['xl/_rels/workbook.xml.rels'] ?? '';
    for (final m in RegExp(r'<Relationship\b[^>]*>').allMatches(rels)) {
      final tag = m.group(0)!;
      if (tag.contains('Id="$rid"')) {
        final target = RegExp(r'Target="([^"]+)"').firstMatch(tag)?.group(1);
        if (target != null) sheetPath = target.startsWith('/') ? target.substring(1) : 'xl/$target';
      }
    }
  }
  final sheet = files[sheetPath] ?? files['xl/worksheets/sheet1.xml'];
  if (sheet == null) throw const FormatException('Excel dosyasında sayfa bulunamadı');

  final shared = <String>[
    for (final si in RegExp(r'<si>(.*?)</si>', dotAll: true).allMatches(files['xl/sharedStrings.xml'] ?? ''))
      RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true).allMatches(si.group(1)!).map((t) => _xml(t.group(1)!)).join(),
  ];

  final rows = <List<String>>[];
  for (final row in RegExp(r'<row\b[^>]*>(.*?)</row>', dotAll: true).allMatches(sheet)) {
    final cells = <int, String>{};
    for (final c in RegExp(r'<c\b([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true).allMatches(row.group(1)!)) {
      final attrs = c.group(1)!;
      final body = c.group(2) ?? '';
      final ref = RegExp(r'\br="([A-Z]+)\d+"').firstMatch(attrs)?.group(1);
      final type = RegExp(r'\bt="([^"]+)"').firstMatch(attrs)?.group(1);
      var value = '';
      if (type == 'inlineStr') {
        value = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true).allMatches(body).map((t) => _xml(t.group(1)!)).join();
      } else {
        final v = RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(body)?.group(1);
        if (v != null) {
          if (type == 's') {
            final i = int.tryParse(v);
            value = i != null && i < shared.length ? shared[i] : '';
          } else if (type == null || type == 'n') {
            final d = double.tryParse(v);
            value = d == null ? v : (d == d.roundToDouble() ? d.toInt().toString() : d.toStringAsFixed(2));
          } else {
            value = _xml(v);
          }
        }
      }
      final col = ref == null ? cells.length : _colIndex(ref);
      cells[col] = value;
    }
    if (cells.isEmpty) continue;
    final width = cells.keys.reduce((a, b) => a > b ? a : b) + 1;
    final list = [for (var i = 0; i < width; i++) (cells[i] ?? '').trim()];
    if (list.any((v) => v.isNotEmpty)) rows.add(list);
  }
  return rows;
}

int _colIndex(String letters) {
  var n = 0;
  for (final u in letters.codeUnits) {
    n = n * 26 + (u - 64);
  }
  return n - 1;
}

String _xml(String s) => s
    .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'),
        (m) => String.fromCharCode(int.parse(m.group(2)!, radix: m.group(1)!.isEmpty ? 10 : 16)))
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

/// Zip içinden istenen dosyaları metin olarak çıkarır (saklı ya da deflate).
Map<String, String> _unzip(Uint8List b, bool Function(String name) want) {
  final bd = ByteData.sublistView(b);
  var eocd = -1;
  for (var i = b.length - 22; i >= 0 && i >= b.length - 65557; i--) {
    if (bd.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw const FormatException('Excel dosyası okunamadı');
  final count = bd.getUint16(eocd + 10, Endian.little);
  var p = bd.getUint32(eocd + 16, Endian.little);
  final out = <String, String>{};
  for (var k = 0; k < count; k++) {
    if (bd.getUint32(p, Endian.little) != 0x02014b50) break;
    final method = bd.getUint16(p + 10, Endian.little);
    final size = bd.getUint32(p + 20, Endian.little);
    final nameLen = bd.getUint16(p + 28, Endian.little);
    final extraLen = bd.getUint16(p + 30, Endian.little);
    final commentLen = bd.getUint16(p + 32, Endian.little);
    final local = bd.getUint32(p + 42, Endian.little);
    final name = utf8.decode(b.sublist(p + 46, p + 46 + nameLen));
    p += 46 + nameLen + extraLen + commentLen;
    if (!want(name)) continue;
    final start = local + 30 + bd.getUint16(local + 26, Endian.little) + bd.getUint16(local + 28, Endian.little);
    final data = b.sublist(start, start + size);
    final List<int> raw;
    if (method == 0) {
      raw = data;
    } else if (method == 8) {
      raw = ZLibDecoder(raw: true).convert(data);
    } else {
      throw const FormatException('Excel dosyası desteklenmeyen biçimde sıkıştırılmış');
    }
    out[name] = utf8.decode(raw, allowMalformed: true);
  }
  return out;
}

// ------------------------------------------------------------------ pencere

class BulkImportDialog extends StatefulWidget {
  const BulkImportDialog({super.key, required this.businessId, required this.businessName});

  final String businessId;
  final String businessName;

  @override
  State<BulkImportDialog> createState() => _BulkImportDialogState();
}

class _BulkImportDialogState extends State<BulkImportDialog> {
  List<ImportRow> _rows = const [];
  String? _fileName;
  String? _imageDir;
  bool _busy = false;
  String? _progress;

  /// Yeni yüklenen ürün ve kategoriler QR menüde görünsün mü?
  bool _showInQr = false;

  int get _errorCount => _rows.where((r) => r.error(imageDir: _imageDir) != null).length;
  int get _validCount => _rows.length - _errorCount;

  Future<void> _pickFile() async {
    final file = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'Excel ya da CSV', extensions: ['xlsx', 'csv', 'txt']),
    ]);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final List<ImportRow> rows;
    try {
      rows = rowsFromCsv(
        file.name.toLowerCase().endsWith('.xlsx') ? readXlsx(bytes) : parseCsv(decodeCsvBytes(bytes)),
      );
    } on FormatException catch (e) {
      if (mounted) showMessage(context, e.message);
      return;
    }
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _fileName = file.name;
    });
    if (rows.isEmpty) showMessage(context, 'Dosyada ürün satırı bulunamadı');
  }

  Future<void> _pickImageDir() async {
    final dir = await getDirectoryPath(confirmButtonText: 'Klasörü seç');
    if (dir == null || !mounted) return;
    setState(() => _imageDir = dir);
  }

  Future<void> _saveTemplate() async {
    final location = await getSaveLocation(
      suggestedName: 'urun-yukleme-sablonu.csv',
      acceptedTypeGroups: const [XTypeGroup(label: 'CSV', extensions: ['csv'])],
    );
    if (location == null) return;
    await XFile.fromData(Uint8List.fromList(utf8.encode(_template)), mimeType: 'text/csv')
        .saveTo(location.path);
    if (mounted) showMessage(context, 'Şablon kaydedildi');
  }

  Future<String?> _uploadImage(ImportRow row, int index) async {
    final file = File('$_imageDir${Platform.pathSeparator}${row.image}');
    final bytes = await file.readAsBytes();
    if (bytes.length > 5 * 1024 * 1024) return null;
    final lower = row.image!.toLowerCase();
    final (ext, type) = lower.endsWith('.png')
        ? ('png', 'image/png')
        : lower.endsWith('.webp')
            ? ('webp', 'image/webp')
            : ('jpg', 'image/jpeg');
    final path = '${widget.businessId}/items/toplu-${DateTime.now().millisecondsSinceEpoch}-$index.$ext';
    await supabase.storage.from('menu-images').uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: type),
        );
    return path;
  }

  Future<void> _import() async {
    final valid = [for (final r in _rows) if (r.error(imageDir: _imageDir) == null) r];
    if (valid.isEmpty) return;
    setState(() => _busy = true);
    var imageFails = 0;
    try {
      final payload = <Map<String, dynamic>>[];
      for (var i = 0; i < valid.length; i++) {
        final r = valid[i];
        String? image;
        if (r.imageIsUrl) {
          image = r.image;
        } else if (r.image != null && r.imageWarning(imageDir: _imageDir) == null) {
          setState(() => _progress = 'Resimler yükleniyor ${i + 1}/${valid.length}');
          try {
            image = await _uploadImage(r, i);
          } catch (_) {
            image = null;
          }
          if (image == null) imageFails++;
        }
        payload.add({
          'category': r.category,
          'name': r.name.trim(),
          'price_kurus': r.priceKurus,
          'image': image,
          'stock': r.stock,
          'show_in_qr': _showInQr,
        });
      }
      setState(() => _progress = 'Ürünler kaydediliyor…');
      final result = await supabase.rpc('import_menu_items', params: {
        'p_business_id': widget.businessId,
        'p_rows': payload,
      });
      final m = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      Navigator.of(context).pop();
      showMessage(
        context,
        '${widget.businessName}: ${m['items_created']} yeni ürün, ${m['items_updated']} güncellendi, '
        '${m['categories_created']} yeni kategori'
        '${imageFails > 0 ? '. $imageFails resim yüklenemedi' : ''}',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = null;
      });
      showMessage(context, errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final errors = _errorCount;
    return AppSheet(
      title: Text('Toplu ürün yükle · ${widget.businessName}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Excel (.xlsx) ya da CSV dosyası: kategori, ürün adı, ürün fiyatı, resim, stok (isteğe bağlı). '
            'Stok yazılırsa (ör. 0) stok takibi açılır. '
            'Alt kategori için "Tatlılar > Sütlü" yazın. Resim sütununa internet adresi ya da dosya adı '
            '(ör. cay.jpg) yazılabilir; dosya adı için resim klasörünü seçin. '
            'Aynı kategoride aynı adlı ürün varsa fiyatı güncellenir.',
            style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.4),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FilledButton.icon(
                onPressed: _busy ? null : _pickFile,
                icon: const Icon(Icons.upload_file_rounded, size: 18),
                label: Text(_fileName == null ? 'Dosya seç' : 'Dosya: $_fileName'),
              ),
              if (isDesktop)
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickImageDir,
                  icon: const Icon(Icons.folder_open_rounded, size: 18),
                  label: Text(_imageDir == null ? 'Resim klasörü (isteğe bağlı)' : 'Klasör seçildi'),
                ),
              TextButton.icon(
                onPressed: _busy ? null : _saveTemplate,
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Örnek şablon'),
              ),
            ],
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _showInQr,
            onChanged: _busy ? null : (v) => setState(() => _showInQr = v ?? false),
            title: const Text('Yeni ürünler QR menüde görünsün', style: TextStyle(fontSize: 13)),
            subtitle: const Text(
              'İşaretli değilse ürünler yalnız adisyonda görünür; QR menüye Ürünler > QR Menü İçeriği\'nden '
              'istediğiniz kategori ve ürünleri açarsınız.',
              style: TextStyle(fontSize: 11),
            ),
          ),
          if (_rows.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              '${_rows.length} satır · $_validCount yüklenecek${errors > 0 ? ' · $errors hatalı (atlanır)' : ''}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: AppSpacing.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: DecoratedBox(
                decoration: BoxDecoration(border: Border.all(color: AppColors.border)),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _rows.length,
                  separatorBuilder: (_, _) => const Divider(height: 1, color: AppColors.border),
                  itemBuilder: (context, i) => _RowTile(row: _rows[i], imageDir: _imageDir),
                ),
              ),
            ),
          ],
          if (_progress != null) ...[
            const SizedBox(height: AppSpacing.md),
            const LinearProgressIndicator(),
            const SizedBox(height: 6),
            Text(_progress!, style: const TextStyle(fontSize: 12)),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Kapat')),
        FilledButton(
          onPressed: _busy || _validCount == 0 ? null : _import,
          child: Text(_validCount == 0 ? 'Yükle' : '$_validCount ürünü yükle'),
        ),
      ],
    );
  }
}

class _RowTile extends StatelessWidget {
  const _RowTile({required this.row, required this.imageDir});

  final ImportRow row;
  final String? imageDir;

  @override
  Widget build(BuildContext context) {
    final error = row.error(imageDir: imageDir);
    final warning = error == null ? row.imageWarning(imageDir: imageDir) : null;
    const small = TextStyle(fontSize: 12);
    return Container(
      color: error != null ? AppColors.red.withValues(alpha: 0.06) : null,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 6),
      child: Row(
        children: [
          SizedBox(width: 34, child: Text('${row.line}', style: const TextStyle(fontSize: 11, color: AppColors.muted))),
          Expanded(flex: 3, child: Text(row.category, style: small, overflow: TextOverflow.ellipsis)),
          Expanded(flex: 4, child: Text(row.name, style: small, overflow: TextOverflow.ellipsis)),
          SizedBox(
            width: 56,
            child: Text(row.stockText.isEmpty ? '' : 'stok ${row.stockText}',
                textAlign: TextAlign.right, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
          ),
          SizedBox(
            width: 90,
            child: Text(
              row.priceKurus == null ? row.priceText : formatKurus(row.priceKurus!),
              textAlign: TextAlign.right,
              style: small,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          SizedBox(
            width: 200,
            child: Text(
              error ?? warning ?? (row.image == null ? '—' : (row.imageIsUrl ? 'Resim: adres' : 'Resim: ${row.image}')),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: error != null
                    ? AppColors.red
                    : warning != null
                        ? const Color(0xFFE08A2E)
                        : AppColors.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
