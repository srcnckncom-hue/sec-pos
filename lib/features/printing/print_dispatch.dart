import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/printing/print_service.dart';
import '../../core/supabase/supabase.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/settings_data.dart';
import '../auth/session.dart';

/// "Bu cihaz otomatik yazdırmaları yönetsin" (cihaza özel, Ayarlar > Yazıcılar).
const deviceAutoPrintKey = 'device_manages_auto_print';

/// Açık/kapalı değişince yazdırma kuyruğu dinleyicisi başlar/durur.
final autoPrintDevice = ValueNotifier<bool>(false);

Future<void> loadAutoPrintFlag() async {
  final prefs = await SharedPreferences.getInstance();
  autoPrintDevice.value = prefs.getBool(deviceAutoPrintKey) ?? false;
}

Future<void> setAutoPrintFlag(bool value) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(deviceAutoPrintKey, value);
  autoPrintDevice.value = value;
}

enum PrintOutcome { printed, queued }

/// Fişi yazıcıya gönderir: bu cihaz yazıcıya ulaşabiliyorsa doğrudan,
/// ulaşamıyorsa kuyruğa (yöneten cihaz basar).
Future<PrintOutcome> dispatchPrint({
  required Printer printer,
  required Uint8List bytes,
  required String businessId,
  String title = 'Fiş',
  String? staffId,
}) async {
  if (canPrintDirect(printer)) {
    await sendToPrinter(printer, bytes, doc: title);
    return PrintOutcome.printed;
  }
  await supabase.from('print_jobs').insert({
    'business_id': businessId,
    'printer_id': printer.id,
    'title': title,
    'data_base64': base64Encode(bytes),
    'created_by': ?staffId,
  });
  return PrintOutcome.queued;
}

/// Mutfak / bar fişleri: her satır kategorisinin yazıcısına (alt kategoride
/// yazıcı yoksa üst kategorininki). Yazıcısı olmayan kategoriler basılmaz.
/// Dönen: kullanıcıya gösterilecek kısa özet (yazdırılacak bir şey yoksa null).
Future<String?> printKitchenTickets(
  WidgetRef ref, {
  required String tableLabel,
  required List<(MenuItem, TicketLine)> lines,
  String? source,
}) async {
  if (lines.isEmpty) return null;
  final session = ref.read(staffSessionProvider).value;
  if (session == null) return null;
  final printers = await ref.read(printersProvider.future);
  if (printers.isEmpty) return null;
  final byCategory = await ref.read(categoryPrintersProvider.future);
  final categories = {for (final c in await ref.read(menuCategoriesProvider.future)) c.id: c};
  final settings = await ref.read(businessSettingsProvider.future);

  Set<String> printersFor(String categoryId) {
    final own = byCategory[categoryId];
    if (own != null && own.isNotEmpty) return own;
    final parent = categories[categoryId]?.parentId;
    return parent == null ? const {} : (byCategory[parent] ?? const {});
  }

  final grouped = <String, List<TicketLine>>{};
  for (final (item, line) in lines) {
    for (final printerId in printersFor(item.categoryId)) {
      (grouped[printerId] ??= []).add(line);
    }
  }
  if (grouped.isEmpty) return null;

  var printed = 0;
  var queued = 0;
  final errors = <String>[];
  for (final entry in grouped.entries) {
    final printer = printers.where((p) => p.id == entry.key).firstOrNull;
    if (printer == null) continue;
    try {
      final outcome = await dispatchPrint(
        printer: printer,
        businessId: session.businessId,
        staffId: session.staffId,
        title: '${printer.name} · $tableLabel',
        bytes: kitchenTicket(
          printerName: printer.name,
          tableLabel: tableLabel,
          lines: entry.value,
          paperWidth: printer.paperWidth,
          staffName: session.fullName,
          source: source,
          hideNotes: settings.hideOrderNotes,
        ),
      );
      outcome == PrintOutcome.printed ? printed++ : queued++;
    } catch (e) {
      errors.add('${printer.name}: $e');
    }
  }
  if (errors.isNotEmpty) return 'Fiş basılamadı · ${errors.join(' · ')}';
  if (queued > 0 && printed == 0) return 'Fiş yazıcı kuyruğuna gönderildi';
  return null;
}

/// Yazdırmaları yöneten cihazda kuyruğu dinler ve basar.
class PrintQueueWorker {
  PrintQueueWorker({required this.businessId, required this.printers});

  final String businessId;

  /// Güncel yazıcı listesi (iş geldiğinde okunur).
  final Future<List<Printer>> Function() printers;

  RealtimeChannel? _channel;
  bool _busy = false;
  bool _again = false;

  void start() {
    _channel = supabase
        .channel('print-jobs-$businessId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'print_jobs',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'business_id', value: businessId),
          callback: (_) => _drain(),
        )
        .subscribe();
    _drain();
  }

  void stop() {
    final channel = _channel;
    if (channel != null) supabase.removeChannel(channel);
    _channel = null;
  }

  /// Son 2 saatteki bekleyen işleri sırayla basar. Aynı iş iki cihazda
  /// basılmasın diye önce "printing" olarak üstlenilir.
  Future<void> _drain() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        final since = DateTime.now().toUtc().subtract(const Duration(hours: 2)).toIso8601String();
        final jobs = await supabase
            .from('print_jobs')
            .select('id, printer_id, title, data_base64')
            .eq('business_id', businessId)
            .eq('status', 'pending')
            .gte('created_at', since)
            .order('created_at')
            .limit(20);
        if (jobs.isEmpty) break;
        final list = await printers();
        for (final job in jobs) {
          final printer = list.where((p) => p.id == job['printer_id']).firstOrNull;
          if (printer == null || !canPrintDirect(printer)) continue; // başka cihazın yazıcısı
          final claimed = await supabase
              .from('print_jobs')
              .update({'status': 'printing'})
              .eq('id', job['id'] as String)
              .eq('status', 'pending')
              .select('id');
          if (claimed.isEmpty) continue;
          try {
            await sendToPrinter(printer, base64Decode(job['data_base64'] as String),
                doc: job['title'] as String? ?? 'Fiş');
            await supabase
                .from('print_jobs')
                .update({'status': 'done', 'printed_at': DateTime.now().toUtc().toIso8601String()})
                .eq('id', job['id'] as String);
          } catch (e) {
            await supabase.from('print_jobs').update({'status': 'failed', 'error': '$e'}).eq('id', job['id'] as String);
          }
        }
      } while (_again);
    } catch (e) {
      debugPrint('Yazdırma kuyruğu: $e');
    } finally {
      _busy = false;
    }
  }
}
