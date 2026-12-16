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

/// Toplu ürün yükleme (admin paneli). Dosya: CSV (Excel'de "Farklı Kaydet >
/// CSV"). Sütunlar: kategori; ürün adı; ürün fiyatı; resim.
/// - Kategori "Tatlılar > Şerbetli" yazılırsa alt kategori açılır.
/// - Resim: http(s) adresi ya da dosya adı (seçilen resim klasöründen yüklenir).
/// - Aynı kategoride aynı adlı ürün varsa fiyatı güncellenir.

class ImportRow {
  ImportRow({required this.line, required this.category, required this.name, required this.priceText, this.image});

  final int line;
  final String category;
  final String name;
  final String priceText;
  final String? image;

  int? get priceKurus => parseKurus(priceText);

  bool get imageIsUrl => image != null && RegExp(r'^https?://', caseSensitive: false).hasMatch(image!);

  String? error({required String? imageDir}) {
    if (category.trim().isEmpty) return 'Kategori boş';
    if (name.trim().isEmpty) return 'Ürün adı boş';
    if (name.trim().length > 120) return 'Ürün adı çok uzun';
    if (priceKurus == null) return 'Fiyat hatalı ($priceText)';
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
  int? cat, name, price, image;
  final header = [for (final h in table.first) _key(h)];
  for (var i = 0; i < header.length; i++) {
    final h = header[i];
    if (cat == null && (h.contains('kategori') || h.contains('category'))) {
      cat = i;
    } else if (price == null && (h.contains('fiyat') || h.contains('price'))) {
      price = i;
    } else if (image == null &&
        (h.contains('resim') || h.contains('image') || h.contains('gorsel') || h.contains('foto'))) {
      image = i;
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
      ),
  ];
}

const _template = '﻿kategori;ürün adı;ürün fiyatı;resim\r\n'
    'Sıcak İçecekler;Çay;25;\r\n'
    'Sıcak İçecekler;Türk Kahvesi;60;turk-kahvesi.jpg\r\n'
    'Tatlılar > Sütlü;Sütlaç;90,50;https://ornek.com/sutlac.jpg\r\n';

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

  int get _errorCount => _rows.where((r) => r.error(imageDir: _imageDir) != null).length;
  int get _validCount => _rows.length - _errorCount;

  Future<void> _pickFile() async {
    final file = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'CSV', extensions: ['csv', 'txt']),
    ]);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final rows = rowsFromCsv(parseCsv(decodeCsvBytes(bytes)));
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
            'CSV dosyası: kategori; ürün adı; ürün fiyatı; resim. Excel\'de "Farklı Kaydet > CSV" ile kaydedin. '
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
