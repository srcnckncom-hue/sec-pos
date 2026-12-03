import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/brand.dart';
import '../../data/settings_data.dart';
import '../auth/session.dart';
import 'report_data.dart';

const _days = ['PZT', 'SAL', 'ÇAR', 'PER', 'CUM', 'CMT', 'PAZ'];
const _months = ['OCA', 'ŞUB', 'MAR', 'NİS', 'MAY', 'HAZ', 'TEM', 'AĞU', 'EYL', 'EKİ', 'KAS', 'ARA'];
const _monthNames = [
  'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
  'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
];
const _dayNames = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
const _palette = [AppColors.blue, AppColors.green, AppColors.purple, AppColors.amber, AppColors.red];

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
String _two(int n) => n.toString().padLeft(2, '0');
String _date(DateTime d) => '${d.day} ${_monthNames[d.month - 1]} ${d.year}';

enum _Preset {
  today('Bugün'),
  yesterday('Dün'),
  last7('Son 7 Gün'),
  last30('Son 30 Gün'),
  thisMonth('Bu Ay'),
  lastMonth('Geçen Ay'),
  thisYear('Bu Yıl'),
  custom('Özel Tarih');

  const _Preset(this.label);
  final String label;
}

/// Raporlar: tarih seçimi + finansal özet, en çok satanlar, kategoriler,
/// saatlik satış, personel, masalar, ödeme yöntemleri.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  _Preset _preset = _Preset.today;
  late ReportRange _range = _rangeFor(_Preset.today);
  bool _allProducts = false;
  bool _tablesByCount = false;

  ReportRange _rangeFor(_Preset preset) {
    // Kapanış saatinden önceyse (ör. 01:30, kapanış 02:00) iş günü hâlâ dün.
    final closing = ref.read(businessProvider).value?.closingMinutes ?? 0;
    final today = _day(DateTime.now().subtract(Duration(minutes: closing)));
    final tomorrow = today.add(const Duration(days: 1));
    return switch (preset) {
      _Preset.today => (from: today, to: tomorrow),
      _Preset.yesterday => (from: today.subtract(const Duration(days: 1)), to: today),
      _Preset.last7 => (from: today.subtract(const Duration(days: 6)), to: tomorrow),
      _Preset.last30 => (from: today.subtract(const Duration(days: 29)), to: tomorrow),
      _Preset.thisMonth => (from: DateTime(today.year, today.month), to: tomorrow),
      _Preset.lastMonth => (
          from: DateTime(today.year, today.month - 1),
          to: DateTime(today.year, today.month),
        ),
      _Preset.thisYear => (from: DateTime(today.year), to: tomorrow),
      _Preset.custom => _range,
    };
  }

  Future<void> _select(_Preset preset) async {
    if (preset == _Preset.custom) {
      final now = DateTime.now();
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(now.year - 3),
        lastDate: now,
        initialDateRange: DateTimeRange(
          start: _range.from,
          end: _range.to.subtract(const Duration(days: 1)),
        ),
        helpText: 'Tarih aralığı',
        saveText: 'Sorgula',
      );
      if (picked == null || !mounted) return;
      setState(() {
        _preset = _Preset.custom;
        _range = (from: _day(picked.start), to: _day(picked.end).add(const Duration(days: 1)));
      });
      return;
    }
    setState(() {
      _preset = preset;
      _range = _rangeFor(preset);
    });
  }

  void _selectDay(DateTime day) {
    setState(() {
      _preset = _Preset.custom;
      _range = (from: day, to: day.add(const Duration(days: 1)));
    });
  }

  int get _dayCount => _range.to.difference(_range.from).inDays;

  String get _rangeLabel {
    if (_dayCount <= 1) {
      final d = _range.from;
      return '${d.day.toString().padLeft(2, '0')} ${_monthNames[d.month - 1]} ${_dayNames[d.weekday - 1]}';
    }
    return '${_date(_range.from)} – ${_date(_range.to.subtract(const Duration(days: 1)))}';
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(staffSessionProvider).value;
    // İş günü kapanış saatinde biter (İşletme Ayarları): aralık o kadar kaydırılır.
    final closing = ref.watch(businessProvider).value?.closingMinutes ?? 0;
    final shift = Duration(minutes: closing);
    final effective = (from: _range.from.add(shift), to: _range.to.add(shift));
    final report = ref.watch(reportProvider(effective));
    final name = session?.businessName ?? 'S';

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            BrandTopBar(
              badge: name.isEmpty ? 'S' : name[0].toUpperCase(),
              onBack: () => Navigator.of(context).maybePop(),
              title: 'Raporlar',
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(reportProvider(effective));
                  await ref.read(reportProvider(effective).future);
                },
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: [
                    _PeriodCard(
                      preset: _preset,
                      range: _range,
                      onPreset: _select,
                      onDay: _selectDay,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    AsyncView<ReportData>(
                      value: report,
                      onRetry: () => ref.invalidate(reportProvider(effective)),
                      builder: (data) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _FinanceCard(
                            title: closing == 0
                                ? 'Finansal Özet · $_rangeLabel'
                                : 'Finansal Özet · $_rangeLabel (gün ${_two(closing ~/ 60)}:${_two(closing % 60)}\'de biter)',
                            data: data,
                          ),
                          if (_dayCount > 1) _DailyStats(data: data, dayCount: _dayCount),
                          _GeneralCard(data: data),
                          _TopProducts(
                            products: data.topProducts,
                            showAll: _allProducts,
                            onToggle: () => setState(() => _allProducts = !_allProducts),
                          ),
                          _Categories(categories: data.categories, total: data.salesTotal),
                          _Hourly(hourly: data.hourly),
                          _StaffCard(staff: data.staff),
                          _TablesCard(
                            tables: data.tables,
                            byCount: _tablesByCount,
                            onToggle: (v) => setState(() => _tablesByCount = v),
                          ),
                          _MethodsCard(methods: data.paymentMethods, total: data.paymentsTotal),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ tarih seçimi

class _PeriodCard extends StatelessWidget {
  const _PeriodCard({
    required this.preset,
    required this.range,
    required this.onPreset,
    required this.onDay,
  });

  final _Preset preset;
  final ReportRange range;
  final ValueChanged<_Preset> onPreset;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final today = _day(DateTime.now());
    final singleDay = range.to.difference(range.from).inDays == 1;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final p in _Preset.values)
                _Chip(label: p.label, selected: p == preset, onTap: () => onPreset(p)),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          SizedBox(
            height: 96,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: 30,
              separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
              itemBuilder: (context, index) {
                final day = today.subtract(Duration(days: index));
                final selected = singleDay && range.from == day;
                return GestureDetector(
                  onTap: () => onDay(day),
                  child: Container(
                    width: 76,
                    decoration: BoxDecoration(
                      color: selected ? null : Colors.white,
                      gradient: selected ? AppColors.orangeGradient : null,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: selected ? AppColors.blue : AppColors.border,
                        width: selected ? 2.5 : 1.5,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          _days[day.weekday - 1],
                          style: TextStyle(
                            fontSize: 12,
                            letterSpacing: 1,
                            color: selected ? Colors.white70 : AppColors.muted,
                          ),
                        ),
                        Text(
                          '${day.day}',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: selected ? Colors.white : AppColors.ink,
                          ),
                        ),
                        Text(
                          index == 0 ? 'BUGÜN' : _months[day.month - 1],
                          style: TextStyle(
                            fontSize: 11,
                            letterSpacing: 1,
                            color: selected ? Colors.white : AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
        decoration: BoxDecoration(
          color: selected ? null : AppColors.background,
          gradient: selected ? AppColors.orangeGradient : null,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: selected ? Colors.transparent : AppColors.border, width: 1.5),
          boxShadow: selected ? AppColors.orangeGlow : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : AppColors.ink,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ ortak parçalar

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
      child: Row(
        children: [
          Container(width: 4, height: 22, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 16))),
          Text(
            value,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _RowGroup extends StatelessWidget {
  const _RowGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border, width: 1.5),
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: AppColors.border),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.icon, required this.title, required this.color, required this.badge});

  final IconData icon;
  final String title;
  final Color color;
  final String badge;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          IconBox(icon: icon, color: color, size: 40),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 6),
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(AppRadius.sm)),
            child: Text(badge, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

Widget _empty(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
      child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
    );

class _Bar extends StatelessWidget {
  const _Bar({required this.ratio, required this.color});

  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: LinearProgressIndicator(
        value: ratio.isNaN ? 0.0 : ratio.clamp(0.0, 1.0).toDouble(),
        minHeight: 10,
        backgroundColor: AppColors.chip,
        valueColor: AlwaysStoppedAnimation(color),
      ),
    );
  }
}

// ------------------------------------------------------------- bölümler

class _FinanceCard extends StatelessWidget {
  const _FinanceCard({required this.title, required this.data});

  final String title;
  final ReportData data;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      icon: Icons.show_chart_rounded,
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(
            icon: Icons.credit_card,
            title: 'Ödemeler',
            color: AppColors.blue,
            badge: formatKurus(data.paymentsTotal),
          ),
          _RowGroup(children: [
            for (final (i, m) in data.paymentMethods.indexed)
              _Row(label: m.name, value: formatKurus(m.amountKurus), color: _palette[i % _palette.length]),
            _Row(
              label: 'Açık Masa Ödemeleri',
              value: formatKurus(data.openTablePayments),
              color: AppColors.amber,
            ),
            if (data.tipsTotal > 0)
              _Row(label: 'Bahşiş', value: formatKurus(data.tipsTotal), color: AppColors.purple),
          ]),
        ],
      ),
    );
  }
}

