import 'dart:io';

import 'package:flutter/services.dart';

import '../../data/order_models.dart';
import '../../data/settings_data.dart';
import '../money/money.dart';
import '../platform/desktop.dart';
import 'escpos.dart';

/// Yazıcıya ham ESC/POS veri gönderir.
/// - windows: bu bilgisayara kurulu yazıcı (yalnız Windows programı)
/// - network: IP:port (genelde 9100), her cihazdan
/// Bluetooth / USB henüz yok.
Future<void> sendToPrinter(Printer printer, Uint8List bytes, {String doc = 'SEC ADİSYON'}) async {
  final address = printer.address?.trim() ?? '';
  switch (printer.connection) {
    case 'windows':
      if (!canUseSystemPrinters) {
        throw const PrintException('Bu yazıcı yalnız kurulu olduğu bilgisayardaki SEC ADİSYON programından yazdırır');
      }
      try {
        await printRawToSystemPrinter(address.isEmpty ? printer.name : address, bytes, doc: doc);
      } on PlatformException catch (e) {
        throw PrintException(e.message ?? 'Yazdırılamadı');
      }
    case 'network':
      if (address.isEmpty) throw const PrintException('Yazıcının IP adresi girilmemiş');
      Socket? socket;
      try {
        socket = await Socket.connect(address, printer.port, timeout: const Duration(seconds: 5));
        socket.add(bytes);
        await socket.flush();
      } on SocketException {
        throw PrintException('$address:${printer.port} yazıcısına bağlanılamadı');
      } finally {
        await socket?.close();
      }
    default:
      throw PrintException('${printer.connectionLabel} yazıcıya yazdırma henüz desteklenmiyor');
  }
}

/// Bu cihaz yazıcıya doğrudan yazdırabilir mi? Değilse iş kuyruğa bırakılır
/// ve "otomatik yazdırmaları yöneten" cihaz basar.
bool canPrintDirect(Printer printer) {
  switch (printer.connection) {
    case 'network':
      return (printer.address ?? '').trim().isNotEmpty;
    case 'windows':
      if (!canUseSystemPrinters) return false;
      final device = printer.deviceName?.trim();
      if (device == null || device.isEmpty) return true;
      try {
        return device.toLowerCase() == Platform.localHostname.trim().toLowerCase();
      } catch (_) {
        return true;
      }
    default:
      return false;
  }
}

class PrintException implements Exception {
  const PrintException(this.message);

  final String message;

  @override
  String toString() => message;
}

String _tl(int kurus) => formatKurus(kurus).replaceAll('₺', 'TL').trim();

/// Adisyon / hesap fişi. [paidNow]: bu ödemede alınan (yöntem adı, tutar).
Uint8List billReceipt({
  required BusinessInfo business,
  required BusinessSettings settings,
  required String tableLabel,
  required TableOrder order,
  required int paperWidth,
  required bool closed,
  String? staffName,
  (String, int)? paidNow,
}) {
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final p = EscPos(paperWidth: paperWidth)
    ..init()
    ..align('center')
    ..bold(true)
    ..size(2)
    ..text(business.name)
    ..size(1)
    ..bold(false);
  final address = [business.address, business.district, business.city]
      .whereType<String>()
      .where((e) => e.trim().isNotEmpty)
      .join(', ');
  if (address.isNotEmpty) p.text(address);
  if ((business.phone ?? '').trim().isNotEmpty) p.text('Tel: ${business.phone}');
  p
    ..line()
    ..bold(true)
    ..text(closed ? 'HESAP' : 'ADİSYON')
    ..bold(false)
    ..align('left')
    ..row('Masa', tableLabel)
    ..row('Tarih', '${two(now.day)}.${two(now.month)}.${now.year} ${two(now.hour)}:${two(now.minute)}');
  if (staffName != null) p.row('Personel', staffName);
  if (order.label != null && order.label!.isNotEmpty) p.row('Adisyon', order.label!);
  if (order.isHotel) {
    p.row('Otel müşterisi', (order.hotelRoom ?? '').isEmpty ? 'Evet' : 'Oda ${order.hotelRoom}');
  }
  p.line();

  for (final l in order.lines.where((l) => !l.isCancelled)) {
    final amount = l.isComplimentary ? 'İKRAM' : _tl(l.lineTotalKurus);
    p.row('${l.quantity} x ${l.name}', amount);
    if (l.discountKurus > 0 && !l.isComplimentary) p.row('   indirim', '-${_tl(l.discountKurus)}');
    if (!settings.hideOrderNotes && l.note != null && l.note!.isNotEmpty) p.text('   Not: ${l.note}');
  }
  p
    ..line()
    ..bold(true)
    ..size(2)
    ..row('TOPLAM', _tl(order.totalKurus))
    ..size(1)
    ..bold(false);
  final paid = order.paidKurus + (paidNow?.$2 ?? 0);
  if (paidNow != null) p.row('Ödeme (${paidNow.$1})', _tl(paidNow.$2));
  if (paid > 0 && paid != (paidNow?.$2 ?? 0)) p.row('Toplam ödenen', _tl(paid));
  final remaining = order.totalKurus - paid;
  if (!closed && remaining > 0) p.row('Kalan', _tl(remaining));
  p.line();
  final footer = settings.receiptFooter?.trim();
  p.align('center');
  if (footer != null && footer.isNotEmpty) {
    for (final line in footer.split('\n')) {
      p.text(line);
    }
  }
  p
    ..text('Mali değeri yoktur')
    ..feed(4)
    ..cut();
  return p.build();
}

/// Mutfak / bar fişi satırı.
class TicketLine {
  const TicketLine({required this.name, required this.quantity, this.note, this.extraKurus = 0});

  final String name;
  final int quantity;
  final String? note;
  final int extraKurus;
}

/// Mutfak / bar fişi: fiyatsız, büyük yazı; yazıcı adı başlıkta.
Uint8List kitchenTicket({
  required String printerName,
  required String tableLabel,
  required List<TicketLine> lines,
  required int paperWidth,
  String? staffName,
  String? source,
  bool hideNotes = false,
}) {
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final p = EscPos(paperWidth: paperWidth)
    ..init()
    ..align('center')
    ..bold(true)
    ..text(printerName.toUpperCase())
    ..size(2)
    ..text(tableLabel)
    ..size(1)
    ..bold(false)
    ..text('${two(now.hour)}:${two(now.minute)}  ${two(now.day)}.${two(now.month)}.${now.year}');
  if (staffName != null || source != null) p.text([?source, ?staffName].join(' · '));
  p
    ..align('left')
    ..line();
  for (final l in lines) {
    p
      ..bold(true)
      ..size(2)
      ..text('${l.quantity} x ${l.name}')
      ..size(1)
      ..bold(false);
    if (l.extraKurus > 0) p.text('   + ekstra ${_tl(l.extraKurus)}');
    if (!hideNotes && l.note != null && l.note!.trim().isNotEmpty) p.text('   NOT: ${l.note!.trim()}');
  }
  p
    ..line()
    ..feed(4)
    ..cut();
  return p.build();
}
