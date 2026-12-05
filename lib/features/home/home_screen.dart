import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/supabase/realtime.dart';
import '../../core/text/normalize.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/brand.dart';
import '../../data/models.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/providers.dart';
import '../../data/table_calls.dart';
import '../../core/widgets/qr_source_chip.dart';
import '../calls/calls_sheet.dart';
import '../auth/session.dart';
import '../order/order_screen.dart';
import 'app_drawer.dart';
import '../../data/settings_data.dart';
import '../printing/print_dispatch.dart';

/// Ana ekran: üstte menü, rozet, masa arama; altında hap sekmeler
/// (ilk sekme açık masalar, sonra bölümler); masa kartları.
/// Adisyon değişiklikleri canlı (Realtime) yansır.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _search = TextEditingController();
  int _tab = 0;
  OrderChangesSubscription? _subscription;
  TableCallsSubscription? _calls;

  /// Geniş ekranda soldaki menü açık mı. İlk açılışta kapalı; sol üstteki
  /// menü düğmesiyle açılıp kapanır.
  bool _sideOpen = false;

  @override
  void initState() {
    super.initState();
    final session = ref.read(staffSessionProvider).value;
    if (session != null) {
      // Bu cihaz yazdırmaları yönetiyorsa kuyruktaki fişleri basar.
      _businessId = session.businessId;
      autoPrintDevice.addListener(_syncPrintWorker);
      loadAutoPrintFlag().then((_) => _syncPrintWorker());
      _subscription = OrderChangesSubscription(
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
  }

  String? _businessId;
  PrintQueueWorker? _printWorker;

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
    _subscription?.close();
    _calls?.close();
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(areasProvider);
    ref.invalidate(tablesProvider);
    ref.invalidate(openOrdersProvider);
    ref.invalidate(openCallsProvider);
    await ref.read(openOrdersProvider.future);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(staffSessionProvider).value;
    final areas = ref.watch(areasProvider);
    final businessName = session?.businessName ?? 'SEC POS';
    final callCount = ref.watch(openCallsProvider).value?.length ?? 0;

    final side = useSideMenu(context);
    final content = SafeArea(
        child: Column(
          children: [
            BrandTopBar(
              badge: businessName.isEmpty ? 'S' : businessName[0].toUpperCase(),
              onMenu: side
                  ? () => setState(() => _sideOpen = !_sideOpen)
                  : () => _scaffoldKey.currentState?.openDrawer(),
              search: _search,
              onSearchChanged: () => setState(() {}),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'QR istekleri',
                    onPressed: () => setState(() => _tab = 1),
                    icon: Badge(
                      isLabelVisible: callCount > 0,
                      label: Text('$callCount'),
                      backgroundColor: AppColors.red,
                      child: Icon(
                        callCount > 0 ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
                        color: callCount > 0 ? AppColors.red : AppColors.primary,
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, color: AppColors.primary),
                    onSelected: (_) => _refresh(),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'refresh', child: Text('Yenile')),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: AsyncView<List<Area>>(
                value: areas,
                onRetry: () => ref.invalidate(areasProvider),
                builder: (areaList) {
                  // Sekmeler: 0 açık masalar, 1 QR istekleri, 2.. bölümler.
                  final tab = _tab > areaList.length + 1 ? 0 : _tab;
                  return Column(
                    children: [
                      PillTabs(
                        labels: [
                          'Açık masalar',
                          callCount > 0 ? 'QR ($callCount)' : 'QR',
                          for (final a in areaList) a.name,
                        ],
                        selected: tab,
                        onSelect: (i) => setState(() => _tab = i),
                      ),
                      Expanded(
                        child: tab == 1
                            ? RefreshIndicator(
                                onRefresh: _refresh,
                                child: const QrRequestsList(padding: EdgeInsets.all(AppSpacing.lg)),
                              )
                            : _TablesGrid(
                                areaId: tab == 0 ? null : areaList[tab - 2].id,
                                query: _search.text,
                                onRefresh: _refresh,
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      );
    return Scaffold(
      key: _scaffoldKey,
      drawer: side ? null : const AppDrawer(),
      body: side
          ? Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  width: _sideOpen ? 280 : 0,
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.centerLeft,
                      minWidth: 280,
                      maxWidth: 280,
                      child: const AppMenu(permanent: true),
                    ),
                  ),
                ),
                if (_sideOpen) const VerticalDivider(width: 1),
                Expanded(child: content),
              ],
            )
          : content,
    );
  }
}

/// [areaId] null ise yalnız açık adisyonu olan masalar.
class _TablesGrid extends ConsumerWidget {
  const _TablesGrid({required this.areaId, required this.query, required this.onRefresh});

  final String? areaId;
  final String query;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tables = ref.watch(tablesProvider);
    final orders = ref.watch(openOrdersProvider);
    final calls = ref.watch(openCallsProvider).value ?? const <TableCall>[];
    final areaNames = {for (final a in ref.watch(areasProvider).value ?? const <Area>[]) a.id: a.name};

    return AsyncView<List<DiningTable>>(
      value: tables,
      onRetry: () => ref.invalidate(tablesProvider),
      builder: (tableList) {
        final orderList = orders.value ?? const <OrderSummary>[];
        final byTable = <String, List<OrderSummary>>{};
        for (final order in orderList) {
          final tableId = order.tableId;
          if (tableId != null) (byTable[tableId] ??= []).add(order);
        }

        final callsByTable = <String, List<TableCall>>{};
        for (final c in calls) {
          (callsByTable[c.tableId] ??= []).add(c);
        }

        final q = foldForSearch(query);
        var visible = areaId == null
            ? tableList.where((t) => byTable.containsKey(t.id) || callsByTable.containsKey(t.id)).toList()
            : tableList.where((t) => t.areaId == areaId).toList();
        if (q.isNotEmpty) {
          visible = tableList.where((t) => foldForSearch(t.name).contains(q)).toList();
        }
        visible.sort((a, b) => naturalCompare(a.name, b.name));

        if (visible.isEmpty) {
          return RefreshIndicator(
            onRefresh: onRefresh,
            child: ListView(
              children: [
                SizedBox(
                  height: 300,
                  child: EmptyState(
                    icon: Icons.table_restaurant_outlined,
                    message: q.isNotEmpty
                        ? 'Masa bulunamadı.'
                        : areaId == null
                            ? 'Açık masa yok.'
                            : 'Bu bölümde masa yok.\nSol menü > Bölümler ve masalar.',
                  ),
                ),
              ],
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: onRefresh,
          child: GridView.builder(
            padding: const EdgeInsets.all(AppSpacing.lg),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 240,
              mainAxisSpacing: AppSpacing.lg,
              crossAxisSpacing: AppSpacing.lg,
              childAspectRatio: 0.95,
            ),
            itemCount: visible.length,
            itemBuilder: (context, index) {
              final table = visible[index];
              return _TableCard(
                table: table,
                orders: byTable[table.id] ?? const [],
                calls: callsByTable[table.id] ?? const [],
                // Açık masalar sekmesinde (ve aramada) bölüm adı da yazılır: "Bahçe > Masa 4".
                areaName: areaId == null || q.isNotEmpty ? areaNames[table.areaId] : null,
              );
            },
          ),
        );
      },
    );
  }
}

class _TableCard extends StatelessWidget {
  const _TableCard({required this.table, required this.orders, required this.calls, this.areaName});

  final DiningTable table;
  final List<OrderSummary> orders;
  final List<TableCall> calls;
  final String? areaName;

  @override
  Widget build(BuildContext context) {
    final isOpen = orders.isNotEmpty;
    final total = orders.fold<int>(0, (sum, o) => sum + o.remainingKurus);
    final since = isOpen
        ? orders.map((o) => o.openedAt).reduce((a, b) => a.isBefore(b) ? a : b)
        : null;
    final qrCount = orders.fold<int>(0, (sum, o) => sum + o.qrItemCount);
    final notes = [
      for (final o in orders)
        if (o.note != null && o.note!.isNotEmpty) o.note!,
    ];

    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color: isOpen ? null : AppColors.ink,
          gradient: isOpen ? AppColors.orangeGradient : null,
          borderRadius: BorderRadius.zero,
          boxShadow: isOpen ? AppColors.orangeGlow : null,
        ),
        child: InkWell(
          borderRadius: BorderRadius.zero,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => OrderScreen(table: table)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            if (areaName != null && areaName!.isNotEmpty)
                              TextSpan(
                                text: '${areaName!.toUpperCase()} > ',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white.withValues(alpha: 0.75),
                                ),
                              ),
                            TextSpan(text: table.name.toUpperCase()),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w500,
                          height: 1.1,
                        ),
                      ),
                    ),
                    for (final kind in {for (final c in calls) c.kind})
                      GestureDetector(
                        onTap: () => showCallsSheet(context, tableId: table.id),
                        child: Container(
                          margin: const EdgeInsets.only(left: 4),
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.zero),
                          child: Icon(callIcon(kind), size: 18, color: callColor(kind)),
                        ),
                      ),
                  ],
                ),
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.zero,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.sticky_note_2_outlined, size: 14, color: Colors.white),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            notes.join(' / '),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.2),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const Spacer(),
                if (isOpen) ...[
                  FittedBox(
                    child: Text(
                      formatKurus(total),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          [
                            if (orders.length > 1) '${orders.length} adisyon',
                            if (since != null) _elapsed(since),
                          ].join(' · '),
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 13),
                        ),
                      ),
                      if (qrCount > 0) ...[
                        const SizedBox(width: 6),
                        QrSourceChip(onDark: true, label: 'QR $qrCount'),
                      ],
                    ],
                  ),
                ] else
                  Text(
                    table.seats == null ? 'Boş' : 'Boş · ${table.seats} kişilik',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 13),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _elapsed(DateTime since) {
    final minutes = DateTime.now().difference(since).inMinutes;
    if (minutes < 60) return '$minutes dk';
    return '${minutes ~/ 60} sa ${minutes % 60} dk';
  }
}
