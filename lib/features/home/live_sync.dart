import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/realtime.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/settings_data.dart';
import '../../data/table_calls.dart';
import '../auth/session.dart';
import '../printing/print_dispatch.dart';

/// Oturum boyunca arka planda: açık adisyon ve QR isteği değişikliklerini
/// (Realtime) dinler, yeni QR isteğinde üstte bildirim gösterir ve bu cihaz
/// yazdırmaları yönetiyorsa yazdırma kuyruğunu basar.
/// Telefon ana ekranı ve masaüstü programı ortak kullanır.
class LiveSync extends ConsumerStatefulWidget {
  const LiveSync({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LiveSync> createState() => _LiveSyncState();
}

class _LiveSyncState extends ConsumerState<LiveSync> {
  OrderChangesSubscription? _orders;
  TableCallsSubscription? _calls;
  PrintQueueWorker? _printWorker;
  String? _businessId;

  @override
  void initState() {
    super.initState();
    final session = ref.read(staffSessionProvider).value;
    if (session == null) return;
    _businessId = session.businessId;
    autoPrintDevice.addListener(_syncPrintWorker);
    loadAutoPrintFlag().then((_) => _syncPrintWorker());
    _orders = OrderChangesSubscription(
      channelName: 'home-${session.businessId}',
      businessId: session.businessId,
      onChange: () {
        if (mounted) ref.invalidate(openOrdersProvider);
      },
    );
    _calls = TableCallsSubscription(
      businessId: session.businessId,
      onInsert: (tableId, kind) {
        if (!mounted) return;
        final tables = ref.read(tablesProvider).value ?? const <DiningTable>[];
        final areaNames = {for (final a in ref.read(areasProvider).value ?? const <Area>[]) a.id: a.name};
        final name = tables.where((t) => t.id == tableId).map((t) => tableLabel(t, areaNames)).firstOrNull ?? 'Bir masa';
        showMessage(context, '$name: ${kind.label.toLowerCase()}');
      },
      onChange: () {
        if (mounted) ref.invalidate(openCallsProvider);
      },
    );
  }

  void _syncPrintWorker() {
    final businessId = _businessId;
    if (!mounted || businessId == null) return;
    if (autoPrintDevice.value && _printWorker == null) {
      _printWorker = PrintQueueWorker(
        businessId: businessId,
        printers: () => ref.read(printersProvider.future),
      )..start();
    } else if (!autoPrintDevice.value && _printWorker != null) {
      _printWorker!.stop();
      _printWorker = null;
    }
  }

  @override
  void dispose() {
    autoPrintDevice.removeListener(_syncPrintWorker);
    _printWorker?.stop();
    _orders?.close();
    _calls?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
