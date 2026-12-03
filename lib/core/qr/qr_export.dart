import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:qr_flutter/qr_flutter.dart';

import '../../data/models.dart';
import '../config/env.dart';

/// İşletmenin genel menü adresi (masasız: vitrin, paket servis).
/// Örnek: https://qr.scsoftware.com.tr/liman-cafe
String businessQrUrl(String businessCode) => '${Env.qrBaseUrl}/$businessCode';

/// Masanın QR adresi: işletme kodu + masaya özel kod.
/// Örnek: https://qr.scsoftware.com.tr/liman-cafe/a1b2c3d4e5f6a7b8
String tableQrUrl(String businessCode, DiningTable table) => '${businessQrUrl(businessCode)}/${table.qrToken}';

/// Dosya kaydetme (indirme) masaüstü programında.
bool get canSaveFiles =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);

/// Beyaz zeminli, altında masa adı yazan PNG (baskıya uygun, 1024 px).
Future<Uint8List> tableQrPng({required String url, required String title, String? subtitle}) async {
  const width = 1024.0;
  const pad = 72.0;
  const textArea = 190.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0, 0, width, width + textArea), Paint()..color = Colors.white);

  canvas.save();
  canvas.translate(pad, pad);
  QrPainter(
    data: url,
    version: QrVersions.auto,
    gapless: true,
  ).paint(canvas, const Size(width - pad * 2, width - pad * 2));
  canvas.restore();

  void text(String value, double size, FontWeight weight, double top, Color color) {
    final painter = TextPainter(
      text: TextSpan(text: value, style: TextStyle(color: color, fontSize: size, fontWeight: weight)),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: width - pad);
    painter.paint(canvas, Offset((width - painter.width) / 2, top));
  }

  text(title, 76, FontWeight.w800, width - pad / 2, Colors.black);
  if (subtitle != null) text(subtitle, 40, FontWeight.w500, width + 70, const Color(0xFF555555));

  final image = await recorder.endRecording().toImage(width.toInt(), (width + textArea).toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

class QrPdfItem {
  const QrPdfItem({required this.title, required this.subtitle, required this.url});

  final String title;
  final String subtitle;
  final String url;
}

/// A4 sayfalara dizili QR kartları (kesip masaya konacak boyutta).
Future<Uint8List> tablesQrPdf({required String businessName, required List<QrPdfItem> items}) async {
  final fonts = await _loadFonts();
  String t(String s) => fonts == null ? _ascii(s) : s;

  final doc = pw.Document(title: '$businessName QR kodları');
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      theme: fonts == null ? null : pw.ThemeData.withFont(base: fonts.$1, bold: fonts.$2),
      header: (context) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 12),
        child: pw.Text(t(businessName), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
      ),
      build: (context) => [
        pw.Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final item in items)
              pw.Container(
                width: 170,
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey400, width: 0.8),
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(10)),
                ),
                child: pw.Column(
                  children: [
                    pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: item.url, width: 140, height: 140),
                    pw.SizedBox(height: 6),
                    pw.Text(t(item.title), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                    pw.Text(t(item.subtitle), style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                    pw.SizedBox(height: 2),
                    pw.Text(t('Menü için okutun'), style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
                  ],
                ),
              ),
          ],
        ),
      ],
    ),
  );
  return doc.save();
}

/// Türkçe karakterli yazı tipi: işletim sisteminin Arial'ı (yoksa null).
Future<(pw.Font, pw.Font)?> _loadFonts() async {
  const candidates = [
    (r'C:\Windows\Fonts\arial.ttf', r'C:\Windows\Fonts\arialbd.ttf'),
    ('/System/Library/Fonts/Supplemental/Arial.ttf', '/System/Library/Fonts/Supplemental/Arial Bold.ttf'),
    ('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'),
  ];
  for (final (regular, bold) in candidates) {
    try {
      final r = File(regular);
      final b = File(bold);
      if (await r.exists() && await b.exists()) {
        final rb = await r.readAsBytes();
        final bb = await b.readAsBytes();
        return (pw.Font.ttf(ByteData.sublistView(rb)), pw.Font.ttf(ByteData.sublistView(bb)));
      }
    } catch (_) {
      // Sonraki adaya geç.
    }
  }
  return null;
}

String _ascii(String s) {
  const map = {
    'ç': 'c', 'Ç': 'C', 'ğ': 'g', 'Ğ': 'G', 'ı': 'i', 'İ': 'I',
    'ö': 'o', 'Ö': 'O', 'ş': 's', 'Ş': 'S', 'ü': 'u', 'Ü': 'U',
  };
  return s.split('').map((c) => map[c] ?? c).join();
}

/// Kaydetme penceresi açar; kaydedildiyse true.
Future<bool> saveBytesWithDialog({
  required Uint8List bytes,
  required String suggestedName,
  required String mimeType,
  required String extension,
  required String typeLabel,
}) async {
  final location = await getSaveLocation(
    suggestedName: suggestedName,
    acceptedTypeGroups: [
      XTypeGroup(label: typeLabel, extensions: [extension]),
    ],
  );
  if (location == null) return false;
  var path = location.path;
  if (!path.toLowerCase().endsWith('.$extension')) path = '$path.$extension';
  await XFile.fromData(bytes, mimeType: mimeType, name: suggestedName).saveTo(path);
  return true;
}

/// Dosya adı için güvenli metin: "Bahçe 1" → "bahce-1".
String fileSafe(String s) => _ascii(s)
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');