class _GeneralCard extends StatelessWidget {
  const _GeneralCard({required this.data});

  final ReportData data;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      icon: Icons.insights_rounded,
      title: 'Genel Özet',
      iconColor: AppColors.purple,
      child: _RowGroup(children: [
        _Row(label: 'Alınan Ödeme Toplamı', value: formatKurus(data.paymentsTotal), color: AppColors.green),
        _Row(label: 'Ürün Satışları', value: formatKurus(data.salesTotal), color: AppColors.amber),
        _Row(label: 'Kapanan Adisyon', value: '${data.closedOrders}', color: AppColors.blue),
        _Row(label: 'Satılan Ürün', value: '${data.itemsSold} adet', color: AppColors.blue),
        _Row(label: 'İkram', value: formatKurus(data.complimentaryKurus), color: AppColors.purple),
        _Row(label: 'İndirim', value: formatKurus(data.discountKurus), color: AppColors.purple),
        _Row(
          label: 'İptal (${data.cancelledCount} adet)',
          value: formatKurus(data.cancelledKurus),
          color: AppColors.red,
        ),
      ]),
    );
  }
}

class _DailyStats extends StatelessWidget {
  const _DailyStats({required this.data, required this.dayCount});

  final ReportData data;
  final int dayCount;

  @override
  Widget build(BuildContext context) {
    final best = data.daily.isEmpty
        ? null
        : data.daily.reduce((a, b) => a.amountKurus >= b.amountKurus ? a : b);
    final average = dayCount == 0 ? 0 : (data.paymentsTotal / dayCount).round();

    Widget tile(IconData icon, String label, String value, String? sub) => Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.lg),
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              IconBox(icon: icon, size: 52),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 15)),
                    FittedBox(
                      child: Text(value, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
                    ),
                    if (sub != null) Text(sub, style: const TextStyle(color: AppColors.muted)),
                  ],
                ),
              ),
            ],
          ),
        );

    return Column(
      children: [
        tile(
          Icons.emoji_events_outlined,
          'En İyi Gün',
          formatKurus(best?.amountKurus ?? 0),
          best == null ? null : _date(best.date),
        ),
        tile(Icons.trending_up_rounded, 'Ortalama Günlük', formatKurus(average), '$dayCount gün'),
      ],
    );
  }
}

