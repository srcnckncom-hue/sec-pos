import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/supabase/supabase.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/brand.dart';
import '../auth/session.dart';
import 'settings_widgets.dart';

/// Abonelik yenileme için iletişim (TODO: gerçek telefon / e-posta).
const kSubscriptionContact = 'SEC ADİSYON';

/// Abonelik (aylık, 3 aylık, 6 aylık, yıllık). Ödeme online alınmaz;
/// SEC ADİSYON yönetim panelinden işlenir. Sunucu: `my_subscription()`.
class SubscriptionInfo {
  const SubscriptionInfo({
    required this.businessName,
    required this.status,
    required this.usable,
    this.planName,
    this.paidUntil,
    this.daysLeft,
    this.payments = const [],
  });

  factory SubscriptionInfo.fromJson(Map<String, dynamic> j) => SubscriptionInfo(
        businessName: j['business_name'] as String? ?? '',
        status: j['status'] as String? ?? 'trial',
        usable: j['usable'] as bool? ?? true,
        planName: j['plan_name'] as String?,
        paidUntil: j['paid_until'] == null ? null : DateTime.tryParse(j['paid_until'] as String)?.toLocal(),
        daysLeft: (j['days_left'] as num?)?.toInt(),
        payments: [
          for (final p in (j['payments'] as List<dynamic>? ?? const []))
            SubscriptionPayment.fromJson(Map<String, dynamic>.from(p as Map)),
        ],
      );

  final String businessName;
  final String status;
  final bool usable;
  final String? planName;
  final DateTime? paidUntil;
  final int? daysLeft;
  final List<SubscriptionPayment> payments;

  bool get suspended => status == 'suspended';
  bool get expired => !usable && !suspended;

  /// Bitişe 7 gün ya da daha az kaldı (ya da ek süredeyiz).
  bool get warn => paidUntil != null && daysLeft != null && daysLeft! <= 7;
}

class SubscriptionPayment {
  const SubscriptionPayment({
    required this.plan,
    required this.amountKurus,
    required this.method,
    required this.periodStart,
    required this.periodEnd,
    required this.createdAt,
  });

  factory SubscriptionPayment.fromJson(Map<String, dynamic> j) => SubscriptionPayment(
        plan: j['plan'] as String? ?? '',
        amountKurus: (j['amount_kurus'] as num?)?.toInt() ?? 0,
        method: j['method'] as String? ?? '',
        periodStart: DateTime.parse(j['period_start'] as String).toLocal(),
        periodEnd: DateTime.parse(j['period_end'] as String).toLocal(),
        createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
      );

  final String plan;
  final int amountKurus;
  final String method;
  final DateTime periodStart;
  final DateTime periodEnd;
  final DateTime createdAt;

  String get methodLabel => switch (method) {
        'havale' => 'Havale / EFT',
        'nakit' => 'Nakit',
        'kart' => 'Kart',
        _ => 'Diğer',
      };
}

final mySubscriptionProvider = FutureProvider<SubscriptionInfo?>((ref) async {
  final userId = await ref.watch(authUserIdProvider.future);
  if (userId == null) return null;
  final result = await supabase.rpc('my_subscription');
  if (result == null) return null;
  return SubscriptionInfo.fromJson(Map<String, dynamic>.from(result as Map));
});

String _two(int v) => v.toString().padLeft(2, '0');
String subscriptionDate(DateTime d) => '${_two(d.day)}.${_two(d.month)}.${d.year}';

String subscriptionStatusText(SubscriptionInfo s) {
  if (s.suspended) return 'Askıda';
  if (s.paidUntil == null) return 'Süresiz';
  final d = s.daysLeft ?? 0;
  if (!s.usable) return 'Süresi doldu';
  if (d < 0) return 'Süresi doldu · ek süre ${3 + d} gün';
  if (d == 0) return 'Bugün bitiyor';
  return '$d gün kaldı';
}

