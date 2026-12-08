import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/platform/desktop.dart';
import '../../core/text/normalize.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/order_api.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/table_calls.dart';
import '../admin/admin_screen.dart';
import '../auth/session.dart';
import '../calls/calls_sheet.dart';
import '../home/live_sync.dart';
import '../management/customer_accounts_screen.dart';
import '../management/menu_screen.dart';
import '../order/order_screen.dart';
import '../reports/reports_screen.dart';
import '../settings/campaigns_screen.dart';
import '../settings/settings_sheet.dart';
import '../settings/settings_widgets.dart';
import 'desktop_frame.dart';
import 'desktop_theme.dart';

/// Masaüstü (Windows) programı: açılışta pano, oradan masalar ve diğer
/// bölümler. Telefon/tablet dikey görünümü HomeScreen'de kalır.
class DesktopRoot extends ConsumerStatefulWidget {
  const DesktopRoot({super.key});

  @override
  ConsumerState<DesktopRoot> createState() => _DesktopRootState();
}

class _DesktopRootState extends ConsumerState<DesktopRoot> {
  bool _tables = false;

  @override
  Widget build(BuildContext context) {
    return LiveSync(
      child: _tables
          ? DesktopTables(onHome: () => setState(() => _tables = false))
          : DesktopDashboard(onTables: () => setState(() => _tables = true)),
    );
  }
}

// ------------------------------------------------------------------ pano

/// Hızlı sipariş: masa seçmeden satış (paket, tezgâh). Gizli "Hızlı Sipariş"
/// masası açılır; açık hızlı sipariş varsa ona devam edilir.
Future<void> openQuickOrder(BuildContext context) async {
  DiningTable? table;
  final ok = await runAction(context, () async {
    table = await quickOrderTable();
  });
  final quick = table;
  if (!ok || quick == null || !context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OrderScreen(table: quick)));
}

class DesktopDashboard extends ConsumerWidget {
  const DesktopDashboard({super.key, required this.onTables});

  final VoidCallback onTables;

