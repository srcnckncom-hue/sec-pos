import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/desktop.dart';
import '../../data/table_calls.dart';
import '../auth/session.dart';
import '../settings/subscription_screen.dart';
import 'desktop_theme.dart';

/// Masaüstü ekran çerçevesi: üst çubuk (geri, SEC POS, bölüm adı, bildirim,
/// saat, kullanıcı), solda işlem şeridi, ortada içerik, sağda sekme şeridi.
class DesktopFrame extends ConsumerWidget {
  const DesktopFrame({
    super.key,
    required this.section,
    required this.child,
    this.onBack,
    this.onBell,
    this.leftRail,
    this.rightRail,
    this.contentColor = DeskColors.content,
  });

  final String section;
  final Widget child;
  final VoidCallback? onBack;
  final VoidCallback? onBell;
  final List<Widget>? leftRail;
  final Widget? rightRail;
  final Color contentColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(staffSessionProvider).value;
    final calls = ref.watch(openCallsProvider).value?.length ?? 0;
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: DeskColors.frame),
        child: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 58,
                child: Row(
                  children: [
                    const SizedBox(width: 10),
                    if (onBack != null)
                      _TopIcon(icon: Icons.chevron_left_rounded, onTap: onBack!, tooltip: 'Geri')
                    else
                      const SizedBox(width: 8),
                    const SizedBox(width: 10),
                    const Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: 'SEC ', style: TextStyle(fontWeight: FontWeight.w700)),
                          TextSpan(text: 'ADİSYON', style: TextStyle(fontWeight: FontWeight.w400, fontStyle: FontStyle.italic)),
                        ],
                      ),
                      style: TextStyle(color: Colors.white, fontSize: 20, letterSpacing: 0.5),
                    ),
                    const SizedBox(width: 28),
                    Text(
                      section.toUpperCase(),
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 1),
                    ),
                    const SizedBox(width: 22),
                    _TopIcon(
                      icon: calls > 0 ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
                      onTap: onBell ?? () {},
                      tooltip: 'QR istekleri',
                      badge: calls,
                    ),
                    if (session != null) ...[
                      const SizedBox(width: 16),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: Text(
                          session.businessName,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 12),
                        ),
                      ),
                    ],
                    // Bağlantı, saat, hesap ve kapat en sağda.
                    const Expanded(child: SizedBox()),
                    const SubscriptionWarningChip(),
                    const _Clock(),
                    const SizedBox(width: 22),
                    if (session != null)
                      InkWell(
                        onTap: () async {
                          Navigator.of(context).popUntil((r) => r.isFirst);
                          await signOut();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          child: Row(
                            children: [
                              const Icon(Icons.person_rounded, color: Colors.white, size: 20),
                              const SizedBox(width: 6),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(session.fullName,
                                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                                  Text('DEĞİŞTİR',
                                      style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.7), fontSize: 9, letterSpacing: 1)),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(width: 6),
                    if (isDesktop)
                      _TopIcon(icon: Icons.power_settings_new_rounded, onTap: closeProgram, tooltip: 'Programı kapat'),
                    const SizedBox(width: 10),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (leftRail != null)
                        Container(
                          width: 84,
                          color: DeskColors.rail,
                          child: SingleChildScrollView(child: Column(children: leftRail!)),
                        ),
                      Expanded(child: ColoredBox(color: contentColor, child: child)),
                      if (rightRail != null) Container(width: 200, color: DeskColors.navyDeep.withValues(alpha: 0.85), child: rightRail),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopIcon extends StatelessWidget {
  const _TopIcon({required this.icon, required this.onTap, required this.tooltip, this.badge = 0});

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final int badge;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Center(
            child: Badge(
              isLabelVisible: badge > 0,
              label: Text('$badge'),
              backgroundColor: const Color(0xFFFFC107),
              textColor: DeskColors.ink,
              child: Icon(icon, color: Colors.white, size: 24),
            ),
          ),
        ),
      ),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock();

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late Timer _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => setState(() => _now = DateTime.now()));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String two(int v) => v.toString().padLeft(2, '0');
    return Row(
      children: [
        const Icon(Icons.wifi_rounded, color: Color(0xFF7CF29A), size: 18),
        const SizedBox(width: 6),
        Text('${two(_now.hour)}:${two(_now.minute)}',
            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

/// Sol şerit düğmesi: simge + kısa yazı.
class RailButton extends StatelessWidget {
  const RailButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge = 0,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final int badge;

  /// Açık durumdaki seçenek (ör. otel müşterisi): vurgulu zemin.
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = onTap == null ? Colors.white38 : Colors.white;
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 74,
        decoration: BoxDecoration(
          color: active ? DeskColors.accent.withValues(alpha: 0.35) : null,
          border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Badge(
              isLabelVisible: badge > 0,
              label: Text('$badge'),
              backgroundColor: const Color(0xFFFFC107),
              textColor: DeskColors.ink,
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(height: 5),
            Text(label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

/// Sağ şerit sekmeleri (MASALAR / MENÜLER): seçili sekme açık renk.
class SideTabs extends StatelessWidget {
  const SideTabs({
    super.key,
    required this.title,
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  final String title;
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 18),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(
            title.toUpperCase(),
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 11, letterSpacing: 2.5),
          ),
        ),
        for (var i = 0; i < labels.length; i++)
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 4),
            child: Material(
              color: i == selected ? DeskColors.content : Colors.transparent,
              child: InkWell(
                onTap: () => onSelect(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  child: Text(
                    labels[i].toUpperCase(),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: i == selected ? DeskColors.navy : Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
