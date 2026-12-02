import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/supabase/realtime.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/status_colors.dart';
import '../../core/widgets/async_view.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../auth/session.dart';
import '../order/order_screen.dart';
import 'app_drawer.dart';

/// Ana ekran: ilk sekme açık masalar, sonra her bölüm için bir sekme.
/// Adisyon değişiklikleri canlı (Realtime) yansır.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  OrderChangesSubscription? _subscription;

  @override
  void initState() {
    super.initState();
    final session = ref.read(staffSessionProvider).value;
    if (session != null) {
      _subscription = OrderChangesSubscription(
        channelName: 'home-${session.businessId}',
        businessId: session.businessId,
        onChange: () {
          if (mounted) ref.invalidate(openOrdersProvider);
        },
      );
    }
  }

  @override
  void dispose() {
    _subscription?.close();
    super.dispose();
  }

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(areasProvider);
    ref.invalidate(tablesProvider);
    ref.invalidate(openOrdersProvider);
    await ref.read(openOrdersProvider.future);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(staffSessionProvider).value;
    final areas = ref.watch(areasProvider);

    return AsyncView<List<Area>>(
      value: areas,
      onRetry: () => ref.invalidate(areasProvider),
      builder: (areaList) => DefaultTabController(
        key: ValueKey(areaList.map((a) => a.id).join(',')),
        length: areaList.length + 1,
        child: Scaffold(
          drawer: const AppDrawer(),
          appBar: AppBar(
            title: Text(session?.businessName ?? 'SEC POS'),
            actions: [
              IconButton(
                tooltip: 'Yenile',
                icon: const Icon(Icons.refresh),
                onPressed: () => _refresh(ref),
              ),
            ],
            bottom: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                const Tab(text: 'Açık masalar'),
                for (final area in areaList) Tab(text: area.name),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              _TablesGrid(areaId: null, onRefresh: () => _refresh(ref)),
              for (final area in areaList)
                _TablesGrid(areaId: area.id, onRefresh: () => _refresh(ref)),
            ],
          ),
        ),
      ),
    );
  }
}

/// [areaId] null ise yalnız açık adisyonu olan masalar.
class _TablesGrid extends ConsumerWidget {
  const _TablesGrid({required this.areaId, required this.onRefresh});

  final String? areaId;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tables = ref.watch(tablesProvider);
    final orders = ref.watch(openOrdersProvider);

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

        final visible = areaId == null
            ? tableList.where((t) => byTable.containsKey(t.id)).toList()
            : tableList.where((t) => t.areaId == areaId).toList();

        if (visible.isEmpty) {
          return RefreshIndicator(
            onRefresh: onRefresh,
            child: ListView(
              children: [
                SizedBox(
                  height: 300,
                  child: EmptyState(
                    icon: Icons.table_restaurant_outlined,
                    message: areaId == null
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
              maxCrossAxisExtent: 170,
              mainAxisSpacing: AppSpacing.md,
              crossAxisSpacing: AppSpacing.md,
              childAspectRatio: 1.15,
            ),
            itemCount: visible.length,
            itemBuilder: (context, index) {
              final table = visible[index];
              return _TableCard(table: table, orders: byTable[table.id] ?? const []);
            },
          ),
        );
      },
    );
  }
}

class _TableCard extends StatelessWidget {
  const _TableCard({required this.table, required this.orders});

  final DiningTable table;
  final List<OrderSummary> orders;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = context.statusColors;
    final isOpen = orders.isNotEmpty;
    final total = orders.fold<int>(0, (sum, o) => sum + o.remainingKurus);
    final color = isOpen ? status.occupied : status.empty;
    final since = isOpen
        ? orders.map((o) => o.openedAt).reduce((a, b) => a.isBefore(b) ? a : b)
        : null;

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: isOpen ? color : theme.colorScheme.outlineVariant, width: isOpen ? 2 : 1),
      ),
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => OrderScreen(table: table)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                table.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              if (isOpen) ...[
                Text(
                  formatKurus(total),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  [
                    if (orders.length > 1) '${orders.length} adisyon',
                    if (since != null) _elapsed(since),
                  ].join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
              ] else
                Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text('Boş', style: theme.textTheme.labelMedium),
                  ],
                ),
            ],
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