  void _push(BuildContext context, Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CompactText(child: screen)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(staffSessionProvider).value;
    final isAdmin = ref.watch(isPlatformAdminProvider).value ?? false;
    final calls = ref.watch(openCallsProvider).value ?? const <TableCall>[];
    final orders = ref.watch(openOrdersProvider).value ?? const <OrderSummary>[];
    final tables = ref.watch(tablesProvider).value ?? const <DiningTable>[];
    final areaNames = {for (final a in ref.watch(areasProvider).value ?? const <Area>[]) a.id: a.name};
    final tableNames = {for (final t in tables) t.id: tableLabel(t, areaNames)};
    final openTables = {for (final o in orders) o.tableId}.whereType<String>().length;
    final openTotal = orders.fold<int>(0, (s, o) => s + o.remainingKurus);
    final owner = session?.role == StaffRole.owner;
    final canPay = session?.canTakePayment ?? false;

    final tiles = <_Tile>[
      _Tile('Masalar', Icons.table_restaurant_rounded, const Color(0xFFFF6B8B), onTables),
      if (session?.canTakeOrders ?? false)
        _Tile('Hızlı Sipariş', Icons.bolt_rounded, const Color(0xFFFFD54F), () => openQuickOrder(context)),
      _Tile('QR İstekleri', Icons.qr_code_2_rounded, const Color(0xFF7C9BFF), () => showCallsSheet(context),
          badge: calls.length),
      if (owner) _Tile('Ürünler', Icons.restaurant_menu_rounded, const Color(0xFFFFB86B), () => _push(context, const MenuScreen())),
      if (canPay) _Tile('Raporlar', Icons.bar_chart_rounded, const Color(0xFF6BE3B0), () => _push(context, const ReportsScreen())),
      if (canPay)
        _Tile('Cariler', Icons.account_balance_wallet_rounded, const Color(0xFFC08BFF),
            () => _push(context, const CustomerAccountsScreen())),
      if (owner)
        _Tile('Kampanyalar', Icons.sell_rounded, const Color(0xFFFF9EC7), () => _push(context, const CampaignsScreen())),
      if (owner) _Tile('Ayarlar', Icons.settings_rounded, const Color(0xFFB0B7C8), () => showSettingsSheet(context)),
      if (isAdmin) _Tile('Admin', Icons.admin_panel_settings_rounded, const Color(0xFFFFE066), () => _push(context, const AdminScreen())),
      _Tile('Tam Ekran', Icons.fullscreen_rounded, const Color(0xFF9EE7FF), toggleFullScreen),
      _Tile('Kapat', Icons.power_settings_new_rounded, const Color(0xFFFF8A80), closeProgram),
    ];

    return DesktopFrame(
      section: 'Ana Sayfa',
      onBell: () => showCallsSheet(context),
      contentColor: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(36, 28, 36, 28),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 360,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _BigClock(),
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      _Stat(label: 'Açık masa', value: '$openTables'),
                      const SizedBox(width: 12),
                      _Stat(label: 'Açık hesap', value: formatKurus(openTotal)),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text('BİLDİRİMLER',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 11, letterSpacing: 2)),
                  const SizedBox(height: 10),
                  Expanded(
                    child: calls.isEmpty
                        ? Text('Bekleyen QR isteği yok.',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13))
                        : ListView(
                            children: [
                              for (final c in calls.take(8))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _BlinkingCall(
                                    call: c,
                                    tableName: tableNames[c.tableId] ?? 'Masa',
                                    onTap: () => showCallsSheet(context, tableId: c.tableId),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 48),
            Expanded(
              child: Align(
                alignment: Alignment.center,
                child: Wrap(
                  spacing: 22,
                  runSpacing: 22,
                  alignment: WrapAlignment.center,
                  children: [for (final t in tiles) _DashTile(tile: t)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bekleyen QR isteği: beyaz kart, turkuaz ile beyaz arasında yanıp söner.
class _BlinkingCall extends StatefulWidget {
  const _BlinkingCall({required this.call, required this.tableName, required this.onTap});

  final TableCall call;
  final String tableName;
  final VoidCallback onTap;

  @override
  State<_BlinkingCall> createState() => _BlinkingCallState();
}

class _BlinkingCallState extends State<_BlinkingCall> with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.call;
    return AnimatedBuilder(
      animation: _blink,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(_blink.value);
        final bg = Color.lerp(Colors.white, DeskColors.accent, t)!;
        final fg = Color.lerp(DeskColors.ink, Colors.white, t)!;
        final soft = Color.lerp(DeskColors.muted, Colors.white.withValues(alpha: 0.85), t)!;
        final iconColor = Color.lerp(DeskColors.accent, Colors.white, t)!;
        return Material(
          color: bg,
          elevation: 3,
          shadowColor: DeskColors.accentDeep.withValues(alpha: 0.5),
          child: InkWell(
            onTap: widget.onTap,
            child: Container(
              decoration: const BoxDecoration(
                border: Border(left: BorderSide(color: DeskColors.navy, width: 4)),
              ),
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(callIcon(c.kind), color: iconColor, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.tableName,
                            style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w600)),
                        Text(c.kind.label, style: TextStyle(color: soft, fontSize: 12)),
                      ],
                    ),
                  ),
                  Text(_hm(c.createdAt), style: TextStyle(color: soft, fontSize: 12)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

class _Tile {
  const _Tile(this.label, this.icon, this.color, this.onTap, {this.badge = 0});

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final int badge;
}

class _DashTile extends StatelessWidget {
  const _DashTile({required this.tile});

  final _Tile tile;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 132,
      child: Column(
        children: [
          Material(
            color: Colors.white.withValues(alpha: 0.12),
            child: InkWell(
              onTap: tile.onTap,
              child: Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(border: Border.all(color: Colors.white.withValues(alpha: 0.18))),
                child: Center(
                  child: Badge(
                    isLabelVisible: tile.badge > 0,
                    label: Text('${tile.badge}'),
                    backgroundColor: const Color(0xFFFFC107),
                    textColor: DeskColors.ink,
                    child: Icon(tile.icon, size: 46, color: tile.color),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(tile.label,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        color: Colors.white.withValues(alpha: 0.12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12)),
            const SizedBox(height: 4),
            Text(value, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class _BigClock extends StatefulWidget {
  const _BigClock();

  @override
  State<_BigClock> createState() => _BigClockState();
}

class _BigClockState extends State<_BigClock> {
  late final Timer _timer;
  DateTime _now = DateTime.now();

  static const _days = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
  static const _months = [
    'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
    'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
  ];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => setState(() => _now = DateTime.now()));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${_now.day} ${_months[_now.month - 1]} ${_days[_now.weekday - 1]}',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 14)),
        Text(_hm(_now),
            style: const TextStyle(color: Colors.white, fontSize: 64, fontWeight: FontWeight.w300, height: 1.1)),
      ],
    );
  }
}

// ---------------------------------------------------------------- masalar

/// Masa kartları ekrana yayılır; sağda bölüm sekmeleri, solda işlem şeridi.
class DesktopTables extends ConsumerStatefulWidget {
  const DesktopTables({super.key, required this.onHome});

  final VoidCallback onHome;

  @override
  ConsumerState<DesktopTables> createState() => _DesktopTablesState();
}

class _DesktopTablesState extends ConsumerState<DesktopTables> {
  /// 0: dolu masalar, 1..: bölümler.
  int _tab = 1;
  bool _searching = false;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(areasProvider);
    ref.invalidate(tablesProvider);
    ref.invalidate(openOrdersProvider);
    ref.invalidate(openCallsProvider);
  }

  void _open(DiningTable table) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OrderScreen(table: table)));

  @override
  Widget build(BuildContext context) {
    final areas = ref.watch(areasProvider).value ?? const <Area>[];
    final tables = ref.watch(tablesProvider).value ?? const <DiningTable>[];
    final orders = ref.watch(openOrdersProvider).value ?? const <OrderSummary>[];
    final calls = ref.watch(openCallsProvider).value ?? const <TableCall>[];
    final areaNames = {for (final a in areas) a.id: a.name};
    final tab = _tab > areas.length ? 0 : _tab;

    final byTable = <String, List<OrderSummary>>{};
    for (final o in orders) {
      if (o.tableId != null) (byTable[o.tableId!] ??= []).add(o);
    }
    final callsByTable = <String, List<TableCall>>{};
    for (final c in calls) {
      (callsByTable[c.tableId] ??= []).add(c);
    }

    final q = foldForSearch(_search.text);
    var visible = tab == 0
        ? tables.where((t) => byTable.containsKey(t.id) || callsByTable.containsKey(t.id)).toList()
        : tables.where((t) => t.areaId == areas[tab - 1].id).toList();
    if (q.isNotEmpty) {
      visible = tables.where((t) => foldForSearch(tableLabel(t, areaNames)).contains(q)).toList();
    }
    visible.sort((a, b) {
      if (tab == 0 || q.isNotEmpty) {
        final byArea = naturalCompare(areaNames[a.areaId] ?? '', areaNames[b.areaId] ?? '');
        if (byArea != 0) return byArea;
      }
      return naturalCompare(a.name, b.name);
    });
    final openCount = byTable.length;
    final openTotal = orders.fold<int>(0, (s, o) => s + o.remainingKurus);
    final title = q.isNotEmpty ? 'Arama' : (tab == 0 ? 'Dolu Masalar' : areas[tab - 1].name);

    return DesktopFrame(
      section: 'Masalar',
      onBack: widget.onHome,
      onBell: () => showCallsSheet(context),
      leftRail: [
        RailButton(icon: Icons.home_rounded, label: 'Ana Sayfa', onTap: widget.onHome),
        RailButton(icon: Icons.bolt_rounded, label: 'Hızlı', onTap: () => openQuickOrder(context)),
        RailButton(icon: Icons.search_rounded, label: 'Ara', onTap: () => setState(() {
              _searching = !_searching;
              if (!_searching) _search.clear();
            })),
        RailButton(
          icon: Icons.qr_code_2_rounded,
          label: 'QR',
          badge: calls.length,
          onTap: () => showCallsSheet(context),
        ),
        RailButton(icon: Icons.refresh_rounded, label: 'Yenile', onTap: _refresh),
      ],
      rightRail: SideTabs(
        title: 'Masalar',
        labels: ['Dolu masalar', for (final a in areas) a.name],
        selected: q.isNotEmpty ? -1 : tab,
        onSelect: (i) => setState(() {
          _tab = i;
          _search.clear();
        }),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
            child: Row(
              children: [
                const Text('Masalar', style: TextStyle(color: DeskColors.muted, fontSize: 13)),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(Icons.chevron_right_rounded, size: 18, color: DeskColors.accent),
                ),
                Text(title, style: const TextStyle(color: DeskColors.ink, fontSize: 13, fontWeight: FontWeight.w600)),
                const Spacer(),
                if (_searching)
                  SizedBox(
                    width: 240,
                    height: 36,
                    child: TextField(
                      controller: _search,
                      autofocus: true,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Masa ara',
                        prefixIcon: Icon(Icons.search_rounded, size: 18),
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  )
                else
                  Text('$openCount açık masa · ${formatKurus(openTotal)}',
                      style: const TextStyle(color: DeskColors.muted, fontSize: 13)),
              ],
            ),
          ),
          Expanded(
            child: visible.isEmpty
                ? Center(
                    child: Text(
                      tab == 0 && q.isEmpty ? 'Açık masa yok' : 'Masa yok',
                      style: const TextStyle(color: DeskColors.muted),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 190,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      childAspectRatio: 1.05,
                    ),
                    itemCount: visible.length,
                    itemBuilder: (context, i) {
                      final t = visible[i];
                      return _DeskTableCard(
                        name: tab == 0 || q.isNotEmpty ? tableLabel(t, areaNames) : t.name,
                        orders: byTable[t.id] ?? const [],
                        calls: callsByTable[t.id] ?? const [],
                        onTap: () => _open(t),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _DeskTableCard extends StatelessWidget {
  const _DeskTableCard({required this.name, required this.orders, required this.calls, required this.onTap});

  final String name;
  final List<OrderSummary> orders;
  final List<TableCall> calls;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final open = orders.isNotEmpty;
    final total = orders.fold<int>(0, (s, o) => s + o.remainingKurus);
    final since = open ? orders.map((o) => o.openedAt).reduce((a, b) => a.isBefore(b) ? a : b) : null;
    final note = orders.map((o) => o.note).whereType<String>().where((n) => n.trim().isNotEmpty).firstOrNull;
    final qr = orders.fold<int>(0, (s, o) => s + o.qrItemCount);
    final hotel = orders.any((o) => o.isHotel);
    final kinds = {for (final c in calls) c.kind};
    final gradient = kinds.contains(CallKind.bill)
        ? DeskColors.warm
        : calls.isNotEmpty
            ? DeskColors.calling
            : open
                ? DeskColors.occupied
                : null;
    final light = gradient == null;
    final fg = light ? DeskColors.ink : Colors.white;
    final soft = light ? DeskColors.muted : Colors.white.withValues(alpha: 0.85);

    return Material(
      color: light ? Colors.white : Colors.transparent,
      elevation: light ? 1 : 4,
      shadowColor: light ? Colors.black26 : DeskColors.accentDeep.withValues(alpha: 0.5),
      child: InkWell(
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(gradient: gradient),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 4,
                      color: light ? const Color(0xFFE3E0EA) : Colors.white.withValues(alpha: 0.45),
                    ),
                    const Spacer(),
                    if (hotel) Icon(Icons.hotel_rounded, size: 15, color: soft),
                    for (final k in kinds) Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Icon(callIcon(k), size: 16, color: Colors.white),
                    ),
                    if (qr > 0) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.qr_code_2_rounded, size: 15, color: soft),
                      Text('$qr', style: TextStyle(color: soft, fontSize: 11)),
                    ],
                  ],
                ),
                const Spacer(),
                Text(
                  name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w600, height: 1.15),
                ),
                const SizedBox(height: 4),
                Text(
                  open ? formatKurus(total) : (calls.isNotEmpty ? calls.first.kind.label : 'Boş'),
                  style: TextStyle(color: soft, fontSize: 13, fontWeight: open ? FontWeight.w600 : FontWeight.w400),
                ),
                const Spacer(),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        note ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: soft, fontSize: 11),
                      ),
                    ),
                    if (since != null) Text(_hm(since), style: TextStyle(color: soft, fontSize: 11)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
