import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/supabase/supabase.dart';
import 'models.dart';
import 'scope.dart';

/// Kampanya (happy hour vb.): belirli günlerde ve saat aralığında, seçili
/// kategori / ürünlerde yüzde indirim. Asıl fiyat sunucuda hesaplanır
/// (campaign_price); burada yalnız ekranda göstermek için aynı kural.
class Campaign {
  const Campaign({
    required this.id,
    required this.name,
    required this.active,
    required this.percent,
    required this.days,
    required this.startTime,
    required this.endTime,
    required this.allItems,
    required this.categoryIds,
    required this.itemIds,
  });

  factory Campaign.fromRow(Map<String, dynamic> row) => Campaign(
        id: row['id'] as String,
        name: row['name'] as String? ?? '',
        active: row['active'] as bool? ?? false,
        percent: (row['percent'] as num?)?.toInt() ?? 0,
        days: {for (final d in (row['days'] as List? ?? const [])) (d as num).toInt()},
        startTime: _time(row['start_time']),
        endTime: _time(row['end_time']),
        allItems: row['all_items'] as bool? ?? false,
        categoryIds: {for (final c in (row['category_ids'] as List? ?? const [])) '$c'},
        itemIds: {for (final c in (row['item_ids'] as List? ?? const [])) '$c'},
      );

  final String id;
  final String name;
  final bool active;
  final int percent;

  /// 1 Pazartesi ... 7 Pazar.
  final Set<int> days;
  final TimeOfDay? startTime;
  final TimeOfDay? endTime;
  final bool allItems;
  final Set<String> categoryIds;
  final Set<String> itemIds;

  static TimeOfDay? _time(Object? v) {
    if (v is! String || v.length < 5) return null;
    final parts = v.split(':');
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  /// [at] anında geçerli mi (gün + saat).
  bool runningAt(DateTime at) {
    if (!active) return false;
    if (days.isNotEmpty && !days.contains(at.weekday)) return false;
    final s = startTime, e = endTime;
    if (s == null || e == null) return true;
    final now = at.hour * 60 + at.minute;
    final start = s.hour * 60 + s.minute, end = e.hour * 60 + e.minute;
    return start <= end ? (now >= start && now < end) : (now >= start || now < end);
  }

  bool appliesTo(MenuItem item, String? parentCategoryId) =>
      allItems ||
      itemIds.contains(item.id) ||
      categoryIds.contains(item.categoryId) ||
      (parentCategoryId != null && categoryIds.contains(parentCategoryId));

  String get scheduleLabel {
    const names = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
    final dayText = days.length == 7 || days.isEmpty ? 'Her gün' : [for (var d = 1; d <= 7; d++) if (days.contains(d)) names[d - 1]].join(', ');
    String hm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final s = startTime, e = endTime;
    return s == null || e == null ? '$dayText · tüm gün' : '$dayText · ${hm(s)}–${hm(e)}';
  }
}

final campaignsProvider = FutureProvider<List<Campaign>>((ref) async {
  final businessId = await currentBusinessId(ref);
  final rows = await supabase
      .from('campaigns')
      .select()
      .eq('business_id', businessId)
      .order('sort_order')
      .order('created_at');
  return rows.map(Campaign.fromRow).toList();
});

/// Ekranda gösterilecek kampanya fiyatı (geçerli kampanya yoksa null).
({int price, Campaign campaign})? campaignPriceFor(
  MenuItem item,
  List<Campaign> campaigns,
  Map<String, MenuCategory> categories, {
  DateTime? at,
}) {
  final now = at ?? DateTime.now();
  final parent = categories[item.categoryId]?.parentId;
  Campaign? best;
  for (final c in campaigns) {
    if (!c.runningAt(now) || !c.appliesTo(item, parent)) continue;
    if (best == null || c.percent > best.percent) best = c;
  }
  if (best == null) return null;
  return (price: (item.priceKurus * (100 - best.percent) / 100).round(), campaign: best);
}
