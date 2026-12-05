import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/supabase/supabase.dart';
import 'models.dart';
import 'scope.dart';

int _int(Object? v, [int fallback = 0]) => (v as num?)?.toInt() ?? fallback;

/// İşletme bilgileri ve ayarları (businesses satırı).
class BusinessInfo {
  const BusinessInfo({
    required this.id,
    required this.code,
    required this.name,
    required this.contactName,
    required this.currency,
    required this.closingMinutes,
    required this.country,
    required this.city,
    required this.district,
    required this.address,
    required this.phone,
    required this.timezone,
  });

  factory BusinessInfo.fromRow(DbRow row) {
    final time = (row['closing_time'] as String? ?? '00:00').split(':');
    return BusinessInfo(
      id: row['id'] as String,
      code: row['code'] as String? ?? '',
      name: row['name'] as String? ?? '',
      contactName: row['contact_name'] as String?,
      currency: row['currency'] as String? ?? 'TRY',
      closingMinutes: int.parse(time[0]) * 60 + (time.length > 1 ? int.parse(time[1]) : 0),
      country: row['country'] as String? ?? 'Türkiye',
      city: row['city'] as String?,
      district: row['district'] as String?,
      address: row['address'] as String?,
      phone: row['phone'] as String?,
      timezone: row['timezone'] as String? ?? 'Europe/Istanbul',
    );
  }

  final String id;
  final String code;
  final String name;
  final String? contactName;
  final String currency;

  /// İş gününün bittiği saat, gece yarısından dakika (ör. 02:00 → 120).
  final int closingMinutes;
  final String country;
  final String? city;
  final String? district;
  final String? address;
  final String? phone;
  final String timezone;

  String get closingLabel =>
      '${(closingMinutes ~/ 60).toString().padLeft(2, '0')}:${(closingMinutes % 60).toString().padLeft(2, '0')}';
}

final businessProvider = FutureProvider<BusinessInfo>((ref) async {
  final businessId = await currentBusinessId(ref);
  final row = await supabase.from('businesses').select().eq('id', businessId).single();
  return BusinessInfo.fromRow(row);
});

class Printer {
  const Printer({
    required this.id,
    required this.name,
    required this.connection,
    required this.address,
    required this.port,
    required this.paperWidth,
    this.deviceName,
  });

  factory Printer.fromRow(DbRow row) => Printer(
        id: row['id'] as String,
        name: row['name'] as String? ?? '',
        connection: row['connection'] as String? ?? 'network',
        address: row['address'] as String?,
        port: _int(row['port'], 9100),
        paperWidth: _int(row['paper_width'], 80),
        deviceName: row['device_name'] as String?,
      );

  final String id;
  final String name;
  final String connection;
  final String? address;
  final int port;
  final int paperWidth;

  /// Windows yazıcısı: kurulu olduğu bilgisayarın adı.
  final String? deviceName;

  String get connectionLabel => switch (connection) {
        'bluetooth' => 'Bluetooth',
        'usb' => 'USB',
        'windows' => 'Bu bilgisayar (Windows)',
        _ => 'Ağ (Wi-Fi / kablo)',
      };
}

final printersProvider = FutureProvider<List<Printer>>((ref) async {
  final businessId = await currentBusinessId(ref);
  final rows = await supabase
      .from('printers')
      .select()
      .eq('business_id', businessId)
      .eq('active', true)
      .order('sort_order')
      .order('created_at');
  return rows.map(Printer.fromRow).toList();
});

/// Kategori id → yazıcı id'leri.
final categoryPrintersProvider = FutureProvider<Map<String, Set<String>>>((ref) async {
  final businessId = await currentBusinessId(ref);
  final rows = await supabase
      .from('category_printers')
      .select('category_id, printer_id')
      .eq('business_id', businessId);
  final map = <String, Set<String>>{};
  for (final r in rows) {
    (map[r['category_id'] as String] ??= <String>{}).add(r['printer_id'] as String);
  }
  return map;
});

/// Yazdırma ve fiş ayarları (business_settings; yoksa varsayılanlar).
class BusinessSettings {
  const BusinessSettings({
    this.closeReceiptPrinterId,
    this.integrationPrinterId,
    this.printerWaitSeconds = 5,
    this.hideOrderNotes = false,
    this.hideItemOptions = false,
    this.showQrOnDelivery = false,
    this.showCustomerOrderCount = false,
    this.hidePrices = false,
    this.receiptLogoUrl,
    this.receiptFooter,
    this.qrOrderingEnabled = false,
    this.qrWaiterCallEnabled = false,
    this.qrWifiName,
    this.qrWifiPassword,
    this.qrAddress,
    this.qrPhone,
    this.qrEmail,
  });

  factory BusinessSettings.fromRow(DbRow? row) {
    if (row == null) return const BusinessSettings();
    return BusinessSettings(
      closeReceiptPrinterId: row['close_receipt_printer_id'] as String?,
      integrationPrinterId: row['integration_printer_id'] as String?,
      printerWaitSeconds: _int(row['printer_wait_seconds'], 5),
      hideOrderNotes: row['hide_order_notes'] as bool? ?? false,
      hideItemOptions: row['hide_item_options'] as bool? ?? false,
      showQrOnDelivery: row['show_qr_on_delivery'] as bool? ?? false,
      showCustomerOrderCount: row['show_customer_order_count'] as bool? ?? false,
      hidePrices: row['hide_prices'] as bool? ?? false,
      receiptLogoUrl: row['receipt_logo_url'] as String?,
      receiptFooter: row['receipt_footer'] as String?,
      qrOrderingEnabled: row['qr_ordering_enabled'] as bool? ?? false,
      qrWaiterCallEnabled: row['qr_waiter_call_enabled'] as bool? ?? false,
      qrWifiName: row['qr_wifi_name'] as String?,
      qrWifiPassword: row['qr_wifi_password'] as String?,
      qrAddress: row['qr_address'] as String?,
      qrPhone: row['qr_phone'] as String?,
      qrEmail: row['qr_email'] as String?,
    );
  }

  final String? closeReceiptPrinterId;
  final String? integrationPrinterId;
  final int printerWaitSeconds;
  final bool hideOrderNotes;
  final bool hideItemOptions;
  final bool showQrOnDelivery;
  final bool showCustomerOrderCount;
  final bool hidePrices;
  final String? receiptLogoUrl;
  final String? receiptFooter;
  final bool qrOrderingEnabled;
  final bool qrWaiterCallEnabled;

  /// QR menüde müşteriye gösterilen bilgiler.
  final String? qrWifiName;
  final String? qrWifiPassword;
  final String? qrAddress;
  final String? qrPhone;
  final String? qrEmail;
}

final businessSettingsProvider = FutureProvider<BusinessSettings>((ref) async {
  final businessId = await currentBusinessId(ref);
  final row = await supabase
      .from('business_settings')
      .select()
      .eq('business_id', businessId)
      .maybeSingle();
  return BusinessSettings.fromRow(row);
});

/// Ayar satırını oluşturur ya da günceller (yalnız değişen alanlar).
Future<void> saveBusinessSettings(String businessId, Map<String, Object?> values) async {
  await supabase.from('business_settings').upsert({
    'business_id': businessId,
    ...values,
    'updated_at': DateTime.now().toUtc().toIso8601String(),
  });
}