class _TopProducts extends StatelessWidget {
  const _TopProducts({required this.products, required this.showAll, required this.onToggle});

  final List<NamedAmount> products;
  final bool showAll;
  final VoidCallback onToggle;

  static const _medals = [Color(0xFFFFC107), Color(0xFFA0A4AB), Color(0xFFCD7F32)];

  @override
  Widget build(BuildContext context) {
    final visible = showAll ? products : products.take(10).toList();
    return SectionCard(
      icon: Icons.star_rounded,
      title: 'En Çok Satan Ürünler',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Text(
                  showAll ? 'Tümü (${products.length})' : 'Top 10',
                  style: const TextStyle(color: AppColors.primaryDeep, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              if (products.length > 10)
                FilledButton.icon(
                  onPressed: onToggle,
                  icon: const Icon(Icons.format_list_bulleted),
                  label: Text(showAll ? 'İlk 10' : 'Tümünü Göster'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (visible.isEmpty) _empty('Bu aralıkta satış yok.'),
          for (final (i, p) in visible.indexed)
            Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.md),
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.background.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border, width: 1.5),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i < 3 ? _medals[i] : const Color(0xFF4B5563),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Text(
                      i < 3 ? '${i + 1}' : '#${i + 1}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _Tag(icon: Icons.sell_outlined, text: p.extra.toUpperCase()),
                            _Tag(icon: Icons.inventory_2_outlined, text: '${p.count} x'),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Text(
                    formatKurus(p.amountKurus),
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: AppColors.chip, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.muted),
          const SizedBox(width: 4),
          Text(text, style: const TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _Categories extends StatelessWidget {
  const _Categories({required this.categories, required this.total});

  final List<NamedAmount> categories;
  final int total;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      icon: Icons.grid_view_rounded,
      title: 'Kategori Performansı',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (categories.isEmpty) _empty('Bu aralıkta satış yok.'),
          for (final (i, c) in categories.indexed)
            Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.md),
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.border, width: 1.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _palette[i % _palette.length],
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                        child: Text('${i + 1}',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c.name.toUpperCase(),
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                            Text(
                              '%${total == 0 ? 0 : (c.amountKurus * 1000 / total).round() / 10} toplam cirodan',
                              style: const TextStyle(color: AppColors.muted),
                            ),
                          ],
                        ),
                      ),
                      Text(formatKurus(c.amountKurus),
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _Bar(ratio: total == 0 ? 0 : c.amountKurus / total, color: _palette[i % _palette.length]),
                ],
              ),
            ),
          if (categories.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(color: AppColors.chip, borderRadius: BorderRadius.circular(18)),
              child: Row(
                children: [
                  _Stat(label: 'Toplam Kategori', value: '${categories.length}'),
                  _Stat(
                    label: 'En Başarılı',
                    value: categories.first.name.toUpperCase(),
                    color: AppColors.green,
                    sub: total == 0 ? null : '%${(categories.first.amountKurus * 1000 / total).round() / 10}',
                  ),
                  _Stat(label: 'Toplam Ciro', value: formatKurus(total), color: AppColors.primary),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.color, this.sub});

  final String label;
  final String value;
  final Color? color;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(label, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          const SizedBox(height: 4),
          FittedBox(
            child: Text(value,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color ?? AppColors.ink)),
          ),
          if (sub != null) Text(sub!, style: const TextStyle(color: AppColors.muted)),
        ],
      ),
    );
  }
}