/// Ayarlar > Aboneliğim (ve Abonelik Faturaları).
class SubscriptionScreen extends ConsumerWidget {
  const SubscriptionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(mySubscriptionProvider);
    return SettingsPage(
      title: 'Aboneliğim',
      icon: Icons.schedule_rounded,
      children: [
        AsyncView<SubscriptionInfo?>(
          value: value,
          onRetry: () => ref.invalidate(mySubscriptionProvider),
          builder: (s) {
            if (s == null) return const Text('Abonelik bilgisi bulunamadı.');
            final tone = s.suspended || !s.usable || (s.daysLeft ?? 99) < 0
                ? AppColors.red
                : s.warn
                    ? const Color(0xFFE08A2E)
                    : AppColors.primary;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border(top: BorderSide(color: tone, width: 4)),
                    boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, 4))],
                  ),
                  child: Wrap(
                    spacing: AppSpacing.xl,
                    runSpacing: AppSpacing.md,
                    children: [
                      _Fact('Paket', s.planName ?? (s.paidUntil == null ? 'Süresiz' : '—')),
                      _Fact('Bitiş tarihi', s.paidUntil == null ? '—' : subscriptionDate(s.paidUntil!)),
                      _Fact('Durum', subscriptionStatusText(s), color: tone),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Paketler: Aylık, 3 Aylık, 6 Aylık, Yıllık. Yenilemek ya da paket değiştirmek için '
                  '$kSubscriptionContact ile görüşün; ödemeniz işlenince süre kendiliğinden uzar. '
                  'Süre bitiminden sonra 3 gün daha kullanılabilir.',
                  style: const TextStyle(fontSize: 12, color: AppColors.muted, height: 1.4),
                ),
                const SizedBox(height: AppSpacing.lg),
                SectionCard(
                  icon: Icons.receipt_long_rounded,
                  title: 'Abonelik ödemeleri',
                  child: s.payments.isEmpty
                      ? const Text('Ödeme kaydı yok.', style: TextStyle(color: AppColors.muted))
                      : Column(
                          children: [
                            for (final p in s.payments)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(p.plan, style: const TextStyle(fontWeight: FontWeight.w600)),
                                          Text(
                                            '${subscriptionDate(p.periodStart)} – ${subscriptionDate(p.periodEnd)} · ${p.methodLabel}',
                                            style: const TextStyle(fontSize: 12, color: AppColors.muted),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(formatKurus(p.amountKurus), style: const TextStyle(fontWeight: FontWeight.w600)),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, {this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        const SizedBox(height: 2),
        Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: color ?? AppColors.ink)),
      ],
    );
  }
}

/// Süresi dolan işletmede giriş sonrası ekran.
class SubscriptionExpiredView extends StatelessWidget {
  const SubscriptionExpiredView({super.key, required this.info});

  final SubscriptionInfo info;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Container(
          margin: const EdgeInsets.all(AppSpacing.xl),
          padding: const EdgeInsets.all(AppSpacing.xl),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppColors.red, width: 4)),
            boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 20, offset: Offset(0, 8))],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_clock_rounded, size: 44, color: AppColors.red),
              const SizedBox(height: AppSpacing.md),
              const Text('Abonelik süresi doldu', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              const SizedBox(height: AppSpacing.sm),
              Text(
                '${info.businessName} aboneliği'
                '${info.paidUntil == null ? '' : ' ${subscriptionDate(info.paidUntil!)} tarihinde'} sona erdi. '
                'Verileriniz silinmedi; yenilendiğinde kaldığınız yerden devam edersiniz. '
                'Yenilemek için $kSubscriptionContact ile görüşün.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.4),
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton(onPressed: signOut, child: const Text('Çıkış yap')),
            ],
          ),
        ),
      ),
    );
  }
}

/// Masaüstü üst çubukta: bitişe 7 gün kala uyarı (dokununca Aboneliğim).
class SubscriptionWarningChip extends ConsumerWidget {
  const SubscriptionWarningChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(mySubscriptionProvider).value;
    if (s == null || !s.warn) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 16),
      child: Material(
        color: const Color(0xFFE08A2E),
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const CompactText(child: SubscriptionScreen())),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.schedule_rounded, size: 15, color: Colors.white),
                const SizedBox(width: 6),
                Text('Abonelik: ${subscriptionStatusText(s)}',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
