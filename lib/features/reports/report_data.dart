import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/supabase.dart';
import '../../data/scope.dart';

int _int(Object? v) => (v as num?)?.toInt() ?? 0;
String _str(Object? v) => v as String? ?? '';
List<Map<String, dynamic>> _list(Object? v) =>
    [for (final e in (v as List<dynamic>? ?? const [])) e as Map<String, dynamic>];

class NamedAmount {
  const NamedAmount({required this.name, required this.amountKurus, this.count = 0, this.extra = ''});

  final String name;
  final int amountKurus;

  /// Adet (ürün) ya da adisyon sayısı (personel/masa).
  final int count;

  /// Ürün için kategori, ödeme yöntemi için tür.
  final String extra;
}

class ReportData {
  const ReportData({
    required this.paymentsTotal,
    required this.tipsTotal,
    required this.paymentCount,
    required this.openTablePayments,
    required this.paymentMethods,
    required this.salesTotal,
    required this.closedOrders,
    required this.itemsSold,
    required this.complimentaryKurus,
    required this.discountKurus,
    required this.cancelledCount,
    required this.cancelledKurus,
    required this.topProducts,
    required this.categories,
    required this.hourly,
    required this.daily,
    required this.staff,
    required this.tables,
    this.areas = const [],
    this.subcategories = const [],
    this.hotelTotal = 0,
    this.hotelOrders = 0,
    this.resetAt,
  });

  factory ReportData.fromJson(Map<String, dynamic> j) => ReportData(
        paymentsTotal: _int(j['payments_total']),
        tipsTotal: _int(j['tips_total']),
        paymentCount: _int(j['payment_count']),
        openTablePayments: _int(j['open_table_payments']),
        paymentMethods: [
          for (final m in _list(j['payment_methods']))
            NamedAmount(name: _str(m['name']), amountKurus: _int(m['amount_kurus']), extra: _str(m['kind'])),
        ],
        salesTotal: _int(j['sales_total']),
        closedOrders: _int(j['closed_orders']),
        itemsSold: _int(j['items_sold']),
        complimentaryKurus: _int(j['complimentary_kurus']),
        discountKurus: _int(j['discount_kurus']),
        cancelledCount: _int(j['cancelled_count']),
        cancelledKurus: _int(j['cancelled_kurus']),
        topProducts: [
          for (final p in _list(j['top_products']))
            NamedAmount(
              name: _str(p['name']),
              amountKurus: _int(p['amount_kurus']),
              count: _int(p['quantity']),
              extra: _str(p['category']),
            ),
        ],
        categories: [
          for (final c in _list(j['categories']))
            NamedAmount(name: _str(c['name']), amountKurus: _int(c['amount_kurus']), count: _int(c['quantity'])),
        ],
        hourly: {for (final h in _list(j['hourly'])) _int(h['hour']): _int(h['amount_kurus'])},
        daily: [
          for (final d in _list(j['daily']))
            (date: DateTime.parse(_str(d['date'])), amountKurus: _int(d['amount_kurus'])),
        ],
        staff: [
          for (final s in _list(j['staff']))
            NamedAmount(name: _str(s['name']), amountKurus: _int(s['amount_kurus']), count: _int(s['orders'])),
        ],
        tables: [
          for (final t in _list(j['tables']))
            NamedAmount(name: _str(t['name']), amountKurus: _int(t['amount_kurus']), count: _int(t['orders'])),
        ],
        areas: [
          for (final a in _list(j['areas']))
            NamedAmount(
              name: _str(a['name']),
              amountKurus: _int(a['amount_kurus']),
              count: _int(a['orders']),
              extra: '${_int(a['quantity'])}',
            ),
        ],
        subcategories: [
          for (final c in _list(j['subcategories']))
            NamedAmount(
              name: _str(c['name']),
              amountKurus: _int(c['amount_kurus']),
              count: _int(c['quantity']),
              extra: _str(c['parent']),
            ),
        ],
        hotelTotal: _int(j['hotel_total']),
        hotelOrders: _int(j['hotel_orders']),
        resetAt: j['reset_at'] == null ? null : DateTime.tryParse(_str(j['reset_at']))?.toLocal(),
      );

  final int paymentsTotal;
  final int tipsTotal;
  final int paymentCount;
  final int openTablePayments;
  final List<NamedAmount> paymentMethods;
  final int salesTotal;
  final int closedOrders;
  final int itemsSold;
  final int complimentaryKurus;
  final int discountKurus;
  final int cancelledCount;
  final int cancelledKurus;
  final List<NamedAmount> topProducts;
  final List<NamedAmount> categories;

  /// Saat (0-23) => tahsilat.
  final Map<int, int> hourly;
  final List<({DateTime date, int amountKurus})> daily;
  final List<NamedAmount> staff;
  final List<NamedAmount> tables;

  /// Masa kategorisi (bölüm): count = adisyon, extra = satılan ürün adedi.
  final List<NamedAmount> areas;

  /// Alt kategoriler: count = adet, extra = ana kategori adı.
  final List<NamedAmount> subcategories;

  /// Otel müşterisi adisyonlarının satışı.
  final int hotelTotal;
  final int hotelOrders;

  /// Raporlar bu andan başlıyor (sıfırlandıysa).
  final DateTime? resetAt;
}

/// Raporları sıfırlar (yalnız patron; veri silinmez). [undo]: geri alır.
Future<void> resetReports({bool undo = false}) async {
  await supabase.rpc('reset_reports', params: {'p_undo': undo});
}

typedef ReportRange = ({DateTime from, DateTime to});

/// [range.to] hariç (yarı açık aralık). Saatler cihaz saatine göre
/// (işletme Türkiye'de).
final reportProvider = FutureProvider.family<ReportData, ReportRange>((ref, range) async {
  // İşletme değişince rapor önbelleği de yenilenir (sunucu zaten yalnız
  // giriş yapan işletmenin verisini döner).
  await currentBusinessId(ref);
  final result = await supabase.rpc('business_report', params: {
    'p_from': range.from.toUtc().toIso8601String(),
    'p_to': range.to.toUtc().toIso8601String(),
  });
  return ReportData.fromJson(result as Map<String, dynamic>);
});