class _Hourly extends StatelessWidget {
  const _Hourly({required this.hourly});

  final Map<int, int> hourly;

  @override
  Widget build(BuildContext context) {
    final hours = hourly.keys.toList()..sort();
    final max = hourly.values.fold<int>(0, (a, b) => a > b ? a : b);
    final peak = hours.isEmpty ? null : hours.reduce((a, b) => hourly[a]! >= hourly[b]! ? a : b);
    String hourLabel(int h) => '${h.toString().padLeft(2, '0')}:00';

    return SectionCard(
      icon: Icons.schedule_rounded,
      title: 'Saatlik Satış Dağılımı',
      trailing: peak == null
          ? null
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.red.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.local_fire_department, color: AppColors.red, size: 18),
                  const SizedBox(width: 4),
                  Text(hourLabel(peak),
                      style: const TextStyle(color: AppColors.red, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
      child: hours.isEmpty
          ? _empty('Bu aralıkta ödeme yok.')
          : SizedBox(
              height: 240,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final h in hours)
                    SizedBox(
                      width: 64,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          FittedBox(
                            child: Text(
                              formatKurus(hourly[h]!, symbol: ''),
                              style: const TextStyle(fontSize: 11, color: AppColors.muted),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            width: 40,
                            height: max == 0 ? 0.0 : 6 + 170 * hourly[h]! / max,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFF22C9E0), Color(0xFFA5EEF8)],
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(hourLabel(h), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class _StaffCard extends StatelessWidget {
  const _StaffCard({required this.staff});

  final List<NamedAmount> staff;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      icon: Icons.groups_rounded,
      title: 'Personel Performansı',
      trailing: Text('${staff.length} personel', style: const TextStyle(color: AppColors.primaryDeep)),
      child: Column(
        children: [
          if (staff.isEmpty) _empty('Bu aralıkta kapanan adisyon yok.'),
          for (final (i, s) in staff.indexed)
            Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.md),
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.border, width: 1.5),
              ),
              child: Row(
                children: [
                  BrandBadge(text: '#${i + 1}', size: 44),
                  const SizedBox(width: AppSpacing.md),
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: AppColors.primary,
                    child: Text(
                      s.name.isEmpty ? '?' : s.name[0].toUpperCase(),
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _Tag(icon: Icons.receipt_long_outlined, text: '${s.count} Sipariş'),
                            _Tag(
                              icon: Icons.calculate_outlined,
                              text: 'Ortalama: ${formatKurus(s.count == 0 ? 0 : (s.amountKurus / s.count).round())}',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(formatKurus(s.amountKurus),
                      style: const TextStyle(color: AppColors.primary, fontSize: 17, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _TablesCard extends StatelessWidget {
  const _TablesCard({required this.tables, required this.byCount, required this.onToggle});

  final List<NamedAmount> tables;
  final bool byCount;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final sorted = [...tables]
      ..sort((a, b) => byCount ? b.count.compareTo(a.count) : b.amountKurus.compareTo(a.amountKurus));
    final maxValue = sorted.isEmpty ? 0 : (byCount ? sorted.first.count : sorted.first.amountKurus);
    const rankColors = [Color(0xFFFFC107), Color(0xFFA0A4AB), Color(0xFFCD7F32)];

    return SectionCard(
      icon: Icons.map_outlined,
      title: 'Masalara Göre Satış',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text("Tutar'a Göre"), icon: Icon(Icons.payments_outlined)),
              ButtonSegment(value: true, label: Text("Adet'e Göre"), icon: Icon(Icons.receipt_long_outlined)),
            ],
            selected: {byCount},
            onSelectionChanged: (s) => onToggle(s.first),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (sorted.isEmpty) _empty('Bu aralıkta kapanan adisyon yok.'),
          for (final (i, t) in sorted.take(20).indexed)
            Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.md),
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: Color.lerp(AppColors.blue, Colors.white, (i * 0.22).clamp(0.0, 0.75).toDouble()),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.blue.withValues(alpha: 0.6), width: 2),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.place, color: Color(0xFF1E3A8A), size: 20),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(t.name.toUpperCase(),
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                      ),
                      Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: i < 3 ? rankColors[i] : Colors.white54,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Text('${i + 1}',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Text(
                      byCount ? '${t.count} adisyon' : formatKurus(t.amountKurus),
                      style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
                    ),
                  ),
                  Text(
                    byCount ? formatKurus(t.amountKurus) : '${t.count} adisyon',
                    style: const TextStyle(color: Color(0xFF1E3A8A)),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _Bar(
                    ratio: maxValue == 0 ? 0 : (byCount ? t.count : t.amountKurus) / maxValue,
                    color: const Color(0xFF1E40AF),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _MethodsCard extends StatelessWidget {
  const _MethodsCard({required this.methods, required this.total});

  final List<NamedAmount> methods;
  final int total;

  @override
  Widget build(BuildContext context) {
    const colors = [AppColors.primary, AppColors.green, AppColors.blue, AppColors.purple, AppColors.red];
    return SectionCard(
      icon: Icons.credit_card,
      title: 'Ödeme Yöntemleri',
      trailing: Text(formatKurus(total),
          style: const TextStyle(color: AppColors.primaryDeep, fontWeight: FontWeight.w700)),
      child: Column(
        children: [
          if (methods.isEmpty) _empty('Bu aralıkta ödeme yok.'),
          for (final (i, m) in methods.indexed)
            Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.md),
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: AppColors.background.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.border, width: 1.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconBox(icon: Icons.credit_card, color: colors[i % colors.length], size: 52),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(child: Text(m.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500))),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 6),
                        decoration: BoxDecoration(
                          color: colors[i % colors.length],
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                        ),
                        child: Text(
                          '${total == 0 ? 0 : (m.amountKurus * 100 / total).round()}%',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Text(formatKurus(m.amountKurus),
                        style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _Bar(ratio: total == 0 ? 0 : m.amountKurus / total, color: colors[i % colors.length]),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
